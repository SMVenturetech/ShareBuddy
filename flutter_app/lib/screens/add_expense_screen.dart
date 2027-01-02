import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/offline_queue_service.dart';
import '../state/app_providers.dart';
import '../utils/split_utils.dart';
import '../utils/ui_helpers.dart';
import '../utils/voice_expense_parser.dart';

class AddExpenseScreen extends ConsumerStatefulWidget {
  final List<GroupSummary> groups;
  final String initialGroupId;
  final String currentUserId;
  final GroupDetail? preloadedDetail;
  final ExpenseItem? existingExpense;
  final bool lockGroup;
  final RecurringBillItem? prefillRecurringBill;

  const AddExpenseScreen({
    super.key,
    required this.groups,
    required this.initialGroupId,
    required this.currentUserId,
    this.preloadedDetail,
    this.existingExpense,
    this.lockGroup = false,
    this.prefillRecurringBill,
  });

  @override
  ConsumerState<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _ItemDraft {
  final TextEditingController nameCtrl;
  final TextEditingController amountCtrl;
  final Set<String> sharedBy;

  _ItemDraft({
    String name = '',
    String amount = '',
    required Set<String> sharedBy,
  })  : nameCtrl = TextEditingController(text: name),
        amountCtrl = TextEditingController(text: amount),
        sharedBy = Set<String>.from(sharedBy);

  void dispose() {
    nameCtrl.dispose();
    amountCtrl.dispose();
  }
}

class _AddExpenseScreenState extends ConsumerState<AddExpenseScreen> {
  final _descCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  late String _groupId;
  String? _paidBy;
  bool _multiPayer = false;
  String _splitType = 'equal';
  String _category = 'Food';
  bool _saving = false;
  String? _error;

  String _recurringFreq = 'none'; // 'none' | 'weekly' | 'monthly'
  String _monthlyMode = 'day'; // 'day' | 'weekday'
  int _monthlyDay = DateTime.now().day.clamp(1, 28);
  late final TextEditingController _monthlyDayCtrl =
      TextEditingController(text: '${DateTime.now().day.clamp(1, 28)}');
  int _monthlyOrdinal = 1; // 1st..4th
  int _recurringWeekday = DateTime.now().weekday; // 1=Mon..7=Sun

  String? _seededForGroupId;
  Set<String> _includedUserIds = {};
  final Map<String, TextEditingController> _exactCtrls = {};
  final Map<String, TextEditingController> _percentCtrls = {};
  final Map<String, TextEditingController> _payerCtrls = {};
  final List<_ItemDraft> _itemDrafts = [];
  final TextEditingController _adjustmentCtrl = TextEditingController();
  bool _adjustmentIsDiscount = false;

  final SpeechToText _speech = SpeechToText();
  bool _speechReady = false;
  bool _listening = false;
  String _liveTranscript = '';
  VoiceExpenseDraft? _voiceDraft;
  String? _voiceError;

  bool get _isEditing => widget.existingExpense != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingExpense;
    final rec = widget.prefillRecurringBill;
    if (existing != null) {
      _groupId = existing.groupId;
      _descCtrl.text = existing.description;
      _amountCtrl.text = (existing.amountCents / 100.0).toStringAsFixed(2);
      _splitType = existing.splitType;
      final resolvedCat = categoryVisualFor(existing.category).id;
      _category = resolvedCat == 'settlement' ? 'Other' : resolvedCat;
    } else if (rec != null) {
      _groupId = rec.groupId;
      _descCtrl.text = rec.description;
      _amountCtrl.text = (rec.amountCents / 100.0).toStringAsFixed(2);
      _splitType = rec.splitType;
      final resolvedCat = categoryVisualFor(rec.category).id;
      _category = resolvedCat == 'settlement' ? 'Other' : resolvedCat;
    } else {
      _groupId = widget.initialGroupId;
    }
    if (widget.preloadedDetail != null && widget.preloadedDetail!.group.id == _groupId) {
      _seedMembers(widget.preloadedDetail!);
    }
  }

  @override
  void dispose() {
    _speech.stop();
    _descCtrl.dispose();
    _amountCtrl.dispose();
    _monthlyDayCtrl.dispose();
    _adjustmentCtrl.dispose();
    for (final c in _exactCtrls.values) {
      c.dispose();
    }
    for (final c in _percentCtrls.values) {
      c.dispose();
    }
    for (final c in _payerCtrls.values) {
      c.dispose();
    }
    for (final it in _itemDrafts) {
      it.dispose();
    }
    super.dispose();
  }

  void _disposeMemberControllers() {
    for (final c in _exactCtrls.values) {
      c.dispose();
    }
    for (final c in _percentCtrls.values) {
      c.dispose();
    }
    for (final c in _payerCtrls.values) {
      c.dispose();
    }
    for (final it in _itemDrafts) {
      it.dispose();
    }
    _exactCtrls.clear();
    _percentCtrls.clear();
    _payerCtrls.clear();
    _itemDrafts.clear();
  }

  void _seedMembers(GroupDetail detail) {
    if (_seededForGroupId == detail.group.id) return;
    _seededForGroupId = detail.group.id;
    final members = detail.members;
    final existing = widget.existingExpense;
    final rec = widget.prefillRecurringBill;
    final seededSource = existing != null && existing.groupId == detail.group.id
        ? (
            paidBy: existing.paidBy,
            amountCents: existing.amountCents,
            splits: existing.splits,
            payers: existing.payers,
            items: existing.items,
            adjustmentCents: existing.adjustmentCents,
          )
        : (rec != null && rec.groupId == detail.group.id
            ? (
                paidBy: rec.paidBy,
                amountCents: rec.amountCents,
                splits: rec.splits,
                payers: const <ExpensePayerItem>[],
                items: const <ExpenseLineItem>[],
                adjustmentCents: 0,
              )
            : null);

    _disposeMemberControllers();

    if (seededSource != null) {
      final hasPayer = members.any((m) => m.id == seededSource.paidBy);
      _paidBy = hasPayer ? seededSource.paidBy : members.first.id;
      final splitMap = {for (final s in seededSource.splits) s.userId: s.shareCents};
      final included = splitMap.entries.where((e) => e.value > 0).map((e) => e.key).toSet();
      _includedUserIds = included.isNotEmpty ? included : members.map((m) => m.id).toSet();

      final payerMap = {for (final p in seededSource.payers) p.userId: p.paidCents};
      _multiPayer = seededSource.payers.length > 1;

      for (final m in members) {
        final cents = splitMap[m.id] ?? 0;
        _exactCtrls[m.id] = TextEditingController(
          text: cents > 0 ? (cents / 100.0).toStringAsFixed(2) : '0',
        );
        final pct = seededSource.amountCents > 0 ? (cents * 100.0 / seededSource.amountCents) : 0.0;
        _percentCtrls[m.id] = TextEditingController(text: pct.toStringAsFixed(1));
        final paidCents = _multiPayer
            ? (payerMap[m.id] ?? 0)
            : (m.id == _paidBy ? seededSource.amountCents : 0);
        _payerCtrls[m.id] = TextEditingController(
          text: paidCents > 0 ? (paidCents / 100.0).toStringAsFixed(2) : '0',
        );
      }

      if (seededSource.items.isNotEmpty) {
        for (final it in seededSource.items) {
          _itemDrafts.add(
            _ItemDraft(
              name: it.name,
              amount: (it.amountCents / 100.0).toStringAsFixed(2),
              sharedBy: it.sharedBy.isNotEmpty
                  ? it.sharedBy.toSet()
                  : members.map((m) => m.id).toSet(),
            ),
          );
        }
        _adjustmentIsDiscount = seededSource.adjustmentCents < 0;
        _adjustmentCtrl.text = seededSource.adjustmentCents != 0
            ? (seededSource.adjustmentCents.abs() / 100.0).toStringAsFixed(2)
            : '';
      } else {
        _itemDrafts.add(_ItemDraft(sharedBy: _includedUserIds));
        _adjustmentIsDiscount = false;
        _adjustmentCtrl.clear();
      }
      return;
    }

    final hasCurrent = members.any((m) => m.id == widget.currentUserId);
    _paidBy = hasCurrent ? widget.currentUserId : members.first.id;
    _multiPayer = false;
    _includedUserIds = members.map((m) => m.id).toSet();

    final evenPct = members.isEmpty ? 0 : (100 ~/ members.length);
    for (var i = 0; i < members.length; i++) {
      final m = members[i];
      _exactCtrls[m.id] = TextEditingController(text: '0');
      final pct = i == 0 ? 100 - (evenPct * (members.length - 1)) : evenPct;
      _percentCtrls[m.id] = TextEditingController(text: pct.toString());
      _payerCtrls[m.id] = TextEditingController(text: '0');
    }
    _itemDrafts.add(_ItemDraft(sharedBy: _includedUserIds));
    _adjustmentIsDiscount = false;
    _adjustmentCtrl.clear();
  }

