import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/models.dart';
import '../state/app_providers.dart';
import '../utils/csv_export.dart';
import '../utils/split_utils.dart';
import '../utils/ui_helpers.dart';
import 'add_expense_screen.dart';
import 'settle_up_modal.dart';

class GroupDetailScreen extends ConsumerStatefulWidget {
  final String groupId;

  const GroupDetailScreen({super.key, required this.groupId});

  @override
  ConsumerState<GroupDetailScreen> createState() => _GroupDetailScreenState();
}

class _GroupDetailScreenState extends ConsumerState<GroupDetailScreen> {
  int _subTab = 0; // 0 = Expenses, 1 = Balances, 2 = Members

  Future<void> _addMemberDialog(GroupDetail detail) async {
    final emailCtrl = TextEditingController();
    String? err;
    bool busy = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Member'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Share invite code ${detail.group.inviteCode} or add a registered user by email:',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Friend Email',
                  border: OutlineInputBorder(),
                ),
              ),
              if (err != null) ...[
                const SizedBox(height: 8),
                Text(err!, style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setDialogState(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        await ref.read(apiClientProvider).addMemberByEmail(
                              groupId: detail.group.id,
                              email: emailCtrl.text.trim(),
                            );
                        ref.invalidate(groupDetailProvider(widget.groupId));
                        ref.invalidate(groupsProvider);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setDialogState(() {
                          busy = false;
                          err = e.toString();
                        });
                      }
                    },
              child: Text(busy ? 'Adding...' : 'Add'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openSettleSheet(
    GroupDetail detail,
    String currentUserId, {
    String? targetUserId,
    String? fromUserId,
    String? toUserId,
    int? suggestedCents,
  }) async {
    final otherMembers = detail.members.where((m) => m.id != currentUserId).toList();
    if (otherMembers.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invite at least one friend to settle balances.')),
        );
      }
      return;
    }

    final targets = otherMembers.map((m) {
      final match = detail.simplifiedDebts.where(
        (d) =>
            (d.fromUserId == m.id && d.toUserId == currentUserId) ||
            (d.toUserId == m.id && d.fromUserId == currentUserId),
      );
      var net = 0;
      for (final d in match) {
        net += d.toUserId == currentUserId ? d.amountCents : -d.amountCents;
      }
      return SettleUpTarget(userId: m.id, name: m.name, netCents: net);
    }).toList();

    final settled = await showSettleUpSheet(
      context: context,
      currentUserId: currentUserId,
      groups: [detail.group],
      targets: targets,
      allMembers: detail.members,
      initialGroupId: detail.group.id,
      initialTargetUserId: targetUserId,
      initialFromUserId: fromUserId,
      initialToUserId: toUserId,
      suggestedCents: suggestedCents,
    );

    if (settled == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Settlement recorded!')),
      );
    }
  }

  Future<void> _deleteExpense(GroupDetail detail, ExpenseItem expense) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Expense?'),
        content: Text('Remove "${expense.description}"? Balances will recalculate automatically.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    await ref
        .read(apiClientProvider)
        .deleteExpense(groupId: detail.group.id, expenseId: expense.id);
    ref.invalidate(groupDetailProvider(widget.groupId));
    ref.invalidate(groupsProvider);
    ref.invalidate(summaryProvider);
  }

  Future<void> _exportGroupCsv(GroupDetail detail) async {
    final csv = buildGroupCsv(detail);
    final safeName = detail.group.name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    final fileName = '${safeName.isEmpty ? 'xpensesplit' : safeName}_export.csv';

    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsString(csv);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'text/csv')],
        subject: '${detail.group.name} — XpenseSplit CSV Export',
      );
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: csv));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('CSV copied to clipboard!')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(groupDetailProvider(widget.groupId));
    final currentUser = ref.watch(authProvider).user;

    return detailAsync.when(
      loading: () => const Scaffold(
        backgroundColor: AppPalette.slate50,
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => Scaffold(
        backgroundColor: AppPalette.slate50,
        appBar: AppBar(title: const Text('Group')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(err.toString(), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => ref.invalidate(groupDetailProvider(widget.groupId)),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
      data: (detail) {
        final currency = detail.group.currency;
        final gradient = groupGradientFor(detail.group.id);
        final emoji = groupEmojiFor(detail.group.name, detail.group.id);
        final myNet = detail.balances
            .firstWhere(
              (b) => b.userId == currentUser?.id,
              orElse: () => const MemberBalance(userId: '', name: '', email: '', netCents: 0),
            )
            .netCents;

        return Scaffold(
          backgroundColor: AppPalette.slate50,
          floatingActionButton: FloatingActionButton(
            onPressed: currentUser == null
                ? null
                : () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AddExpenseScreen(
                          groups: [detail.group],
                          initialGroupId: detail.group.id,
                          currentUserId: currentUser.id,
                          preloadedDetail: detail,
                        ),
                      ),
                    );
                  },
            backgroundColor: AppPalette.emerald600,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: const Icon(Icons.add_rounded, size: 28),
          ),
          body: RefreshIndicator(
            onRefresh: () async => ref.invalidate(groupDetailProvider(widget.groupId)),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 100),
              children: [
                // Colored Group Banner Header
                Container(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    MediaQuery.of(context).padding.top + 14,
                    20,
                    24,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: gradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(32)),
                    boxShadow: [
                      BoxShadow(
                        color: gradient.last.withOpacity(0.28),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          InkWell(
                            onTap: () => Navigator.of(context).pop(),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.16),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                            ),
                          ),
                          Row(
                            children: [
                              InkWell(
                                onTap: () async {
                                  await Clipboard.setData(
                                      ClipboardData(text: detail.group.inviteCode));
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                            'Invite code ${detail.group.inviteCode} copied!'),
                                      ),
                                    );
                                  }
                                },
                                borderRadius: BorderRadius.circular(20),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.16),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.vpn_key_rounded,
                                          size: 13, color: Colors.white),
                                      const SizedBox(width: 5),
                                      Text(
                                        detail.group.inviteCode,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.6,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                onTap: () => _exportGroupCsv(detail),
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.16),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(Icons.download_rounded,
                                      size: 18, color: Colors.white),
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                onTap: () => _addMemberDialog(detail),
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.16),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(Icons.person_add_alt_1_rounded,
                                      size: 18, color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            alignment: Alignment.center,
                            child: Text(emoji, style: const TextStyle(fontSize: 28)),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  detail.group.name,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    SizedBox(
                                      width: (detail.members.take(4).length * 16.0) + 10,
                                      height: 24,
                                      child: Stack(
                                        children: [
                                          for (var i = 0;
                                              i < detail.members.take(4).length;
                                              i++)
                                            Positioned(
                                              left: i * 16.0,
                                              child: Container(
                                                width: 24,
                                                height: 24,
                                                decoration: BoxDecoration(
                                                  color: AppPalette.slate900.withOpacity(0.85),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: Colors.white.withOpacity(0.45),
                                                    width: 1.5,
                                                  ),
                                                ),
                                                alignment: Alignment.center,
                                                child: Text(
                                                  initialsOf(detail.members[i].name),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '${detail.members.length} members',
                                      style: TextStyle(
                                        color: Colors.white.withOpacity(0.85),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      // Frosted Group Status Pill
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.16),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.white.withOpacity(0.18)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'YOUR GROUP STATUS',
                                    style: TextStyle(
                                      color: Colors.white.withOpacity(0.78),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.7,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    myNet == 0
                                        ? 'You are all settled up!'
                                        : (myNet > 0
                                            ? 'You are owed ${formatCents(myNet, currency: currency)}'
                                            : 'You owe ${formatCents(myNet, currency: currency)}'),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton(
                              onPressed: currentUser == null
                                  ? null
                                  : () => _openSettleSheet(
                                        detail,
                                        currentUser.id,
                                        suggestedCents: myNet.abs() > 0 ? myNet.abs() : null,
                                      ),
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: AppPalette.slate900,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                              child: const Text(
                                'Settle Up',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Sub-navigation Pills
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppPalette.slate200.withOpacity(0.75),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        _SubTabPill(
                          label: 'Expenses (${detail.expenses.length})',
                          active: _subTab == 0,
                          onTap: () => setState(() => _subTab = 0),
                        ),
                        _SubTabPill(
                          label: 'Balances',
                          active: _subTab == 1,
                          onTap: () => setState(() => _subTab = 1),
                        ),
                        _SubTabPill(
                          label: 'Members (${detail.members.length})',
                          active: _subTab == 2,
                          onTap: () => setState(() => _subTab = 2),
                        ),
                      ],
                    ),
                  ),
                ),

                // Tab Body
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: _subTab == 0
                      ? _buildExpensesTab(detail, currentUser?.id, currency)
                      : (_subTab == 1
                          ? _buildBalancesTab(detail, currentUser?.id, currency)
                          : _buildMembersTab(detail)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildExpensesTab(GroupDetail detail, String? currentUserId, String currency) {
    final totalSpendCents = detail.expenses.fold<int>(0, (acc, e) => acc + e.amountCents);
    final groupedByMonth = <String, List<ExpenseItem>>{};
    for (final exp in detail.expenses) {
      final month = formatMonthLabel(exp.expenseDate.isNotEmpty ? exp.expenseDate : exp.createdAt);
      groupedByMonth.putIfAbsent(month, () => []).add(exp);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppPalette.slate200),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Total group spending',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppPalette.slate500,
                ),
              ),
              Text(
                formatCents(totalSpendCents, currency: currency),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppPalette.slate900,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (detail.expenses.isEmpty && detail.settlements.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppPalette.slate200),
            ),
            child: Column(
              children: [
                const Icon(Icons.receipt_long_rounded, size: 42, color: AppPalette.slate400),
                const SizedBox(height: 10),
                const Text(
                  'No expenses yet',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Tap the + button below to add the first bill.',
                  style: TextStyle(fontSize: 12, color: AppPalette.slate400),
                ),
              ],
            ),
          ),
        for (final entry in groupedByMonth.entries) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              entry.key.toUpperCase(),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: AppPalette.slate400,
              ),
            ),
          ),
          Container(
            margin: const EdgeInsets.only(bottom: 18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppPalette.slate200),
            ),
            child: Column(
              children: [
                for (var i = 0; i < entry.value.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: AppPalette.slate100),
                  _buildExpenseRow(detail, entry.value[i], currentUserId, currency),
                ],
              ],
            ),
          ),
        ],
        if (detail.settlements.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'SETTLEMENT HISTORY',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: AppPalette.slate400,
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppPalette.slate200),
            ),
            child: Column(
              children: [
                for (var i = 0; i < detail.settlements.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: AppPalette.slate100),
                  _buildSettlementRow(detail.settlements[i], currency),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _splitSummaryText(GroupDetail detail, ExpenseItem exp) {
    final totalMembers = detail.members.length;
    if (totalMembers == 0) return '';
    final includedIds = exp.splits.where((s) => s.shareCents > 0).map((s) => s.userId).toSet();
    final excluded = detail.members.where((m) => !includedIds.contains(m.id)).toList();
    final methodLabel = exp.splitType == 'exact'
        ? 'Exact'
        : (exp.splitType == 'percentage' ? 'Percentage' : 'Equally');
    if (excluded.isEmpty) {
      return 'Split $methodLabel (${includedIds.length}/$totalMembers)';
    }
    final exclNames = excluded.length <= 2
        ? excluded.map((m) => m.shortName).join(', ')
        : '${excluded.first.shortName} +${excluded.length - 1}';
    return 'Split among ${includedIds.length}/$totalMembers • Excl. $exclNames';
  }

  Future<void> _openExpenseDetailSheet(
    GroupDetail detail,
    ExpenseItem exp,
    String? currentUserId,
    String currency,
  ) async {
    final cat = categoryVisualFor(exp.category);
    final splitMap = {for (final s in exp.splits) s.userId: s.shareCents};
    final includedCount = splitMap.values.where((c) => c > 0).length;
    final splitTypeLabel = exp.splitType == 'exact'
        ? 'Exact Amounts'
        : (exp.splitType == 'percentage' ? 'Percentages' : 'Equal Split');

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.85,
        ),
        padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.of(ctx).padding.bottom + 20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: cat.bg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: cat.border),
                    ),
                    child: Icon(cat.icon, size: 22, color: cat.fg),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          exp.description,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppPalette.slate900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${cat.label} • ${exp.expenseDate.isNotEmpty ? exp.expenseDate : formatRelativeDate(exp.createdAt)}',
                          style: const TextStyle(fontSize: 12, color: AppPalette.slate500),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppPalette.slate50,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppPalette.slate200),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PAID BY ${exp.paidByName.toUpperCase()}',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: AppPalette.slate400,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          formatCents(exp.amountCents, currency: currency),
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: AppPalette.slate900,
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppPalette.emerald50,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppPalette.emerald200),
                      ),
                      child: Text(
                        '$splitTypeLabel ($includedCount/${detail.members.length})',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppPalette.emerald700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'SPLIT BREAKDOWN',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: AppPalette.slate400,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppPalette.slate200),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < detail.members.length; i++) ...[
                      if (i > 0) const Divider(height: 1, color: AppPalette.slate100),
                      Builder(
                        builder: (_) {
                          final member = detail.members[i];
                          final share = splitMap[member.id] ?? 0;
                          final isExcluded = share <= 0;
                          final isPayer = member.id == exp.paidBy;
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            child: Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: isExcluded
                                        ? AppPalette.slate200
                                        : avatarColorFor(member.id),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    initialsOf(member.name),
                                    style: TextStyle(
                                      color: isExcluded ? AppPalette.slate500 : Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          member.id == currentUserId ? '${member.name} (You)' : member.name,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: isExcluded
                                                ? AppPalette.slate400
                                                : AppPalette.slate800,
                                          ),
                                        ),
                                      ),
                                      if (isPayer) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppPalette.emerald50,
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: const Text(
                                            'Payer',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              color: AppPalette.emerald700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                if (isExcluded)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppPalette.slate100,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Text(
                                      'Excluded',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: AppPalette.slate500,
                                      ),
                                    ),
                                  )
                                else
                                  Text(
                                    formatCents(share, currency: currency),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppPalette.slate900,
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _deleteExpense(detail, exp);
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Delete'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFE11D48),
                        side: const BorderSide(color: Color(0xFFFECDD3)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        final updated = await Navigator.of(context).push<bool>(
                          MaterialPageRoute(
                            builder: (_) => AddExpenseScreen(
                              groups: [detail.group],
                              initialGroupId: detail.group.id,
                              currentUserId: currentUserId ?? detail.members.first.id,
                              preloadedDetail: detail,
                              existingExpense: exp,
                            ),
                          ),
                        );
                        if (updated == true && mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Expense updated!')),
                          );
                        }
                      },
                      icon: const Icon(Icons.edit_rounded, size: 18),
                      label: const Text('Edit Expense'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppPalette.emerald600,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExpenseRow(
    GroupDetail detail,
    ExpenseItem exp,
    String? currentUserId,
    String currency,
  ) {
    final cat = categoryVisualFor(exp.category);
    final myShare = exp.splits
        .where((s) => s.userId == currentUserId)
        .fold<int>(0, (a, b) => a + b.shareCents);
    final iPaid = exp.paidBy == currentUserId;
    final netForExpense = (iPaid ? exp.amountCents : 0) - myShare;
    final splitSummary = _splitSummaryText(detail, exp);

    return InkWell(
      onTap: () => _openExpenseDetailSheet(detail, exp, currentUserId, currency),
      onLongPress: () => _deleteExpense(detail, exp),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: cat.bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: cat.border),
              ),
              child: Icon(cat.icon, size: 20, color: cat.fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    exp.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.slate900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${exp.paidByName} paid ${formatCents(exp.amountCents, currency: currency)} • ${formatRelativeDate(exp.expenseDate)}',
                    style: const TextStyle(fontSize: 12, color: AppPalette.slate500),
                  ),
                  if (splitSummary.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      splitSummary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: splitSummary.contains('Excl.')
                            ? AppPalette.amber700
                            : AppPalette.slate400,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  netForExpense == 0
                      ? 'settled'
                      : (netForExpense > 0 ? 'you lent' : 'you borrowed'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: netForExpense > 0
                        ? AppPalette.emerald600
                        : (netForExpense < 0 ? AppPalette.amber600 : AppPalette.slate400),
                  ),
                ),
                if (netForExpense != 0)
                  Text(
                    formatCents(netForExpense.abs(), currency: currency),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: netForExpense > 0 ? AppPalette.emerald600 : AppPalette.amber600,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettlementRow(SettlementItem s, String currency) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppPalette.emerald50,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppPalette.emerald200),
            ),
            child: const Icon(Icons.credit_card_rounded, size: 20, color: AppPalette.emerald600),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${s.fromUserName} paid ${s.toUserName}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppPalette.slate900,
                  ),
                ),
                Text(
                  s.note.isNotEmpty ? s.note : formatRelativeDate(s.createdAt),
                  style: const TextStyle(fontSize: 12, color: AppPalette.slate500),
                ),
              ],
            ),
          ),
          Text(
            formatCents(s.amountCents, currency: currency),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppPalette.emerald600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBalancesTab(GroupDetail detail, String? currentUserId, String currency) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'Suggested settlements (simplified)',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppPalette.slate500),
          ),
        ),
        if (detail.simplifiedDebts.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppPalette.slate200),
            ),
            child: const Row(
              children: [
                Icon(Icons.check_circle_rounded, color: AppPalette.emerald600),
                SizedBox(width: 10),
                Text(
                  'Everyone in this group is all settled up!',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ],
            ),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppPalette.slate200),
            ),
            child: Column(
              children: [
                for (var i = 0; i < detail.simplifiedDebts.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: AppPalette.slate100),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: avatarColorFor(detail.simplifiedDebts[i].fromUserId),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initialsOf(detail.simplifiedDebts[i].fromUserName),
                            style: const TextStyle(
                                color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${detail.simplifiedDebts[i].fromUserName} owes ${detail.simplifiedDebts[i].toUserName}',
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w700),
                              ),
                              Text(
                                formatCents(detail.simplifiedDebts[i].amountCents,
                                    currency: currency),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppPalette.amber600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (currentUserId != null)
                          TextButton(
                            onPressed: () {
                              final d = detail.simplifiedDebts[i];
                              final involvesMe =
                                  d.fromUserId == currentUserId || d.toUserId == currentUserId;
                              final targetId =
                                  d.fromUserId == currentUserId ? d.toUserId : d.fromUserId;
                              _openSettleSheet(
                                detail,
                                currentUserId,
                                targetUserId: involvesMe ? targetId : null,
                                fromUserId: involvesMe ? null : d.fromUserId,
                                toUserId: involvesMe ? null : d.toUserId,
                                suggestedCents: d.amountCents,
                              );
                            },
                            style: TextButton.styleFrom(
                              backgroundColor: AppPalette.emerald50,
                              foregroundColor: AppPalette.emerald700,
                              shape:
                                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: const Text(
                              'Settle',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 18),
        const Padding(
          padding: EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'Member net balances',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppPalette.slate500),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppPalette.slate200),
          ),
          child: Column(
            children: [
              for (var i = 0; i < detail.balances.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: AppPalette.slate100),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: avatarColorFor(detail.balances[i].userId),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              initialsOf(detail.balances[i].name),
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            detail.balances[i].name,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      Text(
                        detail.balances[i].netCents == 0
                            ? 'Settled'
                            : formatCents(detail.balances[i].netCents,
                                currency: currency, signed: true),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: detail.balances[i].netCents > 0
                              ? AppPalette.emerald600
                              : (detail.balances[i].netCents < 0
                                  ? AppPalette.amber600
                                  : AppPalette.slate400),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (detail.expenses.isNotEmpty) ...[
          const SizedBox(height: 18),
          _buildCategoryBreakdownCard(detail, currency),
        ],
      ],
    );
  }

  Widget _buildCategoryBreakdownCard(GroupDetail detail, String currency) {
    final totalsByCat = <String, int>{};
    var totalSpend = 0;
    for (final e in detail.expenses) {
      final vis = categoryVisualFor(e.category);
      totalsByCat[vis.id] = (totalsByCat[vis.id] ?? 0) + e.amountCents;
      totalSpend += e.amountCents;
    }
    final sorted = totalsByCat.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Spending by category',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppPalette.slate500),
              ),
              Text(
                formatCents(totalSpend, currency: currency),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppPalette.slate800),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppPalette.slate200),
          ),
          child: Column(
            children: [
              for (var i = 0; i < sorted.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                Builder(
                  builder: (_) {
                    final entry = sorted[i];
                    final vis = categoryVisualFor(entry.key);
                    final ratio = totalSpend > 0 ? (entry.value / totalSpend).clamp(0.0, 1.0) : 0.0;
                    final pct = (ratio * 100).round();
                    return Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: vis.bg,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: vis.border),
                              ),
                              child: Icon(vis.icon, size: 15, color: vis.fg),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                vis.label,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppPalette.slate800,
                                ),
                              ),
                            ),
                            Text(
                              '$pct%',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppPalette.slate400,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              formatCents(entry.value, currency: currency),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.slate900,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 6,
                            backgroundColor: AppPalette.slate100,
                            valueColor: AlwaysStoppedAnimation<Color>(vis.fg),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMembersTab(GroupDetail detail) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppPalette.emerald50,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppPalette.emerald200),
          ),
          child: Row(
            children: [
              const Icon(Icons.vpn_key_rounded, color: AppPalette.emerald700),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Invite Code: ${detail.group.inviteCode}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppPalette.slate900,
                      ),
                    ),
                    const Text(
                      'Friends can join this group using this code.',
                      style: TextStyle(fontSize: 12, color: AppPalette.slate600),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.copy_rounded, color: AppPalette.emerald700),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: detail.group.inviteCode));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Invite code copied!')),
                    );
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppPalette.slate200),
          ),
          child: Column(
            children: [
              for (var i = 0; i < detail.members.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: AppPalette.slate100),
                ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: avatarColorFor(detail.members[i].id),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initialsOf(detail.members[i].name),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  title: Text(
                    detail.members[i].name,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  subtitle: Text(
                    detail.members[i].email,
                    style: const TextStyle(fontSize: 12, color: AppPalette.slate500),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SubTabPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _SubTabPill({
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
              color: active ? AppPalette.slate900 : AppPalette.slate600,
            ),
          ),
        ),
      ),
    );
  }
}
