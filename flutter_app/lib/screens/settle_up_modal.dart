import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/models.dart';
import '../state/app_providers.dart';
import '../utils/split_utils.dart';
import '../utils/ui_helpers.dart';

class SettleUpTarget {
  final String userId;
  final String name;
  final int netCents; // > 0 => they owe you; < 0 => you owe them
  final Uint8List? avatarBytes;
  final String? upiId;

  const SettleUpTarget({
    required this.userId,
    required this.name,
    required this.netCents,
    this.avatarBytes,
    this.upiId,
  });

  String get shortName => name.trim().split(RegExp(r'\s+')).first;
}

Future<bool?> showSettleUpSheet({
  required BuildContext context,
  required String currentUserId,
  required List<GroupSummary> groups,
  required List<SettleUpTarget> targets,
  List<AppUser>? allMembers,
  String? initialGroupId,
  String? initialTargetUserId,
  String? initialFromUserId,
  String? initialToUserId,
  int? suggestedCents,
  bool autoLaunchUpi = false,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SettleUpSheet(
      currentUserId: currentUserId,
      groups: groups,
      targets: targets,
      allMembers: allMembers,
      initialGroupId: initialGroupId,
      initialTargetUserId: initialTargetUserId,
      initialFromUserId: initialFromUserId,
      initialToUserId: initialToUserId,
      suggestedCents: suggestedCents,
      autoLaunchUpi: autoLaunchUpi,
    ),
  );
}

class _SettleUpSheet extends ConsumerStatefulWidget {
  final String currentUserId;
  final List<GroupSummary> groups;
  final List<SettleUpTarget> targets;
  final List<AppUser>? allMembers;
  final String? initialGroupId;
  final String? initialTargetUserId;
  final String? initialFromUserId;
  final String? initialToUserId;
  final int? suggestedCents;
  final bool autoLaunchUpi;

  const _SettleUpSheet({
    required this.currentUserId,
    required this.groups,
    required this.targets,
    this.allMembers,
    this.initialGroupId,
    this.initialTargetUserId,
    this.initialFromUserId,
    this.initialToUserId,
    this.suggestedCents,
    this.autoLaunchUpi = false,
  });

  @override
  ConsumerState<_SettleUpSheet> createState() => _SettleUpSheetState();
}

class _SettleUpSheetState extends ConsumerState<_SettleUpSheet> with WidgetsBindingObserver {
  late String _selectedUserId;
  late String _groupId;
  late bool _youPay;
  late bool _isThirdPartyPair;
  String? _fromUserId;
  String? _toUserId;
  late TextEditingController _amountCtrl;
  final _noteCtrl = TextEditingController();
  final _receiptRefCtrl = TextEditingController();
  String _method = 'outside';
  bool _saving = false;
  bool _upiLaunched = false;
  bool _awaitingUpiReturn = false;
  bool _resumePromptOpen = false;
  bool _sendingUpiNudge = false;
  String? _upiNotice;
  String? _error;

  int _expectedCentsForDirection(SettleUpTarget target, bool youPay) {
    if (youPay) {
      return target.netCents < 0 ? -target.netCents : 0;
    }
    return target.netCents > 0 ? target.netCents : 0;
  }

  bool _isDirectionEnabled(SettleUpTarget target, bool youPay) {
    if (target.netCents == 0) return true;
    return youPay ? target.netCents < 0 : target.netCents > 0;
  }

  bool _effectiveYouPay(SettleUpTarget? target) {
    if (target == null || target.netCents == 0) return _youPay;
    return target.netCents < 0;
  }