  int _itemsSubtotalCents() {
    var sum = 0;
    for (final it in _itemDrafts) {
      sum += _parseCents(it.amountCtrl.text);
    }
    return sum;
  }

  int _adjustmentCentsValue() {
    final abs = _parseCents(_adjustmentCtrl.text);
    return _adjustmentIsDiscount ? -abs : abs;
  }

  void _syncTotalFromItems() {
    final total = _itemsSubtotalCents() + _adjustmentCentsValue();
    _amountCtrl.text = total > 0 ? (total / 100.0).toStringAsFixed(2) : '';
  }

  List<ExpenseLineItem> _buildPreviewLineItems() {
    final out = <ExpenseLineItem>[];
    for (final it in _itemDrafts) {
      final cents = _parseCents(it.amountCtrl.text);
      if (cents > 0 && it.sharedBy.isNotEmpty) {
        out.add(
          ExpenseLineItem(
            name: it.nameCtrl.text.trim().isEmpty ? 'Item' : it.nameCtrl.text.trim(),
            amountCents: cents,
            sharedBy: it.sharedBy.toList(),
          ),
        );
      }
    }
    return out;
  }

  int _assignedPayersCents(List<AppUser> members) {
    var sum = 0;
    for (final m in members) {
      final val = double.tryParse(_payerCtrls[m.id]?.text.trim() ?? '') ?? 0;
      if (val > 0) sum += (val * 100).round();
    }
    return sum;
  }

  void _redistributePercentsEvenly(List<AppUser> members) {
    final active = members.where((m) => _includedUserIds.contains(m.id)).toList();
    if (active.isEmpty) return;
    final evenPct = 100 ~/ active.length;
    for (var i = 0; i < active.length; i++) {
      final pct = i == 0 ? 100 - (evenPct * (active.length - 1)) : evenPct;
      _percentCtrls[active[i].id]?.text = pct.toString();
    }
  }

  String _currentScheduleRule() {
    if (_recurringFreq == 'weekly') {
      return 'weekly:$_recurringWeekday';
    }
    if (_monthlyMode == 'weekday') {
      return 'monthly_weekday:$_monthlyOrdinal:$_recurringWeekday';
    }
    return 'monthly_day:$_monthlyDay';
  }

  int _parseCents(String raw) {
    final val = double.tryParse(raw.trim());
    if (val == null || val <= 0) return 0;
    return (val * 100).round();
  }

