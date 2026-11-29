import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/models.dart';
import '../state/app_providers.dart';
import '../utils/split_utils.dart';
import '../utils/ui_helpers.dart';
import 'add_expense_screen.dart';
import 'group_detail_screen.dart';
import 'settle_up_modal.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tabIndex = 0; // 0: Home, 1: Friends, 2: Activity, 3: Account
  String _searchQuery = '';
  String _activityFilter = 'all'; // 'all' | 'lent' | 'borrowed'

  Future<void> _refreshAll() async {
    ref.invalidate(groupsProvider);
    ref.invalidate(summaryProvider);
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        backgroundColor: AppPalette.slate900,
      ),
    );
  }

  Future<void> _showCreateGroupDialog() async {
    final nameCtrl = TextEditingController();
    String currency = 'INR';
    bool busy = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Create Group'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Group Name',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: currency,
                decoration: const InputDecoration(
                  labelText: 'Currency',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'INR', child: Text('INR (₹)')),
                  DropdownMenuItem(value: 'USD', child: Text('USD (\$)')),
                  DropdownMenuItem(value: 'EUR', child: Text('EUR (€)')),
                  DropdownMenuItem(value: 'GBP', child: Text('GBP (£)')),
                  DropdownMenuItem(value: 'AED', child: Text('AED')),
                ],
                onChanged: (v) {
                  if (v != null) currency = v;
                },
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
                        await ref.read(apiClientProvider).createGroup(
                              name: nameCtrl.text.trim(),
                              currency: currency,
                            );
                        await _refreshAll();
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setDialogState(() {
                          busy = false;
                          err = e.toString();
                        });
                      }
                    },
              child: Text(busy ? 'Creating...' : 'Create'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showJoinGroupDialog() async {
    final codeCtrl = TextEditingController();
    bool busy = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Join Group'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Enter the 6-character invite code shared by a group member:'),
              const SizedBox(height: 12),
              TextField(
                controller: codeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Invite Code',
                  hintText: 'Enter 6-character code',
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
                        await ref.read(apiClientProvider).joinGroupByCode(codeCtrl.text.trim());
                        await _refreshAll();
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setDialogState(() {
                          busy = false;
                          err = e.toString();
                        });
                      }
                    },
              child: Text(busy ? 'Joining...' : 'Join'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteAccount() async {
    final confirmCtrl = TextEditingController();
    bool busy = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Delete Account?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your login access and personal profile details will be permanently removed. Shared group expenses stay anonymized so friends’ balances remain accurate.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: confirmCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Type DELETE to confirm',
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
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (confirmCtrl.text.trim().toUpperCase() != 'DELETE') {
                        setDialogState(() => err = 'Please type DELETE to confirm.');
                        return;
                      }
                      setDialogState(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        await ref.read(authProvider.notifier).deleteAccount();
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setDialogState(() {
                          busy = false;
                          err = e.toString();
                        });
                      }
                    },
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
              child: Text(busy ? 'Deleting...' : 'Delete Permanently'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openGlobalAddExpense(List<GroupSummary> groups, AppUser? user) async {
    if (user == null) return;
    if (groups.isEmpty) {
      _showToast('Create or join a group first to add an expense.');
      _showCreateGroupDialog();
      return;
    }
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddExpenseScreen(
          groups: groups,
          initialGroupId: groups.first.id,
          currentUserId: user.id,
        ),
      ),
    );
    if (added == true) {
      _showToast('Expense added!');
    }
  }

  Future<void> _openGlobalSettleUp(
    List<GroupSummary> groups,
    OverallSummary? summary,
    AppUser? user, {
    String? targetUserId,
    String? groupId,
    int? suggestedCents,
  }) async {
    if (user == null) return;
    final friends = summary?.friendBalances ?? [];
    if (groups.isEmpty || friends.isEmpty) {
      _showToast('Add a friend to a group first before recording a settlement.');
      return;
    }

    final targets = friends
        .map((f) => SettleUpTarget(userId: f.userId, name: f.name, netCents: f.netCents))
        .toList();

    final settled = await showSettleUpSheet(
      context: context,
      currentUserId: user.id,
      groups: groups,
      targets: targets,
      initialGroupId: groupId ?? groups.first.id,
      initialTargetUserId: targetUserId,
      suggestedCents: suggestedCents,
    );
    if (settled == true) {
      _showToast('Settlement recorded!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final groupsAsync = ref.watch(groupsProvider);
    final summaryAsync = ref.watch(summaryProvider);

    final groups = groupsAsync.valueOrNull ?? const <GroupSummary>[];
    final summary = summaryAsync.valueOrNull;

    return Scaffold(
      backgroundColor: AppPalette.slate50,
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _buildDashboardTab(user, groupsAsync, summaryAsync),
          _buildFriendsTab(groups, summary, user),
          _buildActivityTab(summaryAsync),
          _buildAccountTab(user, summary),
        ],
      ),
      bottomNavigationBar: _BottomNavBar(
        activeIndex: _tabIndex,
        onSelect: (idx) => setState(() => _tabIndex = idx),
        onAddTap: () => _openGlobalAddExpense(groups, user),
      ),
    );
  }

  // ---- TAB 0: DASHBOARD / HOME ----
  Widget _buildDashboardTab(
    AppUser? user,
    AsyncValue<List<GroupSummary>> groupsAsync,
    AsyncValue<OverallSummary?> summaryAsync,
  ) {
    final groups = groupsAsync.valueOrNull ?? const <GroupSummary>[];
    final summary = summaryAsync.valueOrNull;
    final netCents = summary?.netCents ?? 0;
    final owedToYou = summary?.totalOwedToYouCents ?? 0;
    final youOwe = summary?.totalYouOweCents ?? 0;
    final isPositive = netCents >= 0;
    final primaryCurrency = groups.isNotEmpty ? groups.first.currency : 'INR';

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppPalette.slate900,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        initialsOf(user?.name ?? 'SB'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Welcome back,',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppPalette.slate500,
                          ),
                        ),
                        Text(
                          user?.name ?? 'XpenseSplit',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppPalette.slate900,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                InkWell(
                  onTap: () => _showToast('All balances are synced with Cloudflare D1!'),
                  borderRadius: BorderRadius.circular(14),
                  child: Stack(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppPalette.slate200),
                        ),
                        child: const Icon(Icons.notifications_none_rounded,
                            color: AppPalette.slate600),
                      ),
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: AppPalette.emerald600,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Overall Net Balance Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppPalette.slate200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'TOTAL NET BALANCE',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: AppPalette.slate400,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              netCents == 0
                                  ? formatCents(0, currency: primaryCurrency)
                                  : formatCents(netCents, currency: primaryCurrency, signed: true),
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                                color: netCents == 0
                                    ? AppPalette.slate800
                                    : (isPositive ? AppPalette.emerald600 : AppPalette.amber600),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              netCents == 0
                                  ? 'You are completely settled up!'
                                  : (isPositive
                                      ? 'Overall, you are owed ${formatCents(netCents, currency: primaryCurrency)}'
                                      : 'Overall, you owe ${formatCents(netCents, currency: primaryCurrency)}'),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: AppPalette.slate500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton(
                        onPressed: () => _openGlobalSettleUp(groups, summary, user),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppPalette.slate900,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text(
                          'Settle Up',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppPalette.amber50,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppPalette.amber200),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: AppPalette.amber100,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(Icons.north_east_rounded,
                                    size: 18, color: AppPalette.amber700),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'YOU OWE',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: AppPalette.amber700,
                                      ),
                                    ),
                                    Text(
                                      formatCents(youOwe, currency: primaryCurrency),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: AppPalette.amber700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppPalette.emerald50,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppPalette.emerald200),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: AppPalette.emerald100,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(Icons.south_west_rounded,
                                    size: 18, color: AppPalette.emerald700),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'YOU ARE OWED',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: AppPalette.emerald700,
                                      ),
                                    ),
                                    Text(
                                      formatCents(owedToYou, currency: primaryCurrency),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: AppPalette.emerald700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),

            // Active Groups Header + Create/Join Pills
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Your Groups (${groups.length})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.slate900,
                  ),
                ),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: _showJoinGroupDialog,
                      icon: const Icon(Icons.vpn_key_rounded, size: 15),
                      label: const Text('Join', style: TextStyle(fontSize: 12)),
                      style: TextButton.styleFrom(
                        foregroundColor: AppPalette.slate600,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _showCreateGroupDialog,
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('New', style: TextStyle(fontSize: 12)),
                      style: TextButton.styleFrom(
                        foregroundColor: AppPalette.emerald600,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),

            groupsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (err, _) => Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppPalette.slate200),
                ),
                child: Column(
                  children: [
                    Text(err.toString(), textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    FilledButton(onPressed: _refreshAll, child: const Text('Retry')),
                  ],
                ),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: AppPalette.slate200),
                    ),
                    child: Column(
                      children: [
                        const Text('🌴', style: TextStyle(fontSize: 34)),
                        const SizedBox(height: 8),
                        const Text(
                          'No groups yet',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Create a group or join one with a 6-character invite code.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: AppPalette.slate500),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FilledButton(
                              onPressed: _showCreateGroupDialog,
                              style: FilledButton.styleFrom(
                                  backgroundColor: AppPalette.emerald600),
                              child: const Text('Create Group'),
                            ),
                            const SizedBox(width: 10),
                            OutlinedButton(
                              onPressed: _showJoinGroupDialog,
                              child: const Text('Join Code'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }

                return SizedBox(
                  height: 184,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (_, idx) {
                      final g = items[idx];
                      final grad = groupGradientFor(g.id);
                      final emoji = groupEmojiFor(g.name, g.id);
                      final bal = g.myNetCents;

                      return InkWell(
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => GroupDetailScreen(groupId: g.id)),
                          );
                        },
                        borderRadius: BorderRadius.circular(24),
                        child: Container(
                          width: 188,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: AppPalette.slate200),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: grad,
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      ),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(emoji, style: const TextStyle(fontSize: 20)),
                                  ),
                                  SizedBox(
                                    width: 68,
                                    height: 24,
                                    child: Stack(
                                      alignment: Alignment.centerRight,
                                      children: [
                                        for (var i = 0; i < g.members.take(3).length; i++)
                                          Positioned(
                                            right: i * 16.0,
                                            child: Container(
                                              width: 24,
                                              height: 24,
                                              decoration: BoxDecoration(
                                                color: avatarColorFor(g.members[i].id),
                                                shape: BoxShape.circle,
                                                border: Border.all(color: Colors.white, width: 1.5),
                                              ),
                                              alignment: Alignment.center,
                                              child: Text(
                                                initialsOf(g.members[i].name),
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
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    g.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppPalette.slate900,
                                    ),
                                  ),
                                  Text(
                                    '${g.memberCount} members • ${g.inviteCode}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppPalette.slate400,
                                    ),
                                  ),
                                ],
                              ),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.only(top: 8),
                                decoration: const BoxDecoration(
                                  border: Border(top: BorderSide(color: AppPalette.slate100)),
                                ),
                                child: bal == 0
                                    ? const Row(
                                        children: [
                                          Icon(Icons.check_circle_outline_rounded,
                                              size: 14, color: AppPalette.slate400),
                                          SizedBox(width: 4),
                                          Text(
                                            'Settled up',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: AppPalette.slate400,
                                            ),
                                          ),
                                        ],
                                      )
                                    : Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            bal > 0 ? 'YOU ARE OWED' : 'YOU OWE',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              color: bal > 0
                                                  ? AppPalette.emerald600
                                                  : AppPalette.amber600,
                                            ),
                                          ),
                                          Text(
                                            formatCents(bal.abs(), currency: g.currency),
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: bal > 0
                                                  ? AppPalette.emerald600
                                                  : AppPalette.amber600,
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
            const SizedBox(height: 22),

            // Recent Activity Feed
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Recent Activity',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.slate900,
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _tabIndex = 2),
                  child: const Text(
                    'See all',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.emerald600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _buildActivityListCard((summary?.recentActivity ?? []).take(5).toList()),
          ],
        ),
      ),
    );
  }

  // ---- TAB 1: FRIENDS & BALANCES ----
  Widget _buildFriendsTab(
    List<GroupSummary> groups,
    OverallSummary? summary,
    AppUser? user,
  ) {
    final friends = (summary?.friendBalances ?? [])
        .where((f) => f.name.toLowerCase().contains(_searchQuery.toLowerCase()))
        .toList();

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
          children: [
            const Text(
              'Friends & Balances',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppPalette.slate900,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              'Track individual balances and settle up in one tap',
              style: TextStyle(fontSize: 12, color: AppPalette.slate500),
            ),
            const SizedBox(height: 16),
            TextField(
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: InputDecoration(
                hintText: 'Search friends by name...',
                hintStyle: const TextStyle(color: AppPalette.slate400, fontSize: 14),
                prefixIcon: const Icon(Icons.search_rounded, color: AppPalette.slate400),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: const BorderSide(color: AppPalette.slate200),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: const BorderSide(color: AppPalette.slate200),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppPalette.slate200),
              ),
              child: friends.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        _searchQuery.isNotEmpty
                            ? 'No friends matching "$_searchQuery"'
                            : 'Invite friends to a group to track balances together.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12, color: AppPalette.slate400),
                      ),
                    )
                  : Column(
                      children: [
                        for (var i = 0; i < friends.length; i++) ...[
                          if (i > 0) const Divider(height: 1, color: AppPalette.slate100),
                          _buildFriendRow(friends[i], groups, summary, user),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFriendRow(
    FriendBalance friend,
    List<GroupSummary> groups,
    OverallSummary? summary,
    AppUser? user,
  ) {
    final bal = friend.netCents;
    final isSettled = bal == 0;
    final owesYou = bal > 0;

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: avatarColorFor(friend.userId),
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: Text(
              initialsOf(friend.name),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  friend.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.slate900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isSettled
                      ? 'Settled up'
                      : (owesYou
                          ? 'owes you ${formatCents(bal, currency: friend.currency)}'
                          : 'you owe ${formatCents(bal.abs(), currency: friend.currency)}'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isSettled
                        ? AppPalette.slate400
                        : (owesYou ? AppPalette.emerald600 : AppPalette.amber600),
                  ),
                ),
              ],
            ),
          ),
          if (isSettled)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppPalette.slate100,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Even',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppPalette.slate500,
                ),
              ),
            )
          else if (owesYou)
            Row(
              children: [
                TextButton(
                  onPressed: () => _showToast('Reminder noted for ${friend.name}'),
                  style: TextButton.styleFrom(
                    backgroundColor: AppPalette.slate100,
                    foregroundColor: AppPalette.slate600,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Remind', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: () => _openGlobalSettleUp(
                    groups,
                    summary,
                    user,
                    targetUserId: friend.userId,
                    groupId: friend.defaultGroupId,
                    suggestedCents: bal.abs(),
                  ),
                  style: TextButton.styleFrom(
                    backgroundColor: AppPalette.emerald50,
                    foregroundColor: AppPalette.emerald700,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Settle', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                ),
              ],
            )
          else
            FilledButton(
              onPressed: () => _openGlobalSettleUp(
                groups,
                summary,
                user,
                targetUserId: friend.userId,
                groupId: friend.defaultGroupId,
                suggestedCents: bal.abs(),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: AppPalette.amber600,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: Size.zero,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Settle Up', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }

  // ---- TAB 2: ACTIVITY ----
  Widget _buildActivityTab(AsyncValue<OverallSummary?> summaryAsync) {
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
          children: [
            const Text(
              'Activity Feed',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppPalette.slate900,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              'Complete history of shared bills & settlements',
              style: TextStyle(fontSize: 12, color: AppPalette.slate500),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _FilterPill(
                  label: 'All Activity',
                  active: _activityFilter == 'all',
                  onTap: () => setState(() => _activityFilter = 'all'),
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: 'You Lent',
                  active: _activityFilter == 'lent',
                  onTap: () => setState(() => _activityFilter = 'lent'),
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: 'You Borrowed',
                  active: _activityFilter == 'borrowed',
                  onTap: () => setState(() => _activityFilter = 'borrowed'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            summaryAsync.when(
              loading: () => const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
              error: (err, _) => Center(child: Text(err.toString())),
              data: (summary) {
                final raw = summary?.recentActivity ?? [];
                final filtered = raw.where((item) {
                  if (_activityFilter == 'lent') return item.impactType == 'lent';
                  if (_activityFilter == 'borrowed') return item.impactType == 'borrowed';
                  return true;
                }).toList();
                return _buildActivityListCard(filtered);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityListCard(List<ActivityItem> items) {
    if (items.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppPalette.slate200),
        ),
        child: const Text(
          'No matching activity yet.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: AppPalette.slate400),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppPalette.slate200),
      ),
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: AppPalette.slate100),
            InkWell(
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => GroupDetailScreen(groupId: items[i].groupId)),
                );
              },
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Builder(builder: (_) {
                      final cat = categoryVisualFor(items[i].category);
                      return Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: cat.bg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: cat.border),
                        ),
                        child: Icon(cat.icon, size: 20, color: cat.fg),
                      );
                    }),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            items[i].title,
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
                            '${items[i].subtitle} ${formatCents(items[i].amountCents, currency: items[i].currency)} • ${formatRelativeDate(items[i].createdAt)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: AppPalette.slate500),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppPalette.slate100,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${groupEmojiFor(items[i].groupName, items[i].groupId)} ${items[i].groupName}',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: AppPalette.slate600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _buildActivityImpact(items[i]),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActivityImpact(ActivityItem item) {
    switch (item.impactType) {
      case 'lent':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Text('you lent', style: TextStyle(fontSize: 11, color: AppPalette.emerald600)),
            Text(
              formatCents(item.impactCents, currency: item.currency),
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: AppPalette.emerald600),
            ),
          ],
        );
      case 'borrowed':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Text('you borrowed', style: TextStyle(fontSize: 11, color: AppPalette.amber600)),
            Text(
              formatCents(item.impactCents, currency: item.currency),
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: AppPalette.amber600),
            ),
          ],
        );
      case 'settled_paid':
      case 'settled_received':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              item.impactType == 'settled_paid' ? 'You paid' : 'You received',
              style: const TextStyle(fontSize: 11, color: AppPalette.slate400),
            ),
            Text(
              formatCents(item.impactCents, currency: item.currency),
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: AppPalette.slate800),
            ),
          ],
        );
      default:
        return const Text(
          'not involved',
          style: TextStyle(fontSize: 11, color: AppPalette.slate400),
        );
    }
  }

  // ---- TAB 3: ACCOUNT ----
  Widget _buildAccountTab(
    AppUser? user,
    OverallSummary? summary,
  ) {
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
        children: [
          const Text(
            'Account',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppPalette.slate900,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppPalette.slate200),
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppPalette.slate900,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    initialsOf(user?.name ?? 'SB'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.name ?? '',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppPalette.slate900,
                        ),
                      ),
                      Text(
                        user?.email ?? '',
                        style: const TextStyle(fontSize: 12, color: AppPalette.slate500),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppPalette.emerald50,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'XpenseSplit Cloud',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppPalette.emerald700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppPalette.slate200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'TOTAL OWED TO YOU',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppPalette.slate400,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatCents(summary?.totalOwedToYouCents ?? 0),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppPalette.emerald600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppPalette.slate200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'TOTAL YOU OWE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppPalette.slate400,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatCents(summary?.totalYouOweCents ?? 0),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppPalette.amber600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppPalette.slate200),
            ),
            child: Column(
              children: [
                ListTile(
                  onTap: () => ref.read(authProvider.notifier).logout(),
                  leading: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppPalette.slate100,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.logout_rounded, size: 20, color: AppPalette.slate600),
                  ),
                  title: const Text(
                    'Log Out',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.slate800,
                    ),
                  ),
                ),
                const Divider(height: 1, color: AppPalette.slate100),
                ListTile(
                  onTap: _confirmDeleteAccount,
                  leading: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF1F2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.delete_forever_rounded, size: 20, color: Color(0xFFE11D48)),
                  ),
                  title: const Text(
                    'Delete Account',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFE11D48),
                    ),
                  ),
                  subtitle: const Text(
                    'Remove your profile and login access',
                    style: TextStyle(fontSize: 11, color: AppPalette.slate400),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AppPalette.slate900 : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? AppPalette.slate900 : AppPalette.slate200,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : AppPalette.slate600,
          ),
        ),
      ),
    );
  }
}

