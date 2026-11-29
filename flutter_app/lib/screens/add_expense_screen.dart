import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/models.dart';
import '../state/app_providers.dart';
import '../utils/split_utils.dart';
import '../utils/ui_helpers.dart';

class AddExpenseScreen extends ConsumerStatefulWidget {
  final List<GroupSummary> groups;
  final String initialGroupId;
  final String currentUserId;
  final GroupDetail? preloadedDetail;
  final ExpenseItem? existingExpense;

  const AddExpenseScreen({
    super.key,
    required this.groups,
    required this.initialGroupId,
    required this.currentUserId,
    this.preloadedDetail,
    this.existingExpense,
  });

  @override
  ConsumerState<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends ConsumerState<AddExpenseScreen> {
  final _descCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  late String _groupId;
  String? _paidBy;
  String _splitType = 'equal';
  String _category = 'Food';
  bool _saving = false;
  String? _error;

  String? _seededForGroupId;
  Set<String> _includedUserIds = {};
  final Map<String, TextEditingController> _exactCtrls = {};
  final Map<String, TextEditingController> _percentCtrls = {};

  bool get _isEditing => widget.existingExpense != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingExpense;
    if (existing != null) {
      _groupId = existing.groupId;
      _descCtrl.text = existing.description;
      _amountCtrl.text = (existing.amountCents / 100.0).toStringAsFixed(2);
      _splitType = existing.splitType;
      final resolvedCat = categoryVisualFor(existing.category).id;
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
    _descCtrl.dispose();
    _amountCtrl.dispose();
    for (final c in _exactCtrls.values) {
      c.dispose();
    }
    for (final c in _percentCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _seedMembers(GroupDetail detail) {
    if (_seededForGroupId == detail.group.id) return;
    _seededForGroupId = detail.group.id;
    final members = detail.members;
    final existing = widget.existingExpense;

    if (existing != null && existing.groupId == detail.group.id) {
      final hasPayer = members.any((m) => m.id == existing.paidBy);
      _paidBy = hasPayer ? existing.paidBy : members.first.id;
      final splitMap = {for (final s in existing.splits) s.userId: s.shareCents};
      final included = splitMap.entries.where((e) => e.value > 0).map((e) => e.key).toSet();
      _includedUserIds = included.isNotEmpty ? included : members.map((m) => m.id).toSet();

      for (final c in _exactCtrls.values) {
        c.dispose();
      }
      for (final c in _percentCtrls.values) {
        c.dispose();
      }
      _exactCtrls.clear();
      _percentCtrls.clear();

      for (final m in members) {
        final cents = splitMap[m.id] ?? 0;
        _exactCtrls[m.id] = TextEditingController(
          text: cents > 0 ? (cents / 100.0).toStringAsFixed(2) : '0',
        );
        final pct = existing.amountCents > 0 ? (cents * 100.0 / existing.amountCents) : 0.0;
        _percentCtrls[m.id] = TextEditingController(text: pct.toStringAsFixed(1));
      }
      return;
    }

    final hasCurrent = members.any((m) => m.id == widget.currentUserId);
    _paidBy = hasCurrent ? widget.currentUserId : members.first.id;
    _includedUserIds = members.map((m) => m.id).toSet();

    for (final c in _exactCtrls.values) {
      c.dispose();
    }
    for (final c in _percentCtrls.values) {
      c.dispose();
    }
    _exactCtrls.clear();
    _percentCtrls.clear();

    final evenPct = members.isEmpty ? 0 : (100 ~/ members.length);
    for (var i = 0; i < members.length; i++) {
      final m = members[i];
      _exactCtrls[m.id] = TextEditingController(text: '0');
      final pct = i == 0 ? 100 - (evenPct * (members.length - 1)) : evenPct;
      _percentCtrls[m.id] = TextEditingController(text: pct.toString());
    }
  }

  int _parseCents(String raw) {
    final val = double.tryParse(raw.trim());
    if (val == null || val <= 0) return 0;
    return (val * 100).round();
  }

  Future<void> _submit(GroupDetail detail) async {
    final description = _descCtrl.text.trim();
    final totalCents = _parseCents(_amountCtrl.text);

    if (description.isEmpty) {
      setState(() => _error = 'Please enter a description for this expense.');
      return;
    }
    if (totalCents <= 0) {
      setState(() => _error = 'Please enter an amount greater than 0.');
      return;
    }

    late Map<String, int> shareMap;

    if (_splitType == 'equal') {
      if (_includedUserIds.isEmpty) {
        setState(() => _error = 'Select at least one person to split with.');
        return;
      }
      final ordered = detail.members
          .where((m) => _includedUserIds.contains(m.id))
          .map((m) => m.id)
          .toList();
      shareMap = calculateEqualSplits(totalCents, ordered);
    } else if (_splitType == 'exact') {
      shareMap = {};
      var sum = 0;
      for (final m in detail.members) {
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
        final currency = detail.group.currency;
        setState(() => _error =
            'Exact amounts (${formatCents(sum, currency: currency)}) must equal ${formatCents(totalCents, currency: currency)}.');
        return;
      }
    } else {
      final pctMap = <String, double>{};
      var pctSum = 0.0;
      for (final m in detail.members) {
        final pct = double.tryParse(_percentCtrls[m.id]?.text.trim() ?? '') ?? 0;
        if (pct < 0) {
          setState(() => _error = 'Percentages cannot be negative.');
          return;
        }
        pctMap[m.id] = pct;
        pctSum += pct;
      }
      if ((pctSum - 100.0).abs() > 0.5) {
        setState(() =>
            _error = 'Percentages must add up to 100% (currently ${pctSum.toStringAsFixed(1)}%).');
        return;
      }
      shareMap = calculatePercentageSplits(totalCents, pctMap)
        ..removeWhere((_, v) => v <= 0);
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
          paidBy: _paidBy ?? widget.currentUserId,
          splitType: _splitType,
          category: _category,
          expenseDate: existing.expenseDate.isNotEmpty
              ? existing.expenseDate
              : DateTime.now().toIso8601String().substring(0, 10),
          splits: splitsPayload,
        );
      } else {
        await api.createExpense(
          groupId: detail.group.id,
          description: description,
          amountCents: totalCents,
          paidBy: _paidBy ?? widget.currentUserId,
          splitType: _splitType,
          category: _category,
          expenseDate: DateTime.now().toIso8601String().substring(0, 10),
          splits: splitsPayload,
        );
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
    final currency = activeDetail?.group.currency ?? selectedGroup.currency;
    final symbol = currencySymbol(currency);
    final totalCents = _parseCents(_amountCtrl.text);

    return Scaffold(
      backgroundColor: Colors.white,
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
                        color: AppPalette.slate100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.close_rounded, color: AppPalette.slate600),
                    ),
                  ),
                  Text(
                    _isEditing ? 'Edit Expense' : 'Add Expense',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.slate900,
                    ),
                  ),
                  FilledButton(
                    onPressed: (_saving || activeDetail == null) ? null : () => _submit(activeDetail),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppPalette.emerald600,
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
            const Divider(height: 1, color: AppPalette.slate100),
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
                              color: const Color(0xFFFFF1F2),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFFFECDD3)),
                            ),
                            child: Text(
                              _error!,
                              style: const TextStyle(
                                color: Color(0xFFBE123C),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        // Large Bold Currency Input
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                          decoration: BoxDecoration(
                            color: AppPalette.slate50,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: AppPalette.slate200),
                          ),
                          child: Column(
                            children: [
                              const Text(
                                'TOTAL AMOUNT',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  color: AppPalette.slate400,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    symbol,
                                    style: const TextStyle(
                                      fontSize: 30,
                                      fontWeight: FontWeight.w800,
                                      color: AppPalette.slate400,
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
                                      style: const TextStyle(
                                        fontSize: 36,
                                        fontWeight: FontWeight.w800,
                                        color: AppPalette.slate900,
                                      ),
                                      decoration: const InputDecoration(
                                        hintText: '0.00',
                                        hintStyle: TextStyle(color: Color(0xFFCBD5E1)),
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
                        const SizedBox(height: 18),
                        const Text(
                          'Description',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppPalette.slate600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _descCtrl,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            hintText: 'What was this expense for?',
                            filled: true,
                            fillColor: AppPalette.slate50,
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
                        const SizedBox(height: 18),
                        const Text(
                          'Category',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppPalette.slate600,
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
                                    color: active ? AppPalette.slate900 : Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: active ? AppPalette.slate900 : AppPalette.slate200,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        cat.icon,
                                        size: 15,
                                        color: active ? Colors.white : AppPalette.slate600,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        cat.label,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: active ? Colors.white : AppPalette.slate600,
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
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Group',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppPalette.slate600,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  DropdownButtonFormField<String>(
                                    value: _groupId,
                                    isExpanded: true,
                                    decoration: InputDecoration(
                                      filled: true,
                                      fillColor: AppPalette.slate50,
                                      contentPadding:
                                          const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: const BorderSide(color: AppPalette.slate200),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: const BorderSide(color: AppPalette.slate200),
                                      ),
                                    ),
                                    items: widget.groups
                                        .map((g) => DropdownMenuItem(
                                              value: g.id,
                                              child: Text(
                                                '${groupEmojiFor(g.name, g.id)} ${g.name}',
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(fontSize: 13),
                                              ),
                                            ))
                                        .toList(),
                                    onChanged: _isEditing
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
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Paid by',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppPalette.slate600,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  DropdownButtonFormField<String>(
                                    value: _paidBy ?? activeDetail.members.first.id,
                                    isExpanded: true,
                                    decoration: InputDecoration(
                                      filled: true,
                                      fillColor: AppPalette.slate50,
                                      contentPadding:
                                          const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: const BorderSide(color: AppPalette.slate200),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: const BorderSide(color: AppPalette.slate200),
                                      ),
                                    ),
                                    items: activeDetail.members
                                        .map((m) => DropdownMenuItem(
                                              value: m.id,
                                              child: Text(
                                                m.id == widget.currentUserId ? 'You' : m.shortName,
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
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Split Method',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.slate600,
                              ),
                            ),
                            if (_splitType == 'equal' && _includedUserIds.isNotEmpty)
                              Text(
                                '${formatCents(totalCents ~/ _includedUserIds.length, currency: currency)} / person',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppPalette.emerald600,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: AppPalette.slate100,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            children: [
                              _SplitTab(
                                label: 'Equally',
                                active: _splitType == 'equal',
                                onTap: () => setState(() {
                                  _splitType = 'equal';
                                  _error = null;
                                }),
                              ),
                              _SplitTab(
                                label: 'Exact Amounts',
                                active: _splitType == 'exact',
                                onTap: () => setState(() {
                                  _splitType = 'exact';
                                  _error = null;
                                }),
                              ),
                              _SplitTab(
                                label: 'Percentages',
                                active: _splitType == 'percentage',
                                onTap: () => setState(() {
                                  _splitType = 'percentage';
                                  _error = null;
                                }),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          decoration: BoxDecoration(
                            color: AppPalette.slate50,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppPalette.slate200),
                          ),
                          child: Column(
                            children: [
                              for (var i = 0; i < activeDetail.members.length; i++) ...[
                                if (i > 0)
                                  const Divider(height: 1, color: AppPalette.slate200),
                                _buildMemberRow(activeDetail.members[i], currency, symbol, totalCents),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                        FilledButton(
                          onPressed: _saving ? null : () => _submit(activeDetail),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppPalette.emerald600,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                          child: Text(
                            _saving
                                ? 'Saving...'
                                : (_isEditing ? 'Save Changes' : 'Add Expense'),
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

  Widget _buildMemberRow(AppUser member, String currency, String symbol, int totalCents) {
    final checked = _includedUserIds.contains(member.id);
    final equalShares = (_includedUserIds.isNotEmpty && totalCents > 0)
        ? calculateEqualSplits(totalCents, _includedUserIds.toList())
        : <String, int>{};

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: avatarColorFor(member.id),
              borderRadius: BorderRadius.circular(11),
            ),
            alignment: Alignment.center,
            child: Text(
              initialsOf(member.name),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              member.name,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppPalette.slate800,
              ),
            ),
          ),
          if (_splitType == 'equal') ...[
            Text(
              checked ? formatCents(equalShares[member.id] ?? 0, currency: currency) : '${symbol}0.00',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppPalette.slate800,
              ),
            ),
            const SizedBox(width: 10),
            InkWell(
              onTap: () {
                setState(() {
                  if (checked) {
                    _includedUserIds.remove(member.id);
                  } else {
                    _includedUserIds.add(member.id);
                  }
                });
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: checked ? AppPalette.emerald600 : Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: checked ? AppPalette.emerald600 : const Color(0xFFCBD5E1),
                  ),
                ),
                child: checked
                    ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                    : null,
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
                  fillColor: Colors.white,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppPalette.slate200),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppPalette.slate200),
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
                    style: const TextStyle(fontSize: 11, color: AppPalette.slate400),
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
                        fillColor: Colors.white,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppPalette.slate200),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: AppPalette.slate200),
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
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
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
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: active ? AppPalette.slate900 : AppPalette.slate500,
            ),
          ),
        ),
      ),
    );
  }
}
