import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/models.dart';
import '../state/app_providers.dart';
import '../utils/split_utils.dart';

class AddExpenseScreen extends ConsumerStatefulWidget {
  final GroupDetail detail;
  final String currentUserId;

  const AddExpenseScreen({
    super.key,
    required this.detail,
    required this.currentUserId,
  });

  @override
  ConsumerState<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends ConsumerState<AddExpenseScreen> {
  final _descCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  late String _paidBy;
  String _splitType = 'equal';
  String _category = 'general';
  bool _saving = false;
  String? _error;

  late Set<String> _includedUserIds;
  final Map<String, TextEditingController> _exactCtrls = {};
  final Map<String, TextEditingController> _percentCtrls = {};

  @override
  void initState() {
    super.initState();
    final members = widget.detail.members;
    final hasCurrent = members.any((m) => m.id == widget.currentUserId);
    _paidBy = hasCurrent ? widget.currentUserId : members.first.id;
    _includedUserIds = members.map((m) => m.id).toSet();

    final evenPercent = members.isEmpty ? 0.0 : (100.0 / members.length);
    for (final m in members) {
      _exactCtrls[m.id] = TextEditingController(text: '0');
      _percentCtrls[m.id] = TextEditingController(text: evenPercent.toStringAsFixed(1));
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

  int _parseCents(String raw) {
    final val = double.tryParse(raw.trim());
    if (val == null || val <= 0) return 0;
    return (val * 100).round();
  }

  Future<void> _submit() async {
    final description = _descCtrl.text.trim();
    final totalCents = _parseCents(_amountCtrl.text);

    if (description.isEmpty) {
      setState(() => _error = 'Please enter an expense description.');
      return;
    }
    if (totalCents <= 0) {
      setState(() => _error = 'Please enter a valid amount greater than 0.');
      return;
    }

    late Map<String, int> shareMap;

    if (_splitType == 'equal') {
      if (_includedUserIds.isEmpty) {
        setState(() => _error = 'Select at least one member to split with.');
        return;
      }
      final ordered = widget.detail.members
          .where((m) => _includedUserIds.contains(m.id))
          .map((m) => m.id)
          .toList();
      shareMap = calculateEqualSplits(totalCents, ordered);
    } else if (_splitType == 'exact') {
      shareMap = {};
      var sum = 0;
      for (final m in widget.detail.members) {
        final val = double.tryParse(_exactCtrls[m.id]!.text.trim()) ?? 0;
        if (val < 0) {
          setState(() => _error = 'Amounts cannot be negative.');
          return;
        }
        final cents = (val * 100).round();
        if (cents > 0) {
          shareMap[m.id] = cents;
        }
        sum += cents;
      }
      if (sum != totalCents) {
        final currency = widget.detail.group.currency;
        setState(() => _error =
            'Exact splits (${formatCents(sum, currency: currency)}) must equal total (${formatCents(totalCents, currency: currency)}).');
        return;
      }
    } else {
      final pctMap = <String, double>{};
      var pctSum = 0.0;
      for (final m in widget.detail.members) {
        final pct = double.tryParse(_percentCtrls[m.id]!.text.trim()) ?? 0;
        if (pct < 0) {
          setState(() => _error = 'Percentages cannot be negative.');
          return;
        }
        pctMap[m.id] = pct;
        pctSum += pct;
      }
      if ((pctSum - 100.0).abs() > 0.2) {
        setState(() => _error = 'Percentages must add up to 100% (currently ${pctSum.toStringAsFixed(1)}%).');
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
      await api.createExpense(
        groupId: widget.detail.group.id,
        description: description,
        amountCents: totalCents,
        paidBy: _paidBy,
        splitType: _splitType,
        category: _category,
        expenseDate: DateTime.now().toIso8601String().substring(0, 10),
        splits: shareMap.entries
            .map((e) => {'userId': e.key, 'shareCents': e.value})
            .toList(),
      );

      ref.invalidate(groupDetailProvider(widget.detail.group.id));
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
    final currency = widget.detail.group.currency;
    final symbol = currencySymbol(currency);
    final totalCents = _parseCents(_amountCtrl.text);

    return Scaffold(
      appBar: AppBar(title: const Text('Add Expense')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _descCtrl,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Description',
              hintText: 'e.g. Dinner, Uber, Groceries',
              prefixIcon: Icon(Icons.receipt_long_outlined),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _amountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Amount ($currency)',
              prefixText: symbol,
              prefixIcon: const Icon(Icons.payments_outlined),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _paidBy,
                  decoration: const InputDecoration(
                    labelText: 'Paid by',
                    border: OutlineInputBorder(),
                  ),
                  items: widget.detail.members
                      .map((m) => DropdownMenuItem(value: m.id, child: Text(m.name)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _paidBy = v);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _category,
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'general', child: Text('General')),
                    DropdownMenuItem(value: 'food', child: Text('Food & Dining')),
                    DropdownMenuItem(value: 'travel', child: Text('Travel')),
                    DropdownMenuItem(value: 'rent', child: Text('Rent & Stay')),
                    DropdownMenuItem(value: 'utilities', child: Text('Utilities')),
                    DropdownMenuItem(value: 'shopping', child: Text('Shopping')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _category = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Text('Split Method', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'equal', label: Text('Equal')),
              ButtonSegment(value: 'exact', label: Text('Exact')),
              ButtonSegment(value: 'percentage', label: Text('%')),
            ],
            selected: {_splitType},
            onSelectionChanged: (s) => setState(() {
              _splitType = s.first;
              _error = null;
            }),
          ),
          const SizedBox(height: 14),
          if (_splitType == 'equal') ...[
            ...widget.detail.members.map((m) {
              final checked = _includedUserIds.contains(m.id);
              final perHead = (_includedUserIds.isNotEmpty && checked && totalCents > 0)
                  ? calculateEqualSplits(totalCents, _includedUserIds.toList())[m.id] ?? 0
                  : 0;
              return CheckboxListTile(
                value: checked,
                title: Text(m.name),
                secondary: Text(
                  formatCents(perHead, currency: currency),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                onChanged: (val) {
                  setState(() {
                    if (val == true) {
                      _includedUserIds.add(m.id);
                    } else {
                      _includedUserIds.remove(m.id);
                    }
                  });
                },
              );
            }),
          ] else if (_splitType == 'exact') ...[
            ...widget.detail.members.map((m) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(child: Text(m.name, style: const TextStyle(fontSize: 15))),
                    SizedBox(
                      width: 130,
                      child: TextField(
                        controller: _exactCtrls[m.id],
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixText: symbol,
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ] else ...[
            ...widget.detail.members.map((m) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(child: Text(m.name, style: const TextStyle(fontSize: 15))),
                    SizedBox(
                      width: 120,
                      child: TextField(
                        controller: _percentCtrls[m.id],
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          suffixText: '%',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
              ),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _saving ? null : _submit,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.check),
            label: Text(_saving ? 'Saving...' : 'Save Expense'),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)),
          ),
        ],
      ),
    );
  }
}
