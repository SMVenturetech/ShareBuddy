import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/models.dart';
import '../state/app_providers.dart';
import '../utils/split_utils.dart';
import '../utils/ui_helpers.dart';

class SettleUpTarget {
  final String userId;
  final String name;
  final int netCents; // > 0 => they owe you; < 0 => you owe them

  const SettleUpTarget({
    required this.userId,
    required this.name,
    required this.netCents,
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
  });

  @override
  ConsumerState<_SettleUpSheet> createState() => _SettleUpSheetState();
}

class _SettleUpSheetState extends ConsumerState<_SettleUpSheet> {
  late String _selectedUserId;
  late String _groupId;
  late bool _youPay;
  late bool _isThirdPartyPair;
  String? _fromUserId;
  String? _toUserId;
  late TextEditingController _amountCtrl;
  final _noteCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _groupId = widget.initialGroupId ?? widget.groups.first.id;
    _isThirdPartyPair = widget.allMembers != null &&
        widget.allMembers!.length >= 2 &&
        widget.initialFromUserId != null &&
        widget.initialToUserId != null &&
        widget.initialFromUserId != widget.currentUserId &&
        widget.initialToUserId != widget.currentUserId;
    _fromUserId = widget.initialFromUserId;
    _toUserId = widget.initialToUserId;

    final defaultTarget = widget.targets.firstWhere(
      (t) => t.userId == widget.initialTargetUserId,
      orElse: () => widget.targets.firstWhere(
        (t) => t.netCents.abs() > 0,
        orElse: () => widget.targets.first,
      ),
    );
    _selectedUserId = defaultTarget.userId;
    _youPay = defaultTarget.netCents < 0;
    final initialCents = widget.suggestedCents ??
        (defaultTarget.netCents.abs() > 0 ? defaultTarget.netCents.abs() : 0);
    _amountCtrl = TextEditingController(
      text: initialCents > 0 ? (initialCents / 100.0).toStringAsFixed(2) : '',
    );
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _selectFriend(SettleUpTarget target) {
    setState(() {
      _selectedUserId = target.userId;
      _youPay = target.netCents < 0;
      if (target.netCents.abs() > 0) {
        _amountCtrl.text = (target.netCents.abs() / 100.0).toStringAsFixed(2);
      }
      _error = null;
    });
  }

  Future<void> _submit() async {
    final val = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    final cents = (val * 100).round();
    if (cents <= 0) {
      setState(() => _error = 'Enter a valid amount greater than 0.');
      return;
    }

    final fromUserId =
        _isThirdPartyPair ? (_fromUserId ?? '') : (_youPay ? widget.currentUserId : _selectedUserId);
    final toUserId =
        _isThirdPartyPair ? (_toUserId ?? '') : (_youPay ? _selectedUserId : widget.currentUserId);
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
    final target = widget.targets.firstWhere((t) => t.userId == _selectedUserId);
    final selectedGroup = widget.groups.firstWhere(
      (g) => g.id == _groupId,
      orElse: () => widget.groups.first,
    );
    final sym = currencySymbol(selectedGroup.currency);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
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
                        color: AppPalette.slate100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.close_rounded, size: 20, color: AppPalette.slate600),
                    ),
                  ),
                  const Text(
                    'Record a Payment',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.slate900,
                    ),
                  ),
                  const SizedBox(width: 36),
                ],
              ),
            ),
            const Divider(height: 1, color: AppPalette.slate100),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_isThirdPartyPair && widget.allMembers != null) ...[
                    const Text(
                      'Settlement Between Members',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.slate600,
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
                              fillColor: AppPalette.slate50,
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(color: AppPalette.slate200),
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
                              fillColor: AppPalette.slate50,
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(color: AppPalette.slate200),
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
                    const Text(
                      'Select Friend',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.slate600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: widget.targets.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final item = widget.targets[idx];
                          final active = item.userId == _selectedUserId;
                          return InkWell(
                            onTap: () => _selectFriend(item),
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: active ? AppPalette.slate900 : AppPalette.slate50,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: active ? AppPalette.slate900 : AppPalette.slate200,
                                ),
                              ),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 12,
                                    backgroundColor: avatarColorFor(item.userId),
                                    child: Text(
                                      initialsOf(item.name),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    item.shortName,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: active ? Colors.white : AppPalette.slate800,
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
                        color: AppPalette.slate100,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _DirectionPill(
                              label: 'You paid ${target.shortName}',
                              active: _youPay,
                              onTap: () => setState(() => _youPay = true),
                            ),
                          ),
                          Expanded(
                            child: _DirectionPill(
                              label: '${target.shortName} paid you',
                              active: !_youPay,
                              onTap: () => setState(() => _youPay = false),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
                    decoration: BoxDecoration(
                      color: AppPalette.emerald50,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: AppPalette.emerald200),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'SETTLEMENT AMOUNT',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: AppPalette.emerald700,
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
                                color: AppPalette.emerald600.withOpacity(0.6),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IntrinsicWidth(
                              child: TextField(
                                controller: _amountCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 34,
                                  fontWeight: FontWeight.w800,
                                  color: AppPalette.emerald700,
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
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Apply to Group',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.slate600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: _groupId,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: AppPalette.slate50,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: AppPalette.slate200),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: AppPalette.slate200),
                      ),
                    ),
                    items: widget.groups
                        .map((g) => DropdownMenuItem(
                              value: g.id,
                              child: Text('${groupEmojiFor(g.name, g.id)} ${g.name}'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _groupId = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _noteCtrl,
                    decoration: InputDecoration(
                      hintText: 'Note (optional, e.g. UPI / Cash)',
                      filled: true,
                      fillColor: AppPalette.slate50,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: AppPalette.slate200),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: AppPalette.slate200),
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _saving ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppPalette.emerald600,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    child: Text(
                      _saving ? 'Recording...' : 'Confirm Settlement',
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
  final VoidCallback onTap;

  const _DirectionPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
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
            color: active ? AppPalette.slate900 : AppPalette.slate500,
          ),
        ),
      ),
    );
  }
}