  List<SettleUpTarget> _targetsForGroup(String groupId, [GroupDetail? liveDetail]) {
    final group = widget.groups.firstWhere(
      (g) => g.id == groupId,
      orElse: () => widget.groups.first,
    );
    final members = (liveDetail != null && liveDetail.group.id == groupId)
        ? liveDetail.members
        : group.members;

    Map<String, int>? groupNetByFriend;
    if (liveDetail != null && liveDetail.group.id == groupId) {
      groupNetByFriend = {};
      for (final d in liveDetail.simplifiedDebts) {
        if (d.toUserId == widget.currentUserId) {
          groupNetByFriend[d.fromUserId] = (groupNetByFriend[d.fromUserId] ?? 0) + d.amountCents;
        } else if (d.fromUserId == widget.currentUserId) {
          groupNetByFriend[d.toUserId] = (groupNetByFriend[d.toUserId] ?? 0) - d.amountCents;
        }
      }
    }

    if (members.isEmpty) {
      return widget.targets;
    }
    final targetById = {for (final t in widget.targets) t.userId: t};
    final filtered = <SettleUpTarget>[];
    for (final m in members) {
      if (m.id == widget.currentUserId) continue;
      final existing = targetById[m.id];
      final netCents = groupNetByFriend != null
          ? (groupNetByFriend[m.id] ?? 0)
          : (existing?.netCents ?? 0);
      filtered.add(SettleUpTarget(
        userId: m.id,
        name: m.name,
        netCents: netCents,
        avatarBytes: existing?.avatarBytes ?? m.avatarBytes,
        upiId: existing?.upiId ?? m.upiId,
      ));
    }
    return filtered;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialGroupId != null &&
        widget.groups.any((g) => g.id == widget.initialGroupId)) {
      _groupId = widget.initialGroupId!;
    } else if (widget.initialTargetUserId != null) {
      final matching = widget.groups.where(
        (g) => g.members.any((m) => m.id == widget.initialTargetUserId),
      );
      _groupId = matching.isNotEmpty ? matching.first.id : widget.groups.first.id;
    } else {
      _groupId = widget.groups.first.id;
    }

    _isThirdPartyPair = widget.allMembers != null &&
        widget.allMembers!.length >= 2 &&
        widget.initialFromUserId != null &&
        widget.initialToUserId != null &&
        widget.initialFromUserId != widget.currentUserId &&
        widget.initialToUserId != widget.currentUserId;
    _fromUserId = widget.initialFromUserId;
    _toUserId = widget.initialToUserId;

    final initialDetail = ref.read(groupDetailProvider(_groupId)).valueOrNull;
    final scopedTargets = _targetsForGroup(_groupId, initialDetail);
    if (scopedTargets.isEmpty) {
      _selectedUserId = '';
      _youPay = true;
      _amountCtrl = TextEditingController(
        text: widget.suggestedCents != null && widget.suggestedCents! > 0
            ? (widget.suggestedCents! / 100.0).toStringAsFixed(2)
            : '',
      );
      return;
    }

    final defaultTarget = scopedTargets.firstWhere(
      (t) => t.userId == widget.initialTargetUserId,
      orElse: () => scopedTargets.firstWhere(
        (t) => t.netCents.abs() > 0,
        orElse: () => scopedTargets.first,
      ),
    );
    _selectedUserId = defaultTarget.userId;
    _youPay = defaultTarget.netCents < 0;
    _method = (defaultTarget.upiId != null && defaultTarget.upiId!.trim().isNotEmpty && _youPay)
        ? 'upi'
        : 'outside';
    final expected = _expectedCentsForDirection(defaultTarget, _youPay);
    final initialCents = (widget.suggestedCents != null && widget.initialTargetUserId != null)
        ? widget.suggestedCents!
        : expected;
    _amountCtrl = TextEditingController(
      text: initialCents > 0 ? (initialCents / 100.0).toStringAsFixed(2) : '0.00',
    );
    if (widget.autoLaunchUpi &&
        !_isThirdPartyPair &&
        _youPay &&
        defaultTarget.upiId != null &&
        defaultTarget.upiId!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final g = widget.groups.firstWhere(
          (x) => x.id == _groupId,
          orElse: () => widget.groups.first,
        );
        _launchUpiPayment(defaultTarget, g);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed ||
        !_awaitingUpiReturn ||
        _resumePromptOpen ||
        !mounted ||
        _saving) {
      return;
    }
    _awaitingUpiReturn = false;
    _resumePromptOpen = true;

    final liveDetail = ref.read(groupDetailProvider(_groupId)).valueOrNull;
    final visibleTargets = _targetsForGroup(_groupId, liveDetail);
    final target = visibleTargets.isEmpty
        ? null
        : visibleTargets.firstWhere(
            (t) => t.userId == _selectedUserId,
            orElse: () => visibleTargets.first,
          );
    final group = widget.groups.firstWhere(
      (g) => g.id == _groupId,
      orElse: () => widget.groups.first,
    );
    final sym = currencySymbol(group.currency);
    final amtDisplay = _amountCtrl.text.trim().isEmpty ? '0.00' : _amountCtrl.text.trim();
    final receiverName = target?.name ?? 'member';

    showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Confirm UPI Payment'),
        content: Text(
          'Did your $sym$amtDisplay UPI payment to $receiverName go through?\n\nConfirming clears this balance immediately and sends them a receipt notice.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: const Text('Not yet'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: const Text('Yes, Confirm Receipt'),
          ),
        ],
      ),
    ).then((confirmed) {
      _resumePromptOpen = false;
      if (confirmed == true && mounted) {
        setState(() {
          _method = 'upi';
          if (_noteCtrl.text.trim().isEmpty) {
            _noteCtrl.text = 'Paid via UPI';
          }
        });
        _submit();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _receiptRefCtrl.dispose();
    super.dispose();
  }

  void _selectFriend(SettleUpTarget target) {
    setState(() {
      _selectedUserId = target.userId;
      _youPay = target.netCents < 0;
      _method = (target.upiId != null && target.upiId!.trim().isNotEmpty && _youPay)
          ? 'upi'
          : 'outside';
      final cents = _expectedCentsForDirection(target, _youPay);
      _amountCtrl.text = cents > 0 ? (cents / 100.0).toStringAsFixed(2) : '0.00';
      _upiLaunched = false;
      _awaitingUpiReturn = false;
      _upiNotice = null;
      _error = null;
    });
  }

  void _setDirection(SettleUpTarget target, bool youPay) {
    if (!_isDirectionEnabled(target, youPay)) return;
    setState(() {
      _youPay = youPay;
      final cents = _expectedCentsForDirection(target, youPay);
      _amountCtrl.text = cents > 0 ? (cents / 100.0).toStringAsFixed(2) : '0.00';
      _upiLaunched = false;
      _upiNotice = null;
      _error = null;
    });
  }

  Future<void> _copyUpiId(String upiId) async {
    await Clipboard.setData(ClipboardData(text: upiId));
    if (!mounted) return;
    setState(() {
      _method = 'upi';
      _upiNotice = 'Copied $upiId — paste in GPay or any UPI app, then tap Confirm Receipt.';
    });
  }

  Future<void> _launchUpiPayment(SettleUpTarget target, GroupSummary group) async {
    final upiId = target.upiId?.trim() ?? '';
    if (upiId.isEmpty) return;

    final val = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (val <= 0) {
      setState(() => _error = 'Enter a valid amount before opening UPI.');
      return;
    }

    final amtStr = val.toStringAsFixed(2);
    final sym = currencySymbol(group.currency);
    await Clipboard.setData(ClipboardData(text: upiId));

    // Omit `am` & `tn` and use %20 encoding so GPay doesn't reject personal P2P
    // intents with a false "bank/transaction limit exceeded" error.
    final uri = Uri.parse(
      'upi://pay?pa=${Uri.encodeComponent(upiId)}&pn=${Uri.encodeComponent(target.name.trim())}',
    );

    bool launched = false;
    _awaitingUpiReturn = true;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (!launched) {
      _awaitingUpiReturn = false;
    }

    if (!mounted) return;
    setState(() {
      _upiLaunched = true;
      _method = 'upi';
      _error = null;
      if (_noteCtrl.text.trim().isEmpty) {
        _noteCtrl.text = 'Paid via UPI';
      }
      _upiNotice = launched
          ? 'Enter $sym$amtStr in GPay / UPI and pay, then return here to Confirm Receipt.'
          : 'UPI ID $upiId copied! Pay $sym$amtStr in GPay / PhonePe, then tap Confirm Receipt below.';
    });
  }

  Future<void> _nudgeReceiverUpi(SettleUpTarget target) async {
    setState(() {
      _sendingUpiNudge = true;
      _error = null;
    });
    try {
      final val = double.tryParse(_amountCtrl.text.trim()) ?? 0;
      final cents = (val * 100).round();
      await ref.read(apiClientProvider).sendPaymentReminder(
            groupId: _groupId,
            fromUserId: widget.currentUserId,
            toUserId: target.userId,
            amountCents: cents,
            kind: 'upi_nudge',
          );
      if (!mounted) return;
      setState(() {
        _sendingUpiNudge = false;
        _upiNotice = 'Asked ${target.shortName} to add their UPI ID in XpenseSplit!';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sendingUpiNudge = false;
        _upiNotice = e.toString();
      });
    }
  }

  Future<void> _submit() async {
    final val = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    final cents = (val * 100).round();
    if (cents <= 0) {
      setState(() => _error = 'Enter a valid amount greater than 0.');
      return;
    }

    if (!_isThirdPartyPair && _selectedUserId.isEmpty) {
      setState(() => _error = 'No other members found in the selected group.');
      return;
    }

    final currentTargets = _targetsForGroup(_groupId, ref.read(groupDetailProvider(_groupId)).valueOrNull);
    final SettleUpTarget? activeTarget = currentTargets.isEmpty
        ? null
        : currentTargets.firstWhere(
            (t) => t.userId == _selectedUserId,
            orElse: () => currentTargets.first,
          );
    final effectiveYouPay = _effectiveYouPay(activeTarget);

    final fromUserId =
        _isThirdPartyPair ? (_fromUserId ?? '') : (effectiveYouPay ? widget.currentUserId : _selectedUserId);
    final toUserId =
        _isThirdPartyPair ? (_toUserId ?? '') : (effectiveYouPay ? _selectedUserId : widget.currentUserId);
    if (fromUserId.isEmpty || toUserId.isEmpty || fromUserId == toUserId) {
      setState(() => _error = 'Payer and recipient must be different members.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await ref.read(apiClientProvider).createSettlement(
            groupId: _groupId,
            fromUserId: fromUserId,
            toUserId: toUserId,
            amountCents: cents,
            method: _method,
            receiptRef: _receiptRefCtrl.text.trim(),
            note: _noteCtrl.text.trim(),
          );
      ref.invalidate(groupDetailProvider(_groupId));
      ref.invalidate(groupsProvider);
      ref.invalidate(summaryProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final liveDetail = ref.watch(groupDetailProvider(_groupId)).valueOrNull;
    final visibleTargets = _targetsForGroup(_groupId, liveDetail);
    final selectedGroup = widget.groups.firstWhere(
      (g) => g.id == _groupId,
      orElse: () => widget.groups.first,
    );
    final SettleUpTarget? target = visibleTargets.isEmpty
        ? null
        : visibleTargets.firstWhere(
            (t) => t.userId == _selectedUserId,
            orElse: () => visibleTargets.first,
          );
    final effectiveYouPay = _effectiveYouPay(target);
    final canYouPay = target != null && _isDirectionEnabled(target, true);
    final canTheyPay = target != null && _isDirectionEnabled(target, false);
    final enteredCents = ((double.tryParse(_amountCtrl.text.trim()) ?? 0) * 100).round();
    final hasPositiveAmount = enteredCents > 0;
    final sym = currencySymbol(selectedGroup.currency);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final colors = AppColors.of(context);

    return Container(
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  InkWell(
                    onTap: () => Navigator.of(context).pop(false),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: colors.pillBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.close_rounded, size: 20, color: colors.textSecondary),
                    ),
                  ),
                  Text(
                    'Record a Payment',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 36),
                ],
              ),
            ),
            Divider(height: 1, color: colors.divider),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_isThirdPartyPair && widget.allMembers != null) ...[
                    Text(
                      'Settlement Between Members',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: _fromUserId,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'From',
                              filled: true,
                              fillColor: colors.inputFill,
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(color: colors.border),
                              ),
                            ),
                            items: widget.allMembers!
                                .map((m) => DropdownMenuItem(
                                      value: m.id,
                                      child: Text(
                                        m.id == widget.currentUserId ? 'You' : m.shortName,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    ))
                                .toList(),
                            onChanged: (v) => setState(() {
                              _fromUserId = v;
                              _error = null;
                            }),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Swap',
                          onPressed: () => setState(() {
                            final tmp = _fromUserId;
                            _fromUserId = _toUserId;
                            _toUserId = tmp;
                            _error = null;
                          }),
                          icon: const Icon(Icons.swap_horiz_rounded, color: AppPalette.emerald600),
                        ),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: _toUserId,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'To',
                              filled: true,
                              fillColor: colors.inputFill,
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(color: colors.border),
                              ),
                            ),
                            items: widget.allMembers!
                                .map((m) => DropdownMenuItem(
                                      value: m.id,
                                      child: Text(
                                        m.id == widget.currentUserId ? 'You' : m.shortName,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    ))
                                .toList(),
                            onChanged: (v) => setState(() {
                              _toUserId = v;
                              _error = null;
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ] else ...[
                    Text(
                      'Select Friend in ${selectedGroup.name}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (visibleTargets.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: colors.pillBg,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          'No other members in ${selectedGroup.name} yet.',
                          style: TextStyle(fontSize: 12, color: colors.textMuted),
                        ),
                      )
                    else ...[
                      SizedBox(
                        height: 44,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: visibleTargets.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            final item = visibleTargets[idx];
                            final active = item.userId == _selectedUserId;
                            return InkWell(
                              onTap: () => _selectFriend(item),
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: active ? AppPalette.emerald600 : colors.cardAlt,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: active ? AppPalette.emerald600 : colors.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    UserAvatar(
                                      userId: item.userId,
                                      name: item.name,
                                      avatarBytes: item.avatarBytes,
                                      size: 24,
                                      radius: 12,
                                      fontSize: 10,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      item.shortName,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: active ? Colors.white : colors.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: colors.pillBg,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _DirectionPill(
                                label: 'You paid ${target!.shortName}',
                                active: effectiveYouPay,
                                enabled: canYouPay,
                                onTap: canYouPay ? () => _setDirection(target, true) : null,
                              ),
                            ),
                            Expanded(
                              child: _DirectionPill(
                                label: '${target.shortName} paid you',
                                active: !effectiveYouPay,
                                enabled: canTheyPay,
                                onTap: canTheyPay ? () => _setDirection(target, false) : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
                    decoration: BoxDecoration(
                      color: colors.emeraldBg,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: colors.emeraldBorder),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'SETTLEMENT AMOUNT',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: colors.emeraldText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              sym,
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                color: colors.emeraldText.withOpacity(0.6),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IntrinsicWidth(
                              child: TextField(
                                controller: _amountCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                textAlign: TextAlign.center,
                                onChanged: (_) => setState(() {}),
                                style: TextStyle(
                                  fontSize: 34,
                                  fontWeight: FontWeight.w800,
                                  color: colors.emeraldText,
                                ),
                                decoration: const InputDecoration(
                                  hintText: '0.00',
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (!_isThirdPartyPair && target != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            target.netCents > 0
                                ? '${target.shortName} owes you $sym${(target.netCents / 100.0).toStringAsFixed(2)}'
                                : target.netCents < 0
                                    ? 'You owe ${target.shortName} $sym${(target.netCents.abs() / 100.0).toStringAsFixed(2)}'
                                    : 'Even with ${target.shortName}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.emeraldText.withOpacity(0.85),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!_isThirdPartyPair && effectiveYouPay && target != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.cardAlt,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: colors.border),
                      ),
                      child: (target.upiId != null && target.upiId!.isNotEmpty)
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'PAY DIRECTLY VIA UPI',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.7,
                                              color: colors.textMuted,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            target.upiId!,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: colors.textPrimary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed: _saving ? null : () => _copyUpiId(target.upiId!),
                                      icon: const Icon(Icons.copy_rounded, size: 15),
                                      label: const Text('Copy', style: TextStyle(fontSize: 12)),
                                      style: TextButton.styleFrom(
                                        foregroundColor: colors.textSecondary,
                                        visualDensity: VisualDensity.compact,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: (_saving || !hasPositiveAmount)
                                            ? null
                                            : () => _launchUpiPayment(target, selectedGroup),
                                        icon: const Icon(Icons.account_balance_wallet_rounded, size: 17),
                                        label: Text(
                                          'Pay UPI ($sym${_amountCtrl.text.trim().isEmpty ? '0.00' : _amountCtrl.text.trim()})',
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: AppPalette.emerald600,
                                          side: BorderSide(
                                            color: (_saving || !hasPositiveAmount)
                                                ? colors.border
                                                : AppPalette.emerald600,
                                          ),
                                          padding: const EdgeInsets.symmetric(vertical: 11),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(14),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton.icon(
                                      onPressed: (_saving || !hasPositiveAmount)
                                          ? null
                                          : () => showUpiQrDialog(
                                                context: context,
                                                upiId: target.upiId!,
                                                name: target.name,
                                                currency: selectedGroup.currency,
                                                subtitle:
                                                    'Scan to pay $sym${_amountCtrl.text.trim().isEmpty ? '0.00' : _amountCtrl.text.trim()}, then tap Confirm Receipt.',
                                              ),
                                      icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                                      label: const Text(
                                        'Pay QR',
                                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: colors.textPrimary,
                                        side: BorderSide(color: colors.border),
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(14),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (_upiNotice != null) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    _upiNotice!,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: _upiLaunched
                                          ? colors.emeraldText
                                          : colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  '${target.shortName} has not added a Primary UPI ID yet — settle outside (Cash / Bank / Direct) and tap Confirm Receipt below.',
                                  style: TextStyle(fontSize: 12, color: colors.textSecondary),
                                ),
                                const SizedBox(height: 6),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: (_saving || _sendingUpiNudge)
                                        ? null
                                        : () => _nudgeReceiverUpi(target),
                                    icon: const Icon(Icons.notifications_active_outlined, size: 15),
                                    label: Text(
                                      _sendingUpiNudge
                                          ? 'Sending...'
                                          : 'Ask ${target.shortName} to add UPI ID',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                    ),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppPalette.violet600,
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                    ),
                                  ),
                                ),
                                if (_upiNotice != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      _upiNotice!,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: colors.emeraldText,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    'Settlement Method',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(child: Text('Paid via UPI App', style: TextStyle(fontSize: 12))),
                          selected: _method == 'upi',
                          onSelected: _saving ? null : (_) => setState(() => _method = 'upi'),
                          selectedColor: colors.emeraldBg,
                          side: BorderSide(color: _method == 'upi' ? AppPalette.emerald600 : colors.border),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(child: Text('Settled Outside / Cash', style: TextStyle(fontSize: 12))),
                          selected: _method == 'outside',
                          onSelected: _saving ? null : (_) => setState(() => _method = 'outside'),
                          selectedColor: colors.violetBg,
                          side: BorderSide(color: _method == 'outside' ? AppPalette.violet600 : colors.border),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Apply to Group',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: _groupId,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: colors.inputFill,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: colors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: colors.border),
                      ),
                    ),
                    items: widget.groups
                        .map((g) => DropdownMenuItem(
                              value: g.id,
                              child: Text('${groupEmojiFor(g.name, g.id)} ${g.name}'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v == null || v == _groupId) return;
                      final nextDetail = ref.read(groupDetailProvider(v)).valueOrNull;
                      final nextTargets = _targetsForGroup(v, nextDetail);
                      setState(() {
                        _groupId = v;
                        _error = null;
                        _upiLaunched = false;
                        _upiNotice = null;
                        if (nextTargets.isEmpty) {
                          _selectedUserId = '';
                          _amountCtrl.text = '0.00';
                        } else {
                          final picked = nextTargets.firstWhere(
                            (t) => t.userId == _selectedUserId,
                            orElse: () => nextTargets.firstWhere(
                              (t) => t.netCents.abs() > 0,
                              orElse: () => nextTargets.first,
                            ),
                          );
                          _selectedUserId = picked.userId;
                          _youPay = picked.netCents < 0;
                          final expected = _expectedCentsForDirection(picked, _youPay);
                          _amountCtrl.text = expected > 0
                              ? (expected / 100.0).toStringAsFixed(2)
                              : '0.00';
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _receiptRefCtrl,
                    decoration: InputDecoration(
                      hintText: _method == 'upi'
                          ? 'UPI Ref / UTR (optional, for receipt)'
                          : 'Receipt / Transfer Ref (optional)',
                      filled: true,
                      fillColor: colors.inputFill,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: colors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: colors.border),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _noteCtrl,
                    decoration: InputDecoration(
                      hintText: 'Note (optional, e.g. UPI / Cash)',
                      filled: true,
                      fillColor: colors.inputFill,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: colors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: colors.border),
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: TextStyle(color: colors.dangerText, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: (_saving ||
                            !hasPositiveAmount ||
                            (!_isThirdPartyPair && visibleTargets.isEmpty))
                        ? null
                        : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppPalette.emerald600,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    child: Text(
                      _saving ? 'Confirming...' : 'Confirm Receipt',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DirectionPill extends StatelessWidget {
  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback? onTap;

  const _DirectionPill({
    required this.label,
    required this.active,
    this.enabled = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Opacity(
      opacity: enabled ? 1.0 : 0.4,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            color: active ? colors.card : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: active
                ? [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 4, offset: const Offset(0, 1))]
                : null,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: active ? colors.textPrimary : colors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
