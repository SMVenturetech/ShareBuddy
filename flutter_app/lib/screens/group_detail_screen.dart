import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/models.dart';
import '../state/app_providers.dart';
import '../utils/split_utils.dart';
import 'add_expense_screen.dart';

class GroupDetailScreen extends ConsumerStatefulWidget {
  final String groupId;

  const GroupDetailScreen({super.key, required this.groupId});

  @override
  ConsumerState<GroupDetailScreen> createState() => _GroupDetailScreenState();
}

class _GroupDetailScreenState extends ConsumerState<GroupDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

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

  Future<void> _settleDebtDialog(GroupDetail detail, SimplifiedDebt debt) async {
    final amountCtrl = TextEditingController(
      text: (debt.amountCents / 100.0).toStringAsFixed(2),
    );
    final noteCtrl = TextEditingController();
    bool busy = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Record Settlement'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${debt.fromUserName} pays ${debt.toUserName}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Amount (${detail.group.currency})',
                  prefixText: currencySymbol(detail.group.currency),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Note (optional, e.g. UPI / Cash)',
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
                      final val = double.tryParse(amountCtrl.text.trim()) ?? 0;
                      final cents = (val * 100).round();
                      if (cents <= 0) {
                        setDialogState(() => err = 'Enter a valid amount');
                        return;
                      }
                      setDialogState(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        await ref.read(apiClientProvider).createSettlement(
                              groupId: detail.group.id,
                              fromUserId: debt.fromUserId,
                              toUserId: debt.toUserId,
                              amountCents: cents,
                              note: noteCtrl.text.trim(),
                            );
                        ref.invalidate(groupDetailProvider(widget.groupId));
                        ref.invalidate(groupsProvider);
                        ref.invalidate(summaryProvider);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setDialogState(() {
                          busy = false;
                          err = e.toString();
                        });
                      }
                    },
              child: Text(busy ? 'Saving...' : 'Confirm'),
            ),
          ],
        ),
      ),
    );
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

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(groupDetailProvider(widget.groupId));
    final currentUser = ref.watch(authProvider).user;

    return detailAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('Group')),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => Scaffold(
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
        return Scaffold(
          appBar: AppBar(
            title: Text(detail.group.name),
            actions: [
              IconButton(
                tooltip: 'Copy Invite Code',
                icon: const Icon(Icons.share_outlined),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: detail.group.inviteCode));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Invite code ${detail.group.inviteCode} copied!'),
                      ),
                    );
                  }
                },
              ),
              IconButton(
                tooltip: 'Add Member',
                icon: const Icon(Icons.person_add_outlined),
                onPressed: () => _addMemberDialog(detail),
              ),
            ],
            bottom: TabBar(
              controller: _tabController,
              tabs: const [
                Tab(text: 'Expenses'),
                Tab(text: 'Balances'),
                Tab(text: 'Members'),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: currentUser == null
                ? null
                : () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AddExpenseScreen(
                          detail: detail,
                          currentUserId: currentUser.id,
                        ),
                      ),
                    );
                  },
            icon: const Icon(Icons.add),
            label: const Text('Add Expense'),
          ),
          body: TabBarView(
            controller: _tabController,
            children: [
              // TAB 1: EXPENSES & SETTLEMENTS
              RefreshIndicator(
                onRefresh: () async => ref.invalidate(groupDetailProvider(widget.groupId)),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                  children: [
                    if (detail.expenses.isEmpty && detail.settlements.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Column(
                            children: [
                              Icon(Icons.receipt_long_outlined, size: 42, color: Colors.grey),
                              SizedBox(height: 8),
                              Text('No expenses yet', style: TextStyle(fontWeight: FontWeight.w600)),
                              SizedBox(height: 4),
                              Text('Tap "Add Expense" below to split a bill.'),
                            ],
                          ),
                        ),
                      ),
                    ...detail.expenses.map((exp) {
                      final myShare = exp.splits
                          .where((s) => s.userId == currentUser?.id)
                          .fold<int>(0, (a, b) => a + b.shareCents);
                      final iPaid = exp.paidBy == currentUser?.id;
                      final netForExpense = (iPaid ? exp.amountCents : 0) - myShare;

                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: const Color(0xFF1CC29F).withOpacity(0.15),
                            child: const Icon(Icons.receipt_outlined, color: Color(0xFF0E8F74)),
                          ),
                          title: Text(exp.description, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            '${exp.paidByName} paid ${formatCents(exp.amountCents, currency: currency)} • ${exp.expenseDate}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    netForExpense == 0
                                        ? 'settled'
                                        : (netForExpense > 0 ? 'you lent' : 'you owe'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: netForExpense > 0
                                          ? Colors.green.shade700
                                          : (netForExpense < 0 ? Colors.orange.shade800 : Colors.grey),
                                    ),
                                  ),
                                  if (netForExpense != 0)
                                    Text(
                                      formatCents(netForExpense.abs(), currency: currency),
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: netForExpense > 0
                                            ? Colors.green.shade700
                                            : Colors.orange.shade800,
                                      ),
                                    ),
                                ],
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 20),
                                onPressed: () => _deleteExpense(detail, exp),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    if (detail.settlements.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Settlement History',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      const SizedBox(height: 8),
                      ...detail.settlements.map((s) => Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: const CircleAvatar(
                                backgroundColor: Color(0xFFE8F5E9),
                                child: Icon(Icons.handshake_outlined, color: Colors.green),
                              ),
                              title: Text('${s.fromUserName} paid ${s.toUserName}'),
                              subtitle: s.note.isNotEmpty ? Text(s.note) : null,
                              trailing: Text(
                                formatCents(s.amountCents, currency: currency),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.green,
                                ),
                              ),
                            ),
                          )),
                    ],
                  ],
                ),
              ),

              // TAB 2: SIMPLIFIED DEBTS & MEMBER BALANCES
              RefreshIndicator(
                onRefresh: () async => ref.invalidate(groupDetailProvider(widget.groupId)),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                  children: [
                    const Text(
                      'Suggested Settlements (Simplified)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const SizedBox(height: 8),
                    if (detail.simplifiedDebts.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: Row(
                            children: [
                              Icon(Icons.check_circle, color: Colors.green),
                              SizedBox(width: 12),
                              Text('Everyone in this group is all settled up!'),
                            ],
                          ),
                        ),
                      )
                    else
                      ...detail.simplifiedDebts.map(
                        (debt) => Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            leading: const CircleAvatar(child: Icon(Icons.swap_horiz)),
                            title: Text('${debt.fromUserName} owes ${debt.toUserName}'),
                            subtitle: Text(
                              formatCents(debt.amountCents, currency: currency),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: Colors.deepOrange,
                              ),
                            ),
                            trailing: FilledButton.tonal(
                              onPressed: () => _settleDebtDialog(detail, debt),
                              child: const Text('Settle Up'),
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 18),
                    const Text(
                      'Member Net Balances',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const SizedBox(height: 8),
                    ...detail.balances.map((b) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Text(b.name),
                            trailing: Text(
                              b.netCents == 0
                                  ? 'Settled'
                                  : formatCents(b.netCents, currency: currency, signed: true),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: b.netCents > 0
                                    ? Colors.green.shade700
                                    : (b.netCents < 0 ? Colors.orange.shade800 : Colors.grey),
                              ),
                            ),
                          ),
                        )),
                  ],
                ),
              ),

              // TAB 3: MEMBERS & INVITE CODE
              ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                children: [
                  Card(
                    color: const Color(0xFF1CC29F).withOpacity(0.1),
                    child: ListTile(
                      leading: const Icon(Icons.vpn_key_outlined, color: Color(0xFF0E8F74)),
                      title: Text('Invite Code: ${detail.group.inviteCode}',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: const Text('Friends can join this group using this code.'),
                      trailing: IconButton(
                        icon: const Icon(Icons.copy),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: detail.group.inviteCode));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Invite code copied!')),
                            );
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...detail.members.map(
                    (m) => ListTile(
                      leading: CircleAvatar(
                        child: Text(m.name.isNotEmpty ? m.name[0].toUpperCase() : '?'),
                      ),
                      title: Text(m.name),
                      subtitle: Text(m.email),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
