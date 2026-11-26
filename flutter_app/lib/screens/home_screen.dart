import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/app_providers.dart';
import '../utils/split_utils.dart';
import 'group_detail_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tabIndex = 0;

  Future<void> _refreshAll() async {
    ref.invalidate(groupsProvider);
    ref.invalidate(summaryProvider);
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
                  labelText: 'Group Name (e.g. Goa Trip, Flat 402)',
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
                  hintText: 'e.g. X7K2M9',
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

  Future<void> _editWorkerUrlDialog() async {
    final storage = ref.read(authStorageProvider);
    final current = await storage.getBaseUrl();
    if (!mounted) return;
    final ctrl = TextEditingController(text: current);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cloudflare Worker URL'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Worker Base URL',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await storage.setBaseUrl(ctrl.text);
              ref.invalidate(workerUrlProvider);
              await _refreshAll();
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final groupsAsync = ref.watch(groupsProvider);
    final summaryAsync = ref.watch(summaryProvider);
    final workerUrlAsync = ref.watch(workerUrlProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('ShareBuddy', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: 'Join with Invite Code',
            icon: const Icon(Icons.group_add_outlined),
            onPressed: _showJoinGroupDialog,
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _refreshAll,
          ),
        ],
      ),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              onPressed: _showCreateGroupDialog,
              icon: const Icon(Icons.add),
              label: const Text('New Group'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            selectedIcon: Icon(Icons.groups),
            label: 'Groups',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: 'Activity',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Account',
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          // TAB 0: GROUPS
          RefreshIndicator(
            onRefresh: _refreshAll,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
              children: [
                summaryAsync.when(
                  data: (summary) {
                    if (summary == null) return const SizedBox.shrink();
                    return Container(
                      padding: const EdgeInsets.all(18),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF1CC29F), Color(0xFF0E8F74)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Owed to you',
                                    style: TextStyle(color: Colors.white70, fontSize: 12)),
                                const SizedBox(height: 4),
                                Text(
                                  formatCents(summary.totalOwedToYouCents),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(width: 1, height: 36, color: Colors.white24),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('You owe',
                                    style: TextStyle(color: Colors.white70, fontSize: 12)),
                                const SizedBox(height: 4),
                                Text(
                                  formatCents(summary.totalYouOweCents),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                ),
                groupsAsync.when(
                  loading: () => const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: CircularProgressIndicator(),
                    ),
                  ),
                  error: (err, _) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Text(err.toString(), textAlign: TextAlign.center),
                          const SizedBox(height: 10),
                          FilledButton(onPressed: _refreshAll, child: const Text('Retry')),
                        ],
                      ),
                    ),
                  ),
                  data: (groups) {
                    if (groups.isEmpty) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            children: [
                              const Icon(Icons.group_outlined, size: 48, color: Colors.grey),
                              const SizedBox(height: 10),
                              const Text(
                                'No groups yet',
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Create a new group or join an existing one using an invite code.',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 10,
                                children: [
                                  FilledButton.icon(
                                    onPressed: _showCreateGroupDialog,
                                    icon: const Icon(Icons.add),
                                    label: const Text('Create Group'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _showJoinGroupDialog,
                                    icon: const Icon(Icons.vpn_key_outlined),
                                    label: const Text('Join Code'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    return Column(
                      children: groups.map((g) {
                        final net = g.myNetCents;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => GroupDetailScreen(groupId: g.id),
                                ),
                              );
                            },
                            leading: CircleAvatar(
                              backgroundColor: const Color(0xFF1CC29F).withOpacity(0.16),
                              child: const Icon(Icons.folder_shared_outlined,
                                  color: Color(0xFF0E8F74)),
                            ),
                            title: Text(g.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text('${g.memberCount} members • Code: ${g.inviteCode}'),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  net == 0
                                      ? 'settled'
                                      : (net > 0 ? 'owed to you' : 'you owe'),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: net > 0
                                        ? Colors.green.shade700
                                        : (net < 0 ? Colors.orange.shade800 : Colors.grey),
                                  ),
                                ),
                                if (net != 0)
                                  Text(
                                    formatCents(net.abs(), currency: g.currency),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: net > 0
                                          ? Colors.green.shade700
                                          : Colors.orange.shade800,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          ),

          // TAB 1: ACTIVITY
          RefreshIndicator(
            onRefresh: _refreshAll,
            child: summaryAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text(err.toString())),
              data: (summary) {
                final items = summary?.recentActivity ?? [];
                if (items.isEmpty) {
                  return ListView(
                    children: const [
                      SizedBox(height: 120),
                      Center(child: Text('No recent expenses or settlements.')),
                    ],
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  itemBuilder: (context, idx) {
                    final item = items[idx];
                    final isSettlement = item.type == 'settlement';
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => GroupDetailScreen(groupId: item.groupId),
                            ),
                          );
                        },
                        leading: CircleAvatar(
                          backgroundColor: isSettlement
                              ? Colors.green.withOpacity(0.15)
                              : const Color(0xFF1CC29F).withOpacity(0.15),
                          child: Icon(
                            isSettlement ? Icons.handshake_outlined : Icons.receipt_outlined,
                            color: isSettlement ? Colors.green : const Color(0xFF0E8F74),
                          ),
                        ),
                        title: Text(item.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${item.subtitle} • ${item.groupName}'),
                        trailing: Text(
                          formatCents(item.amountCents, currency: item.currency),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),

          // TAB 2: ACCOUNT
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFF1CC29F),
                    child: Text(
                      (user?.name.isNotEmpty == true) ? user!.name[0].toUpperCase() : 'U',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  ),
                  title: Text(user?.name ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(user?.email ?? ''),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.cloud_outlined),
                  title: const Text('Cloudflare Backend URL'),
                  subtitle: workerUrlAsync.when(
                    data: (u) => Text(u),
                    loading: () => const Text('Loading...'),
                    error: (_, __) => const Text('Not configured'),
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _editWorkerUrlDialog,
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () => ref.read(authProvider.notifier).logout(),
                icon: const Icon(Icons.logout, color: Colors.red),
                label: const Text('Log Out', style: TextStyle(color: Colors.red)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