  Future<void> _toggleVoiceListening(GroupDetail detail) async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      if (_liveTranscript.trim().isNotEmpty) {
        _buildVoiceDraftFromTranscript(detail, _liveTranscript);
      }
      return;
    }

    setState(() {
      _voiceError = null;
      _liveTranscript = '';
      _voiceDraft = null;
    });

    try {
      if (!_speechReady) {
        _speechReady = await _speech.initialize(
          onStatus: (status) {
            if (!mounted) return;
            if ((status == 'done' || status == 'notListening') && _listening) {
              setState(() => _listening = false);
              if (_liveTranscript.trim().isNotEmpty && _voiceDraft == null) {
                _buildVoiceDraftFromTranscript(detail, _liveTranscript);
              }
            }
          },
          onError: (err) {
            if (!mounted) return;
            setState(() {
              _listening = false;
              _voiceError = 'Mic error: ${err.errorMsg}';
            });
          },
        );
      }
      if (!_speechReady) {
        setState(() {
          _voiceError = 'Microphone / speech recognition permission not available.';
        });
        return;
      }

      setState(() => _listening = true);
      await _speech.listen(
        listenFor: const Duration(seconds: 20),
        pauseFor: const Duration(seconds: 3),
        onResult: (res) {
          if (!mounted) return;
          setState(() {
            _liveTranscript = res.recognizedWords;
          });
          if (res.finalResult && res.recognizedWords.trim().isNotEmpty) {
            setState(() => _listening = false);
            _buildVoiceDraftFromTranscript(detail, res.recognizedWords);
          }
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _listening = false;
          _voiceError = 'Could not start mic: $e';
        });
      }
    }
  }

  void _buildVoiceDraftFromTranscript(GroupDetail detail, String transcript) {
    final draft = parseVoiceExpense(
      transcript: transcript,
      members: detail.members,
      currentUserId: widget.currentUserId,
      defaultCategory: _category,
      existingDescription: _descCtrl.text,
    );
    setState(() {
      _voiceDraft = draft;
    });
  }

  void _applyVoiceDraft(GroupDetail detail, VoiceExpenseDraft draft) {
    setState(() {
      if (draft.amountCents != null && draft.amountCents! > 0) {
        _amountCtrl.text = (draft.amountCents! / 100.0).toStringAsFixed(2);
      }
      _descCtrl.text = draft.description;
      _category = draft.category;
      if (draft.paidByUserId != null &&
          detail.members.any((m) => m.id == draft.paidByUserId)) {
        _paidBy = draft.paidByUserId;
        _multiPayer = false;
      }
      _splitType = draft.splitType;
      _includedUserIds = draft.includedUserIds.toSet();
      _redistributePercentsEvenly(detail.members);
      _voiceDraft = null;
      _error = null;
    });
  }

  Future<void> _submit(GroupDetail detail) async {
    final description = _descCtrl.text.trim();
    if (description.isEmpty) {
      setState(() => _error = 'Please enter a description for this expense.');
      return;
    }

    final currency = detail.group.currency;
    var totalCents = _parseCents(_amountCtrl.text);
    late Map<String, int> shareMap;
    var adjCents = 0;
    List<Map<String, dynamic>>? itemsPayload;

    if (_splitType == 'items') {
      final builtItems = <ExpenseLineItem>[];
      var itemsSubtotal = 0;
      for (var i = 0; i < _itemDrafts.length; i++) {
        final draft = _itemDrafts[i];
        final name = draft.nameCtrl.text.trim();
        final rawAmt = draft.amountCtrl.text.trim();
        final itemCents = _parseCents(rawAmt);
        if (name.isEmpty && rawAmt.isEmpty) continue;
        if (name.isEmpty) {
          setState(() => _error = 'Item #${i + 1} needs a name.');
          return;
        }
        if (itemCents <= 0) {
          setState(() => _error = 'Item "$name" must be greater than 0.');
          return;
        }
        if (draft.sharedBy.isEmpty) {
          setState(() => _error = 'Select at least one person for "$name".');
          return;
        }
        itemsSubtotal += itemCents;
        builtItems.add(
          ExpenseLineItem(
            name: name,
            amountCents: itemCents,
            sharedBy: draft.sharedBy.toList(),
          ),
        );
      }
      if (builtItems.isEmpty) {
        setState(() => _error = 'Add at least one item for an itemized split.');
        return;
      }
      adjCents = _adjustmentCentsValue();
      totalCents = itemsSubtotal + adjCents;
      if (totalCents <= 0) {
        setState(() => _error = 'Items total plus tax/discount must be greater than 0.');
        return;
      }
      _amountCtrl.text = (totalCents / 100.0).toStringAsFixed(2);
      shareMap = calculateItemizedSplits(builtItems, adjustmentCents: adjCents);
      itemsPayload = builtItems.map((it) => it.toJson()).toList();
    } else {
      if (totalCents <= 0) {
        setState(() => _error = 'Please enter an amount greater than 0.');
        return;
      }
      if (_includedUserIds.isEmpty) {
        setState(() => _error = 'Select at least one person to split with.');
        return;
      }

      final selectedMembers =
          detail.members.where((m) => _includedUserIds.contains(m.id)).toList();

      if (_splitType == 'equal') {
        shareMap = calculateEqualSplits(totalCents, selectedMembers.map((m) => m.id).toList());
      } else if (_splitType == 'exact') {
        shareMap = {};
        var sum = 0;
        for (final m in selectedMembers) {
          final val = double.tryParse(_exactCtrls[m.id]?.text.trim() ?? '') ?? 0;
          if (val < 0) {
            setState(() => _error = 'Amounts cannot be negative.');
            return;
          }
          final cents = (val * 100).round();
          if (cents > 0) shareMap[m.id] = cents;
          sum += cents;
        }
        if (sum != totalCents) {
          setState(() => _error =
              'Exact amounts (${formatCents(sum, currency: currency)}) must equal ${formatCents(totalCents, currency: currency)}.');
          return;
        }
      } else {
        final pctMap = <String, double>{};
        var pctSum = 0.0;
        for (final m in selectedMembers) {
          final pct = double.tryParse(_percentCtrls[m.id]?.text.trim() ?? '') ?? 0;
          if (pct < 0) {
            setState(() => _error = 'Percentages cannot be negative.');
            return;
          }
          pctMap[m.id] = pct;
          pctSum += pct;
        }
        if ((pctSum - 100.0).abs() > 0.5) {
          setState(() => _error =
              'Percentages must add up to 100% (currently ${pctSum.toStringAsFixed(1)}%).');
          return;
        }
        shareMap = calculatePercentageSplits(totalCents, pctMap)
          ..removeWhere((_, v) => v <= 0);
      }
    }

    var primaryPaidBy = _paidBy ?? widget.currentUserId;
    List<Map<String, dynamic>>? payersPayload;
    var paidByDisplayName = detail.members
            .where((m) => m.id == primaryPaidBy)
            .firstOrNull
            ?.name ??
        'Member';

    if (_multiPayer) {
      final list = <Map<String, dynamic>>[];
      var paidSum = 0;
      var maxPaid = -1;
      var topPayerName = 'Member';
      for (final m in detail.members) {
        final val = double.tryParse(_payerCtrls[m.id]?.text.trim() ?? '') ?? 0;
        if (val < 0) {
          setState(() => _error = 'Payer amounts cannot be negative.');
          return;
        }
        final cents = (val * 100).round();
        if (cents > 0) {
          list.add({'userId': m.id, 'paidCents': cents});
          paidSum += cents;
          if (cents > maxPaid) {
            maxPaid = cents;
            primaryPaidBy = m.id;
            topPayerName = m.name;
          }
        }
      }
      if (list.isEmpty || paidSum != totalCents) {
        setState(() => _error =
            'Payer amounts (${formatCents(paidSum, currency: currency)}) must equal total ${formatCents(totalCents, currency: currency)}.');
        return;
      }
      payersPayload = list;
      paidByDisplayName =
          list.length > 1 ? '$topPayerName + ${list.length - 1}' : topPayerName;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final splitsPayload = shareMap.entries
          .map((e) => {'userId': e.key, 'shareCents': e.value})
          .toList();
      final existing = widget.existingExpense;
      if (existing != null) {
        await api.updateExpense(
          groupId: detail.group.id,
          expenseId: existing.id,
          description: description,
          amountCents: totalCents,
          paidBy: primaryPaidBy,
          payers: payersPayload,
          splitType: _splitType,
          adjustmentCents: adjCents,
          items: itemsPayload,
          category: _category,
          expenseDate: existing.expenseDate.isNotEmpty
              ? existing.expenseDate
              : DateTime.now().toIso8601String().substring(0, 10),
          splits: splitsPayload,
        );
      } else {
        final recurringPayload = _recurringFreq == 'none'
            ? null
            : {
                'frequency': _recurringFreq,
                'scheduleRule': _currentScheduleRule(),
              };
        final groupPrefix =
            detail.group.id.length >= 6 ? detail.group.id.substring(0, 6) : detail.group.id;
        final clientMutationId =
            'exp_${DateTime.now().microsecondsSinceEpoch}_$groupPrefix';
        try {
          await api.createExpense(
            groupId: detail.group.id,
            description: description,
            amountCents: totalCents,
            paidBy: primaryPaidBy,
            payers: payersPayload,
            splitType: _splitType,
            adjustmentCents: adjCents,
            items: itemsPayload,
            category: _category,
            expenseDate: DateTime.now().toIso8601String().substring(0, 10),
            splits: splitsPayload,
            recurring: widget.prefillRecurringBill != null ? null : recurringPayload,
            recurringBillId: widget.prefillRecurringBill?.id,
            clientMutationId: clientMutationId,
          );
        } on ApiException catch (e) {
          if (e.statusCode == 0 && widget.prefillRecurringBill == null) {
            await ref.read(offlineQueueServiceProvider).enqueueExpense(
                  QueuedExpenseMutation(
                    localId: clientMutationId,
                    clientMutationId: clientMutationId,
                    groupId: detail.group.id,
                    groupName: detail.group.name,
                    description: description,
                    amountCents: totalCents,
                    paidBy: primaryPaidBy,
                    paidByName: paidByDisplayName,
                    payers: payersPayload,
                    splitType: _splitType,
                    adjustmentCents: adjCents,
                    items: itemsPayload,
                    category: _category,
                    expenseDate: DateTime.now().toIso8601String().substring(0, 10),
                    splits: splitsPayload,
                    recurring: recurringPayload,
                    createdAt: DateTime.now().toIso8601String(),
                  ),
                );
            ref.invalidate(offlineQueueProvider);
            ref.invalidate(pendingExpensesProvider(detail.group.id));
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Offline — saved to Trip Queue & will auto-sync!'),
                ),
              );
              Navigator.of(context).pop(true);
            }
            return;
          }
          rethrow;
        }
      }

      ref.invalidate(groupDetailProvider(detail.group.id));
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
    final detailAsync = ref.watch(groupDetailProvider(_groupId));
    final activeDetail = detailAsync.valueOrNull ??
        (widget.preloadedDetail?.group.id == _groupId ? widget.preloadedDetail : null);

    if (activeDetail != null) {
      _seedMembers(activeDetail);
    }

    final selectedGroup = widget.groups.firstWhere(
      (g) => g.id == _groupId,
      orElse: () => widget.groups.first,
    );
    final colors = AppColors.of(context);
    final isCircle = activeDetail?.group.isCircle ?? selectedGroup.isCircle;
    final accentColor = isCircle ? AppPalette.violet600 : AppPalette.emerald600;
    final accentBg = isCircle ? colors.violetBg : colors.emeraldBg;
    final accentBorder = isCircle ? colors.violetBorder : colors.emeraldBorder;
    final accentText = isCircle ? colors.violetText : colors.emeraldText;
    final currency = activeDetail?.group.currency ?? selectedGroup.currency;
    final symbol = currencySymbol(currency);
    final totalCents = _parseCents(_amountCtrl.text);

    final selectedMembers = activeDetail == null
        ? const <AppUser>[]
        : activeDetail.members.where((m) => _includedUserIds.contains(m.id)).toList();

    return Scaffold(
      backgroundColor: colors.card,
      body: SafeArea(
        child: Column(
          children: [
            // Modal Top Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  InkWell(
                    onTap: () => Navigator.of(context).pop(false),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: colors.pillBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.close_rounded, color: colors.textSecondary),
                    ),
                  ),
                  Column(
                    children: [
                      Text(
                        widget.prefillRecurringBill != null
                            ? 'Post Recurring Bill'
                            : (_isEditing ? 'Edit Expense' : 'Add Expense'),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: accentBg,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: accentBorder),
                        ),
                        child: Text(
                          isCircle
                              ? '🔄 ${selectedGroup.name}'
                              : '🌴 ${selectedGroup.name}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: accentText,
                          ),
                        ),
                      ),
                    ],
                  ),
                  FilledButton(
                    onPressed: (_saving || activeDetail == null) ? null : () => _submit(activeDetail),
                    style: FilledButton.styleFrom(
                      backgroundColor: accentColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(
                      _saving ? '...' : 'Save',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.divider),
            Expanded(
              child: activeDetail == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        if (_error != null) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: colors.dangerBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: colors.dangerBorder),
                            ),
                            child: Text(
                              _error!,
                              style: TextStyle(
                                color: colors.dangerText,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        if (!_isEditing && widget.prefillRecurringBill == null) ...[
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  flex: 7,
                                  child: Container(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 18, horizontal: 14),
                                    decoration: BoxDecoration(
                                      color: colors.cardAlt,
                                      borderRadius: BorderRadius.circular(24),
                                      border: Border.all(color: colors.border),
                                    ),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'TOTAL AMOUNT',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.8,
                                            color: colors.textMuted,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                symbol,
                                                style: TextStyle(
                                                  fontSize: 28,
                                                  fontWeight: FontWeight.w800,
                                                  color: colors.textMuted,
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              IntrinsicWidth(
                                                child: TextField(
                                                  controller: _amountCtrl,
                                                  autofocus: true,
                                                  keyboardType:
                                                      const TextInputType.numberWithOptions(
                                                          decimal: true),
                                                  onChanged: (_) => setState(() {}),
                                                  textAlign: TextAlign.left,
                                                  style: TextStyle(
                                                    fontSize: 34,
                                                    fontWeight: FontWeight.w800,
                                                    color: colors.textPrimary,
                                                  ),
                                                  decoration: InputDecoration(
                                                    hintText: '0.00',
                                                    hintStyle: TextStyle(
                                                        color: colors.textMuted.withOpacity(0.5)),
                                                    border: InputBorder.none,
                                                    isDense: true,
                                                    contentPadding: EdgeInsets.zero,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 3,
                                  child: InkWell(
                                    onTap: _saving
                                        ? null
                                        : () => _toggleVoiceListening(activeDetail),
                                    borderRadius: BorderRadius.circular(24),
                                    child: Container(
                                      padding:
                                          const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                                      decoration: BoxDecoration(
                                        color: _listening ? accentBg : colors.cardAlt,
                                        borderRadius: BorderRadius.circular(24),
                                        border: Border.all(
                                          color: _listening ? accentBorder : colors.border,
                                        ),
                                      ),
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: _listening ? Colors.red : accentColor,
                                              borderRadius: BorderRadius.circular(14),
                                            ),
                                            child: Icon(
                                              _listening ? Icons.stop_rounded : Icons.mic_rounded,
                                              color: Colors.white,
                                              size: 21,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            _listening ? 'Listening...' : 'Voice Add',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: colors.textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            _liveTranscript.isNotEmpty
                                                ? '"$_liveTranscript"'
                                                : 'e.g. "2.5 lakhs"',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: _liveTranscript.isNotEmpty
                                                  ? accentText
                                                  : colors.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_voiceError != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              _voiceError!,
                              style: TextStyle(fontSize: 11, color: colors.dangerText),
                            ),
                          ],
                          if (_voiceDraft != null) ...[
                            const SizedBox(height: 12),
                            Builder(builder: (_) {
                              final draft = _voiceDraft!;
                              final payerName = activeDetail.members
                                      .where((m) => m.id == draft.paidByUserId)
                                      .firstOrNull
                                      ?.shortName ??
                                  'Member';
                              return Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: accentBg,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: accentBorder),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'VOICE DRAFT — PLEASE CONFIRM',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.6,
                                            color: accentText,
                                          ),
                                        ),
                                        IconButton(
                                          onPressed: () => setState(() => _voiceDraft = null),
                                          icon: Icon(Icons.close_rounded, size: 16, color: accentText),
                                          visualDensity: VisualDensity.compact,
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '${draft.isValidAmount ? formatCents(draft.amountCents!, currency: currency) : 'Amount missing'} • ${draft.description}',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Category: ${draft.category} • Paid by $payerName • ${draft.splitType} split (${draft.includedUserIds.length} members)',
                                      style: TextStyle(fontSize: 12, color: colors.textSecondary),
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: OutlinedButton(
                                            onPressed: () => setState(() => _voiceDraft = null),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: colors.textSecondary,
                                              side: BorderSide(color: colors.border),
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(12),
                                              ),
                                            ),
                                            child: const Text('Discard',
                                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          flex: 2,
                                          child: FilledButton(
                                            onPressed: _saving
                                                ? null
                                                : () => _applyVoiceDraft(activeDetail, draft),
                                            style: FilledButton.styleFrom(
                                              backgroundColor: accentColor,
                                              foregroundColor: Colors.white,
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(12),
                                              ),
                                            ),
                                            child: const Text('Confirm & Review',
                                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ] else ...[
                          // Edit / Recurring Bill Full-Width Total Amount
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                            decoration: BoxDecoration(
                              color: colors.cardAlt,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: colors.border),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  'TOTAL AMOUNT',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                    color: colors.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      symbol,
                                      style: TextStyle(
                                        fontSize: 30,
                                        fontWeight: FontWeight.w800,
                                        color: colors.textMuted,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    IntrinsicWidth(
                                      child: TextField(
                                        controller: _amountCtrl,
                                        autofocus: true,
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        onChanged: (_) => setState(() {}),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 36,
                                          fontWeight: FontWeight.w800,
                                          color: colors.textPrimary,
                                        ),
                                        decoration: InputDecoration(
                                          hintText: '0.00',
                                          hintStyle: TextStyle(color: colors.textMuted.withOpacity(0.5)),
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
                        ],
                        const SizedBox(height: 18),
                        Text(
                          'Description',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _descCtrl,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            hintText: 'What was this expense for?',
                            filled: true,
                            fillColor: colors.inputFill,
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
                        const SizedBox(height: 18),
                        Text(
                          'Category',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 40,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: appCategories.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 8),
                            itemBuilder: (_, idx) {
                              final cat = appCategories[idx];
                              final active = _category == cat.id;
                              return InkWell(
                                onTap: () => setState(() => _category = cat.id),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  decoration: BoxDecoration(
                                    color: active ? accentColor : colors.cardAlt,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: active ? accentColor : colors.border,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        cat.icon,
                                        size: 15,
                                        color: active ? Colors.white : colors.textSecondary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        cat.label,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: active ? Colors.white : colors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 18),
                        if (!_multiPayer)
                          Row(
                            children: [
                              if (!widget.lockGroup) ...[
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Group / Circle',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      DropdownButtonFormField<String>(
                                        value: _groupId,
                                        isExpanded: true,
                                        decoration: InputDecoration(
                                          filled: true,
                                          fillColor: colors.inputFill,
                                          contentPadding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 10),
                                          border: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(14),
                                            borderSide: BorderSide(color: colors.border),
                                          ),
                                          enabledBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(14),
                                            borderSide: BorderSide(color: colors.border),
                                          ),
                                        ),
                                        items: widget.groups
                                            .map((g) => DropdownMenuItem(
                                                  value: g.id,
                                                  child: Text(
                                                    '${g.isCircle ? '🔄' : groupEmojiFor(g.name, g.id)} ${g.name}',
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(fontSize: 13),
                                                  ),
                                                ))
                                            .toList(),
                                        onChanged: (_isEditing || widget.prefillRecurringBill != null)
                                            ? null
                                            : (v) {
                                                if (v != null && v != _groupId) {
                                                  setState(() {
                                                    _groupId = v;
                                                    _seededForGroupId = null;
                                                  });
                                                }
                                              },
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'Paid by',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                        if (activeDetail.members.length > 1)
                                          GestureDetector(
                                            onTap: () {
                                              setState(() {
                                                _multiPayer = true;
                                                final assigned =
                                                    _assignedPayersCents(activeDetail.members);
                                                if (assigned == 0 && totalCents > 0) {
                                                  final pid =
                                                      _paidBy ?? activeDetail.members.first.id;
                                                  _payerCtrls[pid]?.text =
                                                      (totalCents / 100.0).toStringAsFixed(2);
                                                }
                                              });
                                            },
                                            child: Text(
                                              '+ Multi-payer',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: accentColor,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    DropdownButtonFormField<String>(
                                      value: _paidBy ?? activeDetail.members.first.id,
                                      isExpanded: true,
                                      decoration: InputDecoration(
                                        filled: true,
                                        fillColor: colors.inputFill,
                                        contentPadding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 10),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(14),
                                          borderSide: BorderSide(color: colors.border),
                                        ),
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(14),
                                          borderSide: BorderSide(color: colors.border),
                                        ),
                                      ),
                                      items: activeDetail.members
                                          .map((m) => DropdownMenuItem(
                                                value: m.id,
                                                child: Text(
                                                  m.id == widget.currentUserId
                                                      ? 'You'
                                                      : m.shortName,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(fontSize: 13),
                                                ),
                                              ))
                                          .toList(),
                                      onChanged: (v) {
                                        if (v != null) setState(() => _paidBy = v);
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        else ...[
                          if (!widget.lockGroup) ...[
                            Text(
                              'Group / Circle',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: colors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<String>(
                              value: _groupId,
                              isExpanded: true,
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: colors.inputFill,
                                contentPadding:
                                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(color: colors.border),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(color: colors.border),
                                ),
                              ),
                              items: widget.groups
                                  .map((g) => DropdownMenuItem(
                                        value: g.id,
                                        child: Text(
                                          '${g.isCircle ? '🔄' : groupEmojiFor(g.name, g.id)} ${g.name}',
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ))
                                  .toList(),
                              onChanged: (_isEditing || widget.prefillRecurringBill != null)
                                  ? null
                                  : (v) {
                                      if (v != null && v != _groupId) {
                                        setState(() {
                                          _groupId = v;
                                          _seededForGroupId = null;
                                        });
                                      }
                                    },
                            ),
                            const SizedBox(height: 14),
                          ],
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Paid by (Multiple People)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textSecondary,
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  setState(() {
                                    var bestId = _paidBy ?? activeDetail.members.first.id;
                                    var bestAmt = -1;
                                    for (final m in activeDetail.members) {
                                      final c = _parseCents(_payerCtrls[m.id]?.text ?? '');
                                      if (c > bestAmt) {
                                        bestAmt = c;
                                        bestId = m.id;
                                      }
                                    }
                                    _paidBy = bestId;
                                    _multiPayer = false;
                                  });
                                },
                                style: TextButton.styleFrom(
                                  foregroundColor: accentColor,
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: const Text(
                                  'Single payer',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Builder(builder: (_) {
                            final assigned = _assignedPayersCents(activeDetail.members);
                            final diff = totalCents - assigned;
                            final balanced = totalCents > 0 && diff == 0;
                            return Container(
                              decoration: BoxDecoration(
                                color: colors.cardAlt,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: colors.border),
                              ),
                              child: Column(
                                children: [
                                  for (var i = 0; i < activeDetail.members.length; i++) ...[
                                    if (i > 0) Divider(height: 1, color: colors.divider),
                                    Builder(builder: (_) {
                                      final m = activeDetail.members[i];
                                      return Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 9),
                                        child: Row(
                                          children: [
                                            UserAvatar(
                                              userId: m.id,
                                              name: m.name,
                                              avatarBytes: m.avatarBytes,
                                              size: 32,
                                              radius: 10,
                                              fontSize: 11,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                m.id == widget.currentUserId
                                                    ? '${m.name} (You)'
                                                    : m.name,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: colors.textPrimary,
                                                ),
                                              ),
                                            ),
                                            SizedBox(
                                              width: 112,
                                              child: TextField(
                                                controller: _payerCtrls[m.id],
                                                keyboardType:
                                                    const TextInputType.numberWithOptions(
                                                        decimal: true),
                                                onChanged: (_) => setState(() {}),
                                                textAlign: TextAlign.right,
                                                style: const TextStyle(
                                                    fontSize: 13, fontWeight: FontWeight.w700),
                                                decoration: InputDecoration(
                                                  prefixText: symbol,
                                                  filled: true,
                                                  fillColor: colors.card,
                                                  isDense: true,
                                                  contentPadding: const EdgeInsets.symmetric(
                                                      horizontal: 10, vertical: 8),
                                                  border: OutlineInputBorder(
                                                    borderRadius: BorderRadius.circular(12),
                                                    borderSide:
                                                        BorderSide(color: colors.border),
                                                  ),
                                                  enabledBorder: OutlineInputBorder(
                                                    borderRadius: BorderRadius.circular(12),
                                                    borderSide:
                                                        BorderSide(color: colors.border),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }),
                                  ],
                                  Divider(height: 1, color: colors.divider),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 10),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'Paid total: ${formatCents(assigned, currency: currency)}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                        Text(
                                          balanced
                                              ? '✓ Matches bill'
                                              : (diff > 0
                                                  ? '${formatCents(diff, currency: currency)} left'
                                                  : '${formatCents(diff.abs(), currency: currency)} over'),
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: balanced
                                                ? AppPalette.emerald600
                                                : AppPalette.amber600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                        if (isCircle)
                          Builder(builder: (_) {
                            final selectedPayerId = _paidBy ?? activeDetail.members.first.id;
                            final payer = activeDetail.members
                                .where((m) => m.id == selectedPayerId)
                                .firstOrNull;
                            if (payer == null ||
                                (payer.upiId != null && payer.upiId!.trim().isNotEmpty)) {
                              return const SizedBox.shrink();
                            }
                            final tip = payer.id == widget.currentUserId
                                ? 'Tip: Add your UPI ID in Profile so circle members can pay you right after expenses are split.'
                                : 'Tip: ${payer.shortName} has not added a UPI ID yet — easy to pay via UPI once they add it.';
                            return Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: colors.violetBg,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: colors.violetBorder),
                                ),
                                child: Text(
                                  tip,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: colors.violetText,
                                  ),
                                ),
                              ),
                            );
                          }),
                        const SizedBox(height: 20),

                        // Step 1: Select Users Involved (hidden in Items mode since each item picks its own members)
                        if (_splitType != 'items') ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Select Users (${_includedUserIds.length}/${activeDetail.members.length})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: colors.textSecondary,
                              ),
                            ),
                            Row(
                              children: [
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      _includedUserIds.clear();
                                    });
                                  },
                                  style: TextButton.styleFrom(
                                    foregroundColor: colors.textMuted,
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                  ),
                                  child: const Text('Clear', style: TextStyle(fontSize: 12)),
                                ),
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      _includedUserIds =
                                          activeDetail.members.map((m) => m.id).toSet();
                                      _redistributePercentsEvenly(activeDetail.members);
                                    });
                                  },
                                  style: TextButton.styleFrom(
                                    foregroundColor: accentColor,
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                  ),
                                  child: const Text(
                                    'All',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (activeDetail.group.isFamilyTrip)
                          Builder(builder: (_) {
                            final families = activeDetail.members
                                .map((m) => m.familyGroup?.trim() ?? '')
                                .where((f) => f.isNotEmpty)
                                .toSet()
                                .toList()
                              ..sort();
                            if (families.isEmpty) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final fam in families)
                                    Builder(builder: (_) {
                                      final famMemberIds = activeDetail.members
                                          .where((m) => m.familyGroup?.trim() == fam)
                                          .map((m) => m.id)
                                          .toList();
                                      final allIn = famMemberIds.isNotEmpty &&
                                          famMemberIds.every((id) => _includedUserIds.contains(id));
                                      return FilterChip(
                                        selected: allIn,
                                        selectedColor: accentBg,
                                        label: Text(
                                          '$fam (${famMemberIds.length})',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: allIn ? accentText : colors.textSecondary,
                                          ),
                                        ),
                                        onSelected: (_) {
                                          setState(() {
                                            if (allIn) {
                                              _includedUserIds.removeAll(famMemberIds);
                                            } else {
                                              _includedUserIds.addAll(famMemberIds);
                                            }
                                            _redistributePercentsEvenly(activeDetail.members);
                                          });
                                        },
                                      );
                                    }),
                                ],
                              ),
                            );
                          }),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: activeDetail.members.map((m) {
                            final picked = _includedUserIds.contains(m.id);
                            return InkWell(
                              onTap: () {
                                setState(() {
                                  if (picked) {
                                    _includedUserIds.remove(m.id);
                                  } else {
                                    _includedUserIds.add(m.id);
                                  }
                                  _redistributePercentsEvenly(activeDetail.members);
                                });
                              },
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                decoration: BoxDecoration(
                                  color: picked ? accentColor : colors.cardAlt,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: picked ? accentColor : colors.border,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      picked ? Icons.check_circle_rounded : Icons.circle_outlined,
                                      size: 15,
                                      color: picked ? Colors.white : colors.textMuted,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      m.id == widget.currentUserId ? 'You' : m.shortName,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: picked ? Colors.white : colors.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 20),
                        ],

                        // Step 2: Split Share Method
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Split Share',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: colors.textSecondary,
                              ),
                            ),
                            if (_splitType == 'equal' && _includedUserIds.isNotEmpty)
                              Text(
                                '${formatCents(totalCents ~/ _includedUserIds.length, currency: currency)} / person',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: accentColor,
                                ),
                              )
                            else if (_splitType == 'percentage' && _includedUserIds.isNotEmpty)
                              TextButton(
                                onPressed: () => setState(
                                    () => _redistributePercentsEvenly(activeDetail.members)),
                                style: TextButton.styleFrom(
                                  foregroundColor: accentColor,
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: const Text('Split % evenly',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: colors.pillBg,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            children: [
                              _SplitTab(
                                label: 'Equal',
                                active: _splitType == 'equal',
                                onTap: () => setState(() {
                                  _splitType = 'equal';
                                  _error = null;
                                }),
                              ),
                              _SplitTab(
                                label: 'Exact',
                                active: _splitType == 'exact',
                                onTap: () => setState(() {
                                  _splitType = 'exact';
                                  _error = null;
                                }),
                              ),
                              _SplitTab(
                                label: '%',
                                active: _splitType == 'percentage',
                                onTap: () => setState(() {
                                  _splitType = 'percentage';
                                  _error = null;
                                }),
                              ),
                              _SplitTab(
                                label: 'Items',
                                active: _splitType == 'items',
                                onTap: () => setState(() {
                                  _splitType = 'items';
                                  _error = null;
                                  if (_itemsSubtotalCents() > 0) {
                                    _syncTotalFromItems();
                                  }
                                }),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (_splitType == 'items')
                          _buildItemizedSplitCard(
                            activeDetail,
                            currency,
                            symbol,
                            accentColor,
                            accentBg,
                            accentText,
                          )
                        else
                          Container(
                            decoration: BoxDecoration(
                              color: colors.cardAlt,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: colors.border),
                            ),
                            child: selectedMembers.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Text(
                                      'Select at least one user above to calculate their share.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(fontSize: 12, color: colors.textMuted),
                                    ),
                                  )
                                : Column(
                                    children: [
                                      for (var i = 0; i < selectedMembers.length; i++) ...[
                                        if (i > 0) Divider(height: 1, color: colors.divider),
                                        _buildMemberRow(
                                          selectedMembers[i],
                                          currency,
                                          symbol,
                                          totalCents,
                                          accentColor,
                                        ),
                                      ],
                                    ],
                                  ),
                          ),

                        // Step 3: Schedule / Recurring Bill Reminder (One-time / Weekly / Monthly)
                        if (!_isEditing && widget.prefillRecurringBill == null) ...[
                          const SizedBox(height: 20),
                          Text(
                            'Schedule / Reminder',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: colors.pillBg,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                _SplitTab(
                                  label: 'One-time',
                                  active: _recurringFreq == 'none',
                                  onTap: () => setState(() => _recurringFreq = 'none'),
                                ),
                                _SplitTab(
                                  label: 'Weekly',
                                  active: _recurringFreq == 'weekly',
                                  onTap: () => setState(() => _recurringFreq = 'weekly'),
                                ),
                                _SplitTab(
                                  label: 'Monthly',
                                  active: _recurringFreq == 'monthly',
                                  onTap: () => setState(() => _recurringFreq = 'monthly'),
                                ),
                              ],
                            ),
                          ),
                          if (_recurringFreq == 'weekly') ...[
                            const SizedBox(height: 10),
                            DropdownButtonFormField<int>(
                              value: _recurringWeekday,
                              decoration: InputDecoration(
                                labelText: 'Repeat every week on',
                                filled: true,
                                fillColor: colors.inputFill,
                                contentPadding:
                                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(color: colors.border),
                                ),
                              ),
                              items: List.generate(
                                7,
                                (idx) => DropdownMenuItem(
                                  value: idx + 1,
                                  child: Text('Every ${weekdayLabels[idx + 1]}'),
                                ),
                              ),
                              onChanged: (v) {
                                if (v != null) setState(() => _recurringWeekday = v);
                              },
                            ),
                          ] else if (_recurringFreq == 'monthly') ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: ChoiceChip(
                                    label: const Text('Day of month', style: TextStyle(fontSize: 12)),
                                    selected: _monthlyMode == 'day',
                                    onSelected: (_) => setState(() => _monthlyMode = 'day'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: ChoiceChip(
                                    label: const Text('Specific weekday', style: TextStyle(fontSize: 12)),
                                    selected: _monthlyMode == 'weekday',
                                    onSelected: (_) => setState(() => _monthlyMode = 'weekday'),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            if (_monthlyMode == 'day')
                              TextField(
                                controller: _monthlyDayCtrl,
                                keyboardType: TextInputType.number,
                                maxLength: 2,
                                onChanged: (raw) {
                                  final parsed = int.tryParse(raw.trim());
                                  setState(() {
                                    _monthlyDay = (parsed ?? _monthlyDay).clamp(1, 28);
                                  });
                                },
                                decoration: InputDecoration(
                                  labelText: 'Day of month (1–28)',
                                  hintText: 'e.g. 5 for every 5th',
                                  counterText: '',
                                  helperText:
                                      'Posts reminder on the ${ordinalDaySuffix(_monthlyDay)} of every month',
                                  prefixIcon: const Icon(Icons.calendar_today_rounded, size: 18),
                                  filled: true,
                                  fillColor: colors.inputFill,
                                  contentPadding:
                                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(color: colors.border),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(color: colors.border),
                                  ),
                                ),
                              )
                            else
                              Row(
                                children: [
                                  Expanded(
                                    child: DropdownButtonFormField<int>(
                                      value: _monthlyOrdinal,
                                      decoration: InputDecoration(
                                        labelText: 'Week',
                                        filled: true,
                                        fillColor: colors.inputFill,
                                        contentPadding:
                                            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(14),
                                          borderSide: BorderSide(color: colors.border),
                                        ),
                                      ),
                                      items: List.generate(
                                        4,
                                        (i) => DropdownMenuItem(
                                          value: i + 1,
                                          child: Text(ordinalLabels[i + 1]),
                                        ),
                                      ),
                                      onChanged: (v) {
                                        if (v != null) setState(() => _monthlyOrdinal = v);
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    flex: 2,
                                    child: DropdownButtonFormField<int>(
                                      value: _recurringWeekday,
                                      decoration: InputDecoration(
                                        labelText: 'Day',
                                        filled: true,
                                        fillColor: colors.inputFill,
                                        contentPadding:
                                            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(14),
                                          borderSide: BorderSide(color: colors.border),
                                        ),
                                      ),
                                      items: List.generate(
                                        7,
                                        (i) => DropdownMenuItem(
                                          value: i + 1,
                                          child: Text(weekdayLabels[i + 1]),
                                        ),
                                      ),
                                      onChanged: (v) {
                                        if (v != null) setState(() => _recurringWeekday = v);
                                      },
                                    ),
                                  ),
                                ],
                              ),
                          ],
                          if (_recurringFreq != 'none') ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: accentBg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: accentBorder),
                              ),
                              child: Text(
                                'Due notification: ${computeRecurringPreviewDate(_recurringFreq, _currentScheduleRule())} (${describeRecurringRule(_recurringFreq, _currentScheduleRule())})',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: accentText,
                                ),
                              ),
                            ),
                          ],
                        ],

                        const SizedBox(height: 22),
                        FilledButton(
                          onPressed: _saving ? null : () => _submit(activeDetail),
                          style: FilledButton.styleFrom(
                            backgroundColor: accentColor,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                          child: Text(
                            _saving
                                ? 'Saving...'
                                : (widget.prefillRecurringBill != null
                                    ? 'Post Updated Bill'
                                    : (_isEditing ? 'Save Changes' : 'Add Expense')),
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

  Widget _buildItemizedSplitCard(
    GroupDetail detail,
    String currency,
    String symbol,
    Color accentColor,
    Color accentBg,
    Color accentText,
  ) {
    final colors = AppColors.of(context);
    final members = detail.members;
    final itemsSubtotal = _itemsSubtotalCents();
    final adjCents = _adjustmentCentsValue();
    final computedTotal = itemsSubtotal + adjCents;
    final previewItems = _buildPreviewLineItems();
    final previewShares = previewItems.isNotEmpty && computedTotal > 0
        ? calculateItemizedSplits(previewItems, adjustmentCents: adjCents)
        : <String, int>{};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var idx = 0; idx < _itemDrafts.length; idx++) ...[
          if (idx > 0) const SizedBox(height: 10),
          Builder(builder: (_) {
            final draft = _itemDrafts[idx];
            final itemCents = _parseCents(draft.amountCtrl.text);
            final allSelected =
                members.isNotEmpty && members.every((m) => draft.sharedBy.contains(m.id));
            final perHeadCents = (itemCents > 0 && draft.sharedBy.isNotEmpty)
                ? (itemCents ~/ draft.sharedBy.length)
                : 0;
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.cardAlt,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: draft.nameCtrl,
                          textCapitalization: TextCapitalization.sentences,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          decoration: InputDecoration(
                            hintText: 'Item #${idx + 1} (e.g. Pizza)',
                            filled: true,
                            fillColor: colors.card,
                            isDense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: colors.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: colors.border),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: draft.amountCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          textAlign: TextAlign.right,
                          onChanged: (_) => setState(() {
                            _syncTotalFromItems();
                          }),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          decoration: InputDecoration(
                            prefixText: symbol,
                            hintText: '0.00',
                            filled: true,
                            fillColor: colors.card,
                            isDense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: colors.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: colors.border),
                            ),
                          ),
                        ),
                      ),
                      if (_itemDrafts.length > 1) ...[
                        const SizedBox(width: 4),
                        IconButton(
                          onPressed: () {
                            setState(() {
                              final removed = _itemDrafts.removeAt(idx);
                              removed.dispose();
                              _syncTotalFromItems();
                            });
                          },
                          icon: Icon(Icons.delete_outline_rounded,
                              size: 19, color: colors.textMuted),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Shared by (${draft.sharedBy.length}/${members.length})',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: colors.textMuted,
                        ),
                      ),
                      Row(
                        children: [
                          if (perHeadCents > 0)
                            Text(
                              '${formatCents(perHeadCents, currency: currency)} / ea',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: accentColor,
                              ),
                            ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                if (allSelected) {
                                  draft.sharedBy.clear();
                                } else {
                                  draft.sharedBy.addAll(members.map((m) => m.id));
                                }
                              });
                            },
                            child: Text(
                              allSelected ? 'None' : 'All',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: accentColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: members.map((m) {
                      final picked = draft.sharedBy.contains(m.id);
                      return InkWell(
                        onTap: () {
                          setState(() {
                            if (picked) {
                              draft.sharedBy.remove(m.id);
                            } else {
                              draft.sharedBy.add(m.id);
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: picked ? accentColor : colors.card,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: picked ? accentColor : colors.border,
                            ),
                          ),
                          child: Text(
                            m.id == widget.currentUserId ? 'You' : m.shortName,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: picked ? Colors.white : colors.textSecondary,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            );
          }),
        ],
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () {
            setState(() {
              _itemDrafts.add(
                _ItemDraft(sharedBy: members.map((m) => m.id).toSet()),
              );
            });
          },
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add Another Item'),
          style: OutlinedButton.styleFrom(
            foregroundColor: accentColor,
            side: BorderSide(color: accentColor.withOpacity(0.5)),
            padding: const EdgeInsets.symmetric(vertical: 11),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.cardAlt,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tax / Tip / Discount',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text('+ Tax/Tip', style: TextStyle(fontSize: 11)),
                          selected: !_adjustmentIsDiscount,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) {
                            setState(() {
                              _adjustmentIsDiscount = false;
                              _syncTotalFromItems();
                            });
                          },
                        ),
                        const SizedBox(width: 6),
                        ChoiceChip(
                          label: const Text('- Discount', style: TextStyle(fontSize: 11)),
                          selected: _adjustmentIsDiscount,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) {
                            setState(() {
                              _adjustmentIsDiscount = true;
                              _syncTotalFromItems();
                            });
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 105,
                child: TextField(
                  controller: _adjustmentCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.right,
                  onChanged: (_) => setState(() {
                    _syncTotalFromItems();
                  }),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    prefixText: '${_adjustmentIsDiscount ? '-' : '+'}$symbol',
                    hintText: '0.00',
                    filled: true,
                    fillColor: colors.card,
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: colors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: colors.border),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (previewShares.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: accentBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Itemized Bill Total',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accentText,
                      ),
                    ),
                    Text(
                      formatCents(computedTotal, currency: currency),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: accentText,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in members.where((m) => (previewShares[m.id] ?? 0) > 0))
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: colors.card,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${m.id == widget.currentUserId ? 'You' : m.shortName}: ${formatCents(previewShares[m.id] ?? 0, currency: currency)}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMemberRow(
    AppUser member,
    String currency,
    String symbol,
    int totalCents,
    Color accentColor,
  ) {
    final equalShares = (_includedUserIds.isNotEmpty && totalCents > 0)
        ? calculateEqualSplits(totalCents, _includedUserIds.toList())
        : <String, int>{};
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          UserAvatar(
            userId: member.id,
            name: member.name,
            avatarBytes: member.avatarBytes,
            size: 34,
            radius: 11,
            fontSize: 11,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              member.name,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
          if (_splitType == 'equal') ...[
            Text(
              formatCents(equalShares[member.id] ?? 0, currency: currency),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: accentColor,
              ),
            ),
          ] else if (_splitType == 'exact') ...[
            SizedBox(
              width: 110,
              child: TextField(
                controller: _exactCtrls[member.id],
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                decoration: InputDecoration(
                  prefixText: symbol,
                  filled: true,
                  fillColor: colors.card,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: colors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: colors.border),
                  ),
                ),
              ),
            ),
          ] else ...[
            Builder(builder: (_) {
              final pct = double.tryParse(_percentCtrls[member.id]?.text ?? '') ?? 0;
              final previewCents = ((totalCents * pct) / 100.0).round();
              return Row(
                children: [
                  Text(
                    formatCents(previewCents, currency: currency),
                    style: TextStyle(fontSize: 11, color: colors.textMuted),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 82,
                    child: TextField(
                      controller: _percentCtrls[member.id],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      decoration: InputDecoration(
                        suffixText: '%',
                        filled: true,
                        fillColor: colors.card,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: colors.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: colors.border),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _SplitTab extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _SplitTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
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