class _BottomNavBar extends StatelessWidget {
  final int activeIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onAddTap;

  const _BottomNavBar({
    required this.activeIndex,
    required this.onSelect,
    required this.onAddTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppPalette.slate200)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavItem(
                icon: Icons.home_rounded,
                label: 'Home',
                active: activeIndex == 0,
                onTap: () => onSelect(0),
              ),
              _NavItem(
                icon: Icons.people_alt_rounded,
                label: 'Friends',
                active: activeIndex == 1,
                onTap: () => onSelect(1),
              ),
              Transform.translate(
                offset: const Offset(0, -14),
                child: InkWell(
                  onTap: onAddTap,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [AppPalette.emerald600, AppPalette.teal500],
                        begin: Alignment.bottomLeft,
                        end: Alignment.topRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppPalette.slate50, width: 4),
                      boxShadow: [
                        BoxShadow(
                          color: AppPalette.emerald600.withOpacity(0.35),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.add_rounded, color: Colors.white, size: 30),
                  ),
                ),
              ),
              _NavItem(
                icon: Icons.show_chart_rounded,
                label: 'Activity',
                active: activeIndex == 2,
                onTap: () => onSelect(2),
              ),
              _NavItem(
                icon: Icons.person_rounded,
                label: 'Account',
                active: activeIndex == 3,
                onTap: () => onSelect(3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? AppPalette.emerald600 : AppPalette.slate400;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
