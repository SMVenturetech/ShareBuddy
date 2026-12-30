import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../models/models.dart';
import '../services/offline_queue_service.dart';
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

class _HomeScreenState extends ConsumerState<HomeScreen> with WidgetsBindingObserver {
  int _tabIndex = 0; // 0: Home, 1: Friends, 2: Activity, 3: Account
  String _searchQuery = '';
  String _activityFilter = 'all'; // 'all' | 'lent' | 'borrowed'
  final Set<String> _collapsedActivityGroups = {};
  bool _activeGroupsExpanded = true;
  bool _completedTripsExpanded = true;
  bool _syncingQueue = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncPendingQueue(silent: true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncPendingQueue(silent: true);
    }
  }

  Future<void> _syncPendingQueue({bool silent = false}) async {
    if (_syncingQueue) return;
    _syncingQueue = true;
    try {
      final res = await syncOfflineQueueAndRefresh(ref);
      if (!silent && mounted) {
        if (res.synced > 0) {
          _showToast(
            'Synced ${res.synced} offline expense${res.synced == 1 ? '' : 's'}!',
          );
        } else if (res.failed > 0) {
          _showToast('Still offline — will sync automatically when online.');
        } else {
          _showToast('Everything is already synced.');
        }
      }
    } finally {
      _syncingQueue = false;
    }
  }

  Future<void> _refreshAll() async {
    await _syncPendingQueue(silent: true);
    ref.invalidate(groupsProvider);
    ref.invalidate(summaryProvider);
    ref.invalidate(offlineQueueProvider);
  }

  void _showToast(String msg) {
    if (!mounted) return;
    final colors = AppColors.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        backgroundColor: colors.isDark ? const Color(0xFF1E293B) : AppPalette.slate900,
      ),
    );
  }

  Future<void> _showCreateGroupDialog() async {
    final nameCtrl = TextEditingController();
    String currency = 'INR';
    String groupType = 'trip';
    String tripMode = 'friends';
    String? avatarData;
    Uint8List? previewBytes;
    bool busy = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isCircle = groupType == 'circle';
          return AlertDialog(
            title: const Text('Create Group / Circle'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      GroupAvatar(
                        groupId: 'new_${nameCtrl.text.trim()}',
                        name: nameCtrl.text.trim().isEmpty ? 'Group' : nameCtrl.text.trim(),
                        isCircle: isCircle,
                        avatarBytes: previewBytes,
                        size: 52,
                        radius: 16,
                        emojiSize: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            OutlinedButton.icon(
                              onPressed: busy
                                  ? null
                                  : () async {
                                      try {
                                        final picked = await ImagePicker().pickImage(
                                          source: ImageSource.gallery,
                                          maxWidth: 180,
                                          maxHeight: 180,
                                          imageQuality: 65,
                                        );
                                        if (picked == null) return;
                                        final bytes = await picked.readAsBytes();
                                        setDialogState(() {
                                          previewBytes = bytes;
                                          avatarData = base64Encode(bytes);
                                          err = null;
                                        });
                                      } catch (e) {
                                        setDialogState(() => err = 'Could not load photo: $e');
                                      }
                                    },
                              icon: const Icon(Icons.add_a_photo_outlined, size: 15),
                              label: Text(
                                previewBytes == null ? 'Group Photo' : 'Change',
                                style: const TextStyle(fontSize: 12),
                              ),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              ),
                            ),
                            if (previewBytes != null)
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => setDialogState(() {
                                          previewBytes = null;
                                          avatarData = null;
                                        }),
                                child: const Text('Remove',
                                    style: TextStyle(fontSize: 12, color: Colors.red)),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'trip',
                        label: Text('Trip', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.flight_takeoff_rounded, size: 16),
                      ),
                      ButtonSegment(
                        value: 'circle',
                        label: Text('Everyday Circle', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.groups_rounded, size: 16),
                      ),
                    ],
                    selected: {groupType},
                    onSelectionChanged: (sel) {
                      if (sel.isNotEmpty) {
                        setDialogState(() => groupType = sel.first);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isCircle
                        ? 'For office lunches, roommates, WiFi bills, OTT plans & recurring splits.'
                        : 'For trips & events with per-head cost & completion archive.',
                    style: const TextStyle(fontSize: 11, color: AppPalette.slate500),
                  ),
                  if (!isCircle) ...[
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'friends',
                          label: Text('Friends', style: TextStyle(fontSize: 12)),
                          icon: Icon(Icons.person_outline_rounded, size: 16),
                        ),
                        ButtonSegment(
                          value: 'family',
                          label: Text('Family Trip', style: TextStyle(fontSize: 12)),
                          icon: Icon(Icons.family_restroom_rounded, size: 16),
                        ),
                      ],
                      selected: {tripMode},
                      onSelectionChanged: (sel) {
                        if (sel.isNotEmpty) {
                          setDialogState(() => tripMode = sel.first);
                        }
                      },
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tripMode == 'family'
                          ? 'Group adults by family/couple. Bills roll up & settle family-to-family (adults only).'
                          : 'Individual split mode — each member settles separately.',
                      style: const TextStyle(fontSize: 11, color: AppPalette.slate500),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: isCircle ? 'Circle Name (e.g. Office Food Time)' : 'Group Name',
                      border: const OutlineInputBorder(),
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
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: isCircle ? AppPalette.violet600 : AppPalette.emerald600,
                ),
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
                                groupType: groupType,
                                tripMode: tripMode,
                                avatarData: avatarData,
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
          );
        },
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

  Future<void> _openEditProfileSheet(AppUser user) async {
    final nameCtrl = TextEditingController(text: user.name);
    final upiCtrl = TextEditingController(text: user.upiId ?? '');
    final waCtrl = TextEditingController(text: user.whatsappPhone ?? '');
    String? avatarData = user.avatarData;
    Uint8List? previewBytes = user.avatarBytes;
    bool updateAvatar = false;
    bool saving = false;
    String? err;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final colors = AppColors.of(ctx);
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return Container(
            padding: EdgeInsets.fromLTRB(20, 16, 20, bottomInset + 24),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Edit Profile',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: saving ? null : () => Navigator.pop(ctx, false),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Center(
                  child: Column(
                    children: [
                      UserAvatar(
                        userId: user.id,
                        name: nameCtrl.text.trim().isNotEmpty ? nameCtrl.text.trim() : user.name,
                        avatarBytes: previewBytes,
                        size: 76,
                        radius: 24,
                        fontSize: 22,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          TextButton.icon(
                            onPressed: saving
                                ? null
                                : () async {
                                    try {
                                      final picked = await ImagePicker().pickImage(
                                        source: ImageSource.gallery,
                                        maxWidth: 180,
                                        maxHeight: 180,
                                        imageQuality: 70,
                                      );
                                      if (picked == null) return;
                                      final bytes = await picked.readAsBytes();
                                      final b64 = base64Encode(bytes);
                                      setSheetState(() {
                                        previewBytes = bytes;
                                        avatarData = b64;
                                        updateAvatar = true;
                                        err = null;
                                      });
                                    } catch (e) {
                                      setSheetState(() => err = 'Could not load image: $e');
                                    }
                                  },
                            icon: const Icon(Icons.photo_library_outlined, size: 17),
                            label: const Text('Choose Photo'),
                          ),
                          if (previewBytes != null)
                            TextButton(
                              onPressed: saving
                                  ? null
                                  : () => setSheetState(() {
                                        previewBytes = null;
                                        avatarData = null;
                                        updateAvatar = true;
                                      }),
                              child: Text('Remove', style: TextStyle(color: colors.dangerText)),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => setSheetState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Full Name',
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
                const SizedBox(height: 12),
                TextField(
                  controller: upiCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: 'Primary UPI ID (optional)',
                    hintText: 'e.g. name@okicici',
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
                const SizedBox(height: 12),
                TextField(
                  controller: waCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: 'WhatsApp Number (optional)',
                    hintText: 'e.g. +91 98765 43210',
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
                if (err != null) ...[
                  const SizedBox(height: 10),
                  Text(err!, style: TextStyle(color: colors.dangerText, fontSize: 12)),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final trimmed = nameCtrl.text.trim();
                          final upiTrimmed = upiCtrl.text.trim();
                          final waTrimmed = waCtrl.text.trim().replaceAll(RegExp(r'[\s\-()]'), '');
                          if (trimmed.length < 2) {
                            setSheetState(() => err = 'Name must be at least 2 characters.');
                            return;
                          }
                          if (upiTrimmed.isNotEmpty &&
                              !RegExp(r'^[a-zA-Z0-9._-]{2,}@[a-zA-Z0-9.-]{2,}$')
                                  .hasMatch(upiTrimmed)) {
                            setSheetState(() =>
                                err = 'Enter a valid UPI ID (e.g. name@okicici) or leave blank.');
                            return;
                          }
                          if (waTrimmed.isNotEmpty &&
                              !RegExp(r'^\+?\d{10,15}$').hasMatch(waTrimmed)) {
                            setSheetState(() =>
                                err = 'Enter a valid 10-15 digit WhatsApp number or leave blank.');
                            return;
                          }
                          setSheetState(() {
                            saving = true;
                            err = null;
                          });
                          try {
                            await ref.read(authProvider.notifier).updateProfile(
                                  name: trimmed,
                                  avatarData: avatarData,
                                  updateAvatar: updateAvatar,
                                  upiId: upiTrimmed,
                                  updateUpi: true,
                                  whatsappPhone: waTrimmed,
                                  updateWhatsapp: true,
                                );
                            ref.invalidate(groupsProvider);
                            ref.invalidate(summaryProvider);
                            if (ctx.mounted) Navigator.pop(ctx, true);
                          } catch (e) {
                            setSheetState(() {
                              saving = false;
                              err = e.toString();
                            });
                          }
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppPalette.emerald600,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Text(
                    saving ? 'Saving...' : 'Save Profile',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    if (saved == true) {
      _showToast('Profile updated!');
    }
  }

  Future<void> _openGlobalAddExpense(List<GroupSummary> groups, AppUser? user) async {
    if (user == null) return;
    final activeGroups = groups.where((g) => !g.isCompleted).toList();
    if (activeGroups.isEmpty) {
      _showToast('Create or join an active group first to add an expense.');
      if (groups.isEmpty) _showCreateGroupDialog();
      return;
    }
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddExpenseScreen(
          groups: activeGroups,
          initialGroupId: activeGroups.first.id,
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
    final activeGroups = groups.where((g) => !g.isCompleted).toList();
    final friends = summary?.friendBalances ?? [];
    if (activeGroups.isEmpty || friends.isEmpty) {
      _showToast('No active groups with friends available to settle.');
      return;
    }

    final scopedGroups = targetUserId != null
        ? activeGroups
            .where((g) => g.members.isEmpty || g.members.any((m) => m.id == targetUserId))
            .toList()
        : activeGroups
            .where((g) => g.members.isEmpty || g.members.any((m) => m.id != user.id))
            .toList();

    if (scopedGroups.isEmpty) {
      _showToast('No active shared group with friends available to settle.');
      return;
    }

    final scopedMemberIds = scopedGroups
        .expand((g) => g.members.map((m) => m.id))
        .where((id) => id != user.id)
        .toSet();

    final targets = friends
        .where((f) => scopedMemberIds.isEmpty || scopedMemberIds.contains(f.userId))
        .map((f) => SettleUpTarget(
              userId: f.userId,
              name: f.name,
              netCents: f.netCents,
              avatarBytes: f.avatarBytes,
              upiId: f.upiId,
            ))
        .toList();

    if (targets.isEmpty) {
      _showToast('No active groups with friends available to settle.');
      return;
    }

    String initialGid;
    if (groupId != null && scopedGroups.any((g) => g.id == groupId)) {
      initialGid = groupId;
    } else {
      final unsettled = scopedGroups.where((g) => g.myNetCents != 0);
      initialGid = unsettled.isNotEmpty ? unsettled.first.id : scopedGroups.first.id;
    }

    final settled = await showSettleUpSheet(
      context: context,
      currentUserId: user.id,
      groups: scopedGroups,
      targets: targets,
      initialGroupId: initialGid,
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
    final colors = AppColors.of(context);

    final groups = groupsAsync.valueOrNull ?? const <GroupSummary>[];
    final summary = summaryAsync.valueOrNull;

    return Scaffold(
      backgroundColor: colors.bg,
      extendBody: true,
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _buildDashboardTab(user, groupsAsync, summaryAsync),
          _buildFriendsTab(groups, summary, user),
          _buildActivityTab(summaryAsync, groups),
          _buildAccountTab(user, summary),
        ],
      ),
      bottomNavigationBar: _BottomNavBar(
        activeIndex: _tabIndex,
        user: user,
        hasActivityAlert: (summary?.dueRecurringBills.isNotEmpty ?? false) ||
            (summary?.paymentReminders.isNotEmpty ?? false),
        onSelect: (idx) => setState(() => _tabIndex = idx),
        onAddTap: () => _openGlobalAddExpense(groups, user),
      ),
    );
  }

  Widget _buildBalanceStatCard({
    required String label,
    required String amountText,
    required IconData icon,
    required Color bg,
    required Color border,
    required Color iconBg,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: fg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    amountText,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _postDueBill(RecurringBillItem bill) async {
    try {
      await ref.read(apiClientProvider).postRecurringBill(
            groupId: bill.groupId,
            billId: bill.id,
          );
      ref.invalidate(groupDetailProvider(bill.groupId));
      await _refreshAll();
      _showToast('Posted "${bill.description}"!');
    } catch (e) {
      _showToast(e.toString());
    }
  }

  Future<void> _skipDueBill(RecurringBillItem bill) async {
    try {
      await ref.read(apiClientProvider).skipRecurringBill(
            groupId: bill.groupId,
            billId: bill.id,
          );
      ref.invalidate(groupDetailProvider(bill.groupId));
      await _refreshAll();
      _showToast('Skipped "${bill.description}" until next cycle.');
    } catch (e) {
      _showToast(e.toString());
    }
  }

  Future<void> _openEditAndPostDueBill(
    List<GroupSummary> groups,
    AppUser? user,
    RecurringBillItem bill,
  ) async {
    if (user == null) return;
    final matching = groups.where((g) => g.id == bill.groupId).toList();
    if (matching.isEmpty) return;
    final posted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddExpenseScreen(
          groups: matching,
          initialGroupId: bill.groupId,
          currentUserId: user.id,
          lockGroup: true,
          prefillRecurringBill: bill,
        ),
      ),
    );
    if (posted == true) {
      _showToast('Updated bill posted!');
    }
  }

  Future<void> _sendFriendReminder(FriendBalance friend, AppUser? user) async {
    if (user == null || friend.defaultGroupId.isEmpty) {
      _showToast('Open a shared group to send a payment reminder.');
      return;
    }
    try {
      final res = await ref.read(apiClientProvider).sendPaymentReminder(
            groupId: friend.defaultGroupId,
            fromUserId: friend.userId,
            toUserId: user.id,
            amountCents: friend.netCents.abs(),
          );
      ref.invalidate(summaryProvider);
      _showToast(
        res.emailSent
            ? 'Reminder sent to ${friend.name} (App + Email)!'
            : 'In-app reminder sent to ${friend.name}!',
      );
    } catch (e) {
      _showToast(e.toString());
    }
  }

  Future<void> _dismissReminder(String reminderId) async {
    try {
      await ref.read(apiClientProvider).dismissReminder(reminderId);
      ref.invalidate(summaryProvider);
    } catch (e) {
      _showToast(e.toString());
    }
  }

  Future<void> _undoReminderSettlement(PaymentReminderItem reminder) async {
    if (reminder.settlementId == null || reminder.settlementId!.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Not Received / Undo?'),
        content: Text(
          'Remove the ${formatCents(reminder.amountCents, currency: reminder.currency)} settlement from ${reminder.fromUserName} in ${reminder.groupName} and reopen this balance?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Settled'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Not Received / Undo'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(apiClientProvider).deleteSettlement(
            groupId: reminder.groupId,
            settlementId: reminder.settlementId!,
          );
      ref.invalidate(groupDetailProvider(reminder.groupId));
      ref.invalidate(groupsProvider);
      ref.invalidate(summaryProvider);
      _showToast('Settlement undone & ${reminder.fromUserName} alerted.');
    } catch (e) {
      _showToast(e.toString());
    }
  }

  Future<void> _openNotificationsSheet(
    List<GroupSummary> groups,
    OverallSummary? summary,
    AppUser? user,
  ) async {
    final dueBills = summary?.dueRecurringBills ?? const <RecurringBillItem>[];
    final reminders = summary?.paymentReminders ?? const <PaymentReminderItem>[];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final colors = AppColors.of(ctx);
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.82,
          ),
          padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.of(ctx).padding.bottom + 20),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Notifications & Sync',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.emeraldBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.emeraldBorder),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.cloud_done_rounded, size: 18, color: colors.emeraldText),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'All balances are synced with cloud.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.emeraldText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (reminders.isNotEmpty) ...[
                  Text(
                    'PAYMENT ALERTS & RECEIPTS (${reminders.length})',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final r in reminders) ...[
                    Builder(builder: (_) {
                      final isConfirm = r.kind == 'settlement_confirm';
                      final isUpiNudge = r.kind == 'upi_nudge';
                      final cardBg = isConfirm
                          ? colors.emeraldBg
                          : isUpiNudge
                              ? colors.violetBg
                              : colors.amberBg;
                      final cardBorder = isConfirm
                          ? colors.emeraldBorder
                          : isUpiNudge
                              ? colors.violetBorder
                              : colors.amberBorder;
                      final accentText = isConfirm
                          ? colors.emeraldText
                          : isUpiNudge
                              ? colors.violetText
                              : colors.amberText;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: cardBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    isConfirm
                                        ? 'Payment Received Notice'
                                        : isUpiNudge
                                            ? 'UPI ID Requested'
                                            : 'Payment Reminder',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: accentText,
                                    ),
                                  ),
                                ),
                                if (r.amountCents > 0)
                                  Text(
                                    formatCents(r.amountCents, currency: r.currency),
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: accentText,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              r.message,
                              style: TextStyle(fontSize: 12, color: colors.textPrimary),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                if (isConfirm && r.settlementId != null) ...[
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        _undoReminderSettlement(r);
                                      },
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: colors.dangerText,
                                        side: BorderSide(color: colors.dangerBorder),
                                        padding: const EdgeInsets.symmetric(vertical: 8),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                      ),
                                      child: const Text(
                                        'Not Received / Undo',
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: FilledButton(
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        _dismissReminder(r.id);
                                      },
                                      style: FilledButton.styleFrom(
                                        backgroundColor: AppPalette.emerald600,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(vertical: 8),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                      ),
                                      child: const Text(
                                        'Got it',
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                                ] else if (isUpiNudge && user != null) ...[
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        _dismissReminder(r.id);
                                      },
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(vertical: 8),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                      ),
                                      child: const Text('Dismiss', style: TextStyle(fontSize: 11)),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: FilledButton(
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        _dismissReminder(r.id);
                                        _openEditProfileSheet(user);
                                      },
                                      style: FilledButton.styleFrom(
                                        backgroundColor: AppPalette.violet600,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(vertical: 8),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                      ),
                                      child: const Text(
                                        'Add UPI ID',
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                                ] else ...[
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        _dismissReminder(r.id);
                                      },
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(vertical: 8),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                      ),
                                      child: const Text('Dismiss', style: TextStyle(fontSize: 11)),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: FilledButton(
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        _openGlobalSettleUp(
                                          groups,
                                          summary,
                                          user,
                                          targetUserId: r.toUserId,
                                          groupId: r.groupId,
                                          suggestedCents: r.amountCents > 0 ? r.amountCents : null,
                                        );
                                      },
                                      style: FilledButton.styleFrom(
                                        backgroundColor: AppPalette.emerald600,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(vertical: 8),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                      ),
                                      child: Text(
                                        (r.toUpiId != null && r.toUpiId!.isNotEmpty)
                                            ? 'Pay via UPI'
                                            : 'Confirm Receipt',
                                        style: const TextStyle(
                                            fontSize: 11, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                  const SizedBox(height: 8),
                ],
                Text(
                  'DUE RECURRING BILLS (${dueBills.length})',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                if (dueBills.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: colors.cardAlt,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: colors.border),
                    ),
                    child: Text(
                      'No recurring OTT, WiFi, or monthly bills are due right now.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: colors.textMuted),
                    ),
                  )
                else
                  for (final bill in dueBills) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.cardAlt,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: colors.amberBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  bill.description,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                formatCents(bill.amountCents, currency: bill.currency),
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: colors.amberText,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${bill.groupName} • Paid by ${bill.paidByName} • Due ${bill.nextDueDate}',
                            style: TextStyle(fontSize: 11, color: colors.textMuted),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _skipDueBill(bill);
                                  },
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text('Skip', style: TextStyle(fontSize: 12)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _openEditAndPostDueBill(groups, user, bill);
                                  },
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text('Edit Amount', style: TextStyle(fontSize: 12)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: FilledButton(
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _postDueBill(bill);
                                  },
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppPalette.emerald600,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text('Post', style: TextStyle(fontSize: 12)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _archiveGroupFromHome(GroupSummary group) async {
    try {
      await ref.read(apiClientProvider).archiveGroup(group.id);
      await _refreshAll();
      _showToast('Archived "${group.name}". View anytime in Archived Trips.');
    } catch (e) {
      _showToast(e.toString());
    }
  }

  Future<void> _openArchivedTripsSheet(List<GroupSummary> archivedGroups) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.of(context).card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        final colors = AppColors.of(ctx);
        var items = List<GroupSummary>.from(archivedGroups);
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Archived Trips (${items.length})',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: Icon(Icons.close_rounded, color: colors.textSecondary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Tap a trip to view full expense history or tap Unarchive to bring it back to Home.',
                      style: TextStyle(fontSize: 12, color: colors.textMuted),
                    ),
                    const SizedBox(height: 14),
                    if (items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          'No archived trips yet. Complete a trip first, then tap Archive.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: colors.textMuted),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.of(ctx).size.height * 0.55,
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: items.length,
                          separatorBuilder: (_, __) => Divider(height: 1, color: colors.divider),
                          itemBuilder: (_, idx) {
                            final g = items[idx];
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                              onTap: () {
                                Navigator.pop(ctx);
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => GroupDetailScreen(groupId: g.id),
                                  ),
                                );
                              },
                              leading: GroupAvatar(
                                groupId: g.id,
                                name: g.name,
                                isCircle: g.isCircle,
                                avatarBytes: g.avatarBytes,
                                size: 42,
                                radius: 14,
                                emojiSize: 18,
                              ),
                              title: Text(
                                g.name,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                ),
                              ),
                              subtitle: Text(
                                '${g.memberCount} members • Total ${formatCents(g.totalGroupSpendCents, currency: g.currency)}',
                                style: TextStyle(fontSize: 11, color: colors.textMuted),
                              ),
                              trailing: TextButton(
                                onPressed: () async {
                                  try {
                                    await ref.read(apiClientProvider).unarchiveGroup(g.id);
                                    setSheetState(() => items.removeWhere((x) => x.id == g.id));
                                    await _refreshAll();
                                    _showToast('Restored "${g.name}" to Completed Trips.');
                                  } catch (e) {
                                    _showToast(e.toString());
                                  }
                                },
                                child: const Text(
                                  'Unarchive',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ---- TAB 0: DASHBOARD / HOME ----
  Widget _buildDashboardTab(
    AppUser? user,
    AsyncValue<List<GroupSummary>> groupsAsync,
    AsyncValue<OverallSummary?> summaryAsync,
  ) {
    final groups = groupsAsync.valueOrNull ?? const <GroupSummary>[];
    final activeGroups = groups.where((g) => !g.isCompleted && !g.isArchived).toList();
    final completedGroups = groups.where((g) => g.isCompleted && !g.isArchived).toList();
    final archivedGroups = groups.where((g) => g.isArchived).toList();
    final pendingQueue = ref.watch(offlineQueueProvider).valueOrNull ?? const <QueuedExpenseMutation>[];
    final isOfflineCache = ref.read(apiClientProvider).lastReadWasOfflineCache;
    final summary = summaryAsync.valueOrNull;
    final netCents = summary?.netCents ?? 0;
    final owedToYou = summary?.totalOwedToYouCents ?? 0;
    final youOwe = summary?.totalYouOweCents ?? 0;
    final isPositive = netCents >= 0;
    final primaryCurrency = groups.isNotEmpty ? groups.first.currency : 'INR';
    final colors = AppColors.of(context);

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 110),
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    UserAvatar(
                      userId: user?.id ?? 'u',
                      name: user?.name ?? 'XP',
                      avatarBytes: user?.avatarBytes,
                      size: 42,
                      radius: 14,
                      fontSize: 14,
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Welcome back,',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: colors.textMuted,
                          ),
                        ),
                        Text(
                          user?.name ?? 'XpenseSplit',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Row(
                  children: [
                    Tooltip(
                      message: colors.isDark ? 'Switch to Light mode' : 'Switch to Dark mode',
                      child: InkWell(
                        onTap: () {
                          final nextMode = colors.isDark ? ThemeMode.light : ThemeMode.dark;
                          ref.read(themeModeProvider.notifier).setMode(nextMode);
                        },
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: colors.card,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: colors.border),
                          ),
                          child: Icon(
                            colors.isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                            size: 20,
                            color: colors.isDark ? const Color(0xFFFBBF24) : colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: () => _openNotificationsSheet(groups, summary, user),
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: colors.card,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: colors.border),
                            ),
                            child: Icon(Icons.notifications_none_rounded,
                                color: colors.textSecondary),
                          ),
                          Positioned(
                            top: ((summary?.dueRecurringBills.length ?? 0) +
                                        (summary?.paymentReminders.length ?? 0)) >
                                    0
                                ? -3
                                : 10,
                            right: ((summary?.dueRecurringBills.length ?? 0) +
                                        (summary?.paymentReminders.length ?? 0)) >
                                    0
                                ? -3
                                : 10,
                            child: ((summary?.dueRecurringBills.length ?? 0) +
                                        (summary?.paymentReminders.length ?? 0)) >
                                    0
                                ? Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppPalette.amber600,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: colors.card, width: 1.5),
                                    ),
                                    child: Text(
                                      '${(summary?.dueRecurringBills.length ?? 0) + (summary?.paymentReminders.length ?? 0)}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  )
                                : Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: AppPalette.emerald600,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: colors.card, width: 1.5),
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),

            if (summary != null && summary.dueRecurringBills.isNotEmpty) ...[
              Builder(builder: (_) {
                final firstDue = summary.dueRecurringBills.first;
                return Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.amberBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: colors.amberBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.notifications_active_rounded,
                              size: 18, color: colors.amberText),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              summary.dueRecurringBills.length == 1
                                  ? 'Recurring Bill Due: ${firstDue.description}'
                                  : '${summary.dueRecurringBills.length} Recurring Bills Due',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: colors.amberText,
                              ),
                            ),
                          ),
                          Text(
                            formatCents(firstDue.amountCents, currency: firstDue.currency),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: colors.amberText,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${firstDue.groupName} • Due ${firstDue.nextDueDate}',
                        style: TextStyle(fontSize: 11, color: colors.amberText),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          FilledButton(
                            onPressed: () => _postDueBill(firstDue),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppPalette.amber600,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              minimumSize: Size.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('Post in 1 Tap',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => _openEditAndPostDueBill(groups, user, firstDue),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colors.amberText,
                              side: BorderSide(color: colors.amberBorder),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('Edit Amount',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          ),
                          if (summary.dueRecurringBills.length > 1) ...[
                            const Spacer(),
                            TextButton(
                              onPressed: () => _openNotificationsSheet(groups, summary, user),
                              child: Text('View all',
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: colors.amberText)),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                );
              }),
            ],

            if (pendingQueue.isNotEmpty || isOfflineCache) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: colors.amberBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: colors.amberBorder),
                ),
                child: Row(
                  children: [
                    Icon(
                      pendingQueue.isNotEmpty
                          ? Icons.cloud_upload_outlined
                          : Icons.cloud_off_rounded,
                      size: 18,
                      color: colors.amberText,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        pendingQueue.isNotEmpty
                            ? '${pendingQueue.length} offline expense${pendingQueue.length == 1 ? '' : 's'} queued for sync'
                            : 'Offline mode — showing saved trip cache',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colors.amberText,
                        ),
                      ),
                    ),
                    if (pendingQueue.isNotEmpty)
                      TextButton(
                        onPressed: () => _syncPendingQueue(silent: false),
                        style: TextButton.styleFrom(
                          foregroundColor: colors.amberText,
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text(
                          'Sync Now',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (summary != null && summary.paymentReminders.isNotEmpty) ...[
              Builder(builder: (_) {
                final firstAlert = summary.paymentReminders.first;
                final isConfirm = firstAlert.kind == 'settlement_confirm';
                final isUpiNudge = firstAlert.kind == 'upi_nudge';
                return Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isConfirm
                        ? colors.emeraldBg
                        : isUpiNudge
                            ? colors.violetBg
                            : colors.amberBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isConfirm
                          ? colors.emeraldBorder
                          : isUpiNudge
                              ? colors.violetBorder
                              : colors.amberBorder,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isConfirm
                                ? Icons.verified_outlined
                                : isUpiNudge
                                    ? Icons.qr_code_2_rounded
                                    : Icons.payments_outlined,
                            size: 18,
                            color: isConfirm
                                ? colors.emeraldText
                                : isUpiNudge
                                    ? colors.violetText
                                    : colors.amberText,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              summary.paymentReminders.length == 1
                                  ? (isConfirm
                                      ? 'Payment Received Notice'
                                      : isUpiNudge
                                          ? 'UPI ID Requested'
                                          : 'Payment Reminder')
                                  : '${summary.paymentReminders.length} Payment Alerts',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: isConfirm
                                    ? colors.emeraldText
                                    : isUpiNudge
                                        ? colors.violetText
                                        : colors.amberText,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => _openNotificationsSheet(groups, summary, user),
                            style: TextButton.styleFrom(
                              minimumSize: Size.zero,
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            ),
                            child: Text(
                              'Review',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: isConfirm
                                    ? colors.emeraldText
                                    : isUpiNudge
                                        ? colors.violetText
                                        : colors.amberText,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        firstAlert.message,
                        style: TextStyle(fontSize: 12, color: colors.textPrimary),
                      ),
                    ],
                  ),
                );
              }),
            ],

            // Overall Net Balance Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.border),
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
                            Text(
                              'TOTAL NET BALANCE',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: colors.textMuted,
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
                                    ? colors.textPrimary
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
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton(
                        onPressed: (owedToYou > 0 || youOwe > 0)
                            ? () => _openGlobalSettleUp(groups, summary, user)
                            : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppPalette.emerald600,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: colors.pillBg,
                          disabledForegroundColor: colors.textMuted,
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
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _buildBalanceStatCard(
                            label: 'YOU OWE',
                            amountText: formatCents(youOwe, currency: primaryCurrency),
                            icon: Icons.north_east_rounded,
                            bg: colors.amberBg,
                            border: colors.amberBorder,
                            iconBg: AppPalette.amber600.withOpacity(0.16),
                            fg: colors.amberText,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildBalanceStatCard(
                            label: 'YOU ARE OWED',
                            amountText: formatCents(owedToYou, currency: primaryCurrency),
                            icon: Icons.south_west_rounded,
                            bg: colors.emeraldBg,
                            border: colors.emeraldBorder,
                            iconBg: AppPalette.emerald600.withOpacity(0.16),
                            fg: colors.emeraldText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),

            // Active Groups Header + Create/Join Pills
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                InkWell(
                  onTap: activeGroups.length > 2
                      ? () => setState(() => _activeGroupsExpanded = !_activeGroupsExpanded)
                      : null,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Active Groups (${activeGroups.length})',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        if (activeGroups.length > 2) ...[
                          const SizedBox(width: 4),
                          Icon(
                            _activeGroupsExpanded
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 20,
                            color: colors.textMuted,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: _showJoinGroupDialog,
                      icon: const Icon(Icons.vpn_key_rounded, size: 15),
                      label: const Text('Join', style: TextStyle(fontSize: 12)),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.textSecondary,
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
                  color: colors.card,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: colors.border),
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
                      color: colors.card,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: colors.border),
                    ),
                    child: Column(
                      children: [
                        const Text('🌴', style: TextStyle(fontSize: 34)),
                        const SizedBox(height: 8),
                        Text(
                          'No groups yet',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Create a group or join one with a 6-character invite code.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: colors.textMuted),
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

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (activeGroups.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: colors.card,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: colors.border),
                        ),
                        child: Text(
                          'All your trips are marked Completed! Tap + New to start a new group.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: colors.textMuted),
                        ),
                      )
                    else if (activeGroups.length <= 2)
                      SizedBox(
                        height: 184,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: activeGroups.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 12),
                          itemBuilder: (_, idx) => _buildGroupCard(activeGroups[idx], colors),
                        ),
                      )
                    else if (!_activeGroupsExpanded)
                      InkWell(
                        onTap: () => setState(() => _activeGroupsExpanded = true),
                        borderRadius: BorderRadius.circular(18),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: colors.card,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: colors.border),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.folder_outlined, size: 18, color: colors.textMuted),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${activeGroups.length} active groups collapsed — tap to expand',
                                  style: TextStyle(fontSize: 12, color: colors.textSecondary),
                                ),
                              ),
                              Icon(Icons.expand_more_rounded, color: colors.textMuted),
                            ],
                          ),
                        ),
                      )
                    else
                      Container(
                        decoration: BoxDecoration(
                          color: colors.card,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: colors.border),
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < activeGroups.length; i++) ...[
                              if (i > 0) Divider(height: 1, color: colors.divider),
                              _buildActiveGroupListTile(activeGroups[i], colors),
                            ],
                          ],
                        ),
                      ),
                    if (completedGroups.isNotEmpty || archivedGroups.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          InkWell(
                            onTap: () => setState(
                                () => _completedTripsExpanded = !_completedTripsExpanded),
                            borderRadius: BorderRadius.circular(10),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Completed Trips (${completedGroups.length})',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    _completedTripsExpanded
                                        ? Icons.expand_less_rounded
                                        : Icons.expand_more_rounded,
                                    size: 20,
                                    color: colors.textMuted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (archivedGroups.isNotEmpty)
                            TextButton.icon(
                              onPressed: () => _openArchivedTripsSheet(archivedGroups),
                              icon: const Icon(Icons.inventory_2_outlined, size: 15),
                              label: Text(
                                'Archived (${archivedGroups.length})',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: colors.textSecondary,
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                        ],
                      ),
                      if (_completedTripsExpanded) ...[
                        const SizedBox(height: 10),
                        if (completedGroups.isEmpty)
                          InkWell(
                            onTap: () => _openArchivedTripsSheet(archivedGroups),
                            borderRadius: BorderRadius.circular(18),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                color: colors.card,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: colors.border),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.inventory_2_outlined,
                                      size: 18, color: colors.textMuted),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'All completed trips are archived (${archivedGroups.length}). Tap to view or restore.',
                                      style: TextStyle(fontSize: 12, color: colors.textSecondary),
                                    ),
                                  ),
                                  Icon(Icons.chevron_right_rounded, color: colors.textMuted),
                                ],
                              ),
                            ),
                          )
                        else
                          Container(
                            decoration: BoxDecoration(
                              color: colors.card,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: colors.border),
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < completedGroups.length; i++) ...[
                                  if (i > 0) Divider(height: 1, color: colors.divider),
                                  ListTile(
                                    onTap: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              GroupDetailScreen(groupId: completedGroups[i].id),
                                        ),
                                      );
                                    },
                                    leading: GroupAvatar(
                                      groupId: completedGroups[i].id,
                                      name: completedGroups[i].name,
                                      isCircle: completedGroups[i].isCircle,
                                      avatarBytes: completedGroups[i].avatarBytes,
                                      size: 42,
                                      radius: 14,
                                      emojiSize: 18,
                                    ),
                                    title: Text(
                                      completedGroups[i].name,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${completedGroups[i].memberCount} members • Total ${formatCents(completedGroups[i].totalGroupSpendCents, currency: completedGroups[i].currency)}',
                                      style: TextStyle(fontSize: 11, color: colors.textMuted),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: colors.pillBg,
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            'Completed',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: colors.textSecondary,
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Archive trip',
                                          onPressed: () =>
                                              _archiveGroupFromHome(completedGroups[i]),
                                          icon: Icon(
                                            Icons.archive_outlined,
                                            size: 19,
                                            color: colors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 22),

            // Recent Activity Feed
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Recent Activity',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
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
            Builder(builder: (_) {
              final archivedIds = archivedGroups.map((g) => g.id).toSet();
              final visibleRecent = (summary?.recentActivity ?? [])
                  .where((a) => !archivedIds.contains(a.groupId))
                  .take(5)
                  .toList();
              return _buildActivityListCard(visibleRecent);
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveGroupListTile(GroupSummary g, AppColors colors) {
    final isCircle = g.isCircle;
    final bal = g.myNetCents;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => GroupDetailScreen(groupId: g.id)),
        );
      },
      leading: GroupAvatar(
        groupId: g.id,
        name: g.name,
        isCircle: isCircle,
        avatarBytes: g.avatarBytes,
        size: 42,
        radius: 14,
        emojiSize: 18,
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              g.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          if (isCircle || g.isFamilyTrip) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isCircle ? colors.violetBg : colors.emeraldBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                isCircle ? 'Circle' : 'Family',
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  color: isCircle ? colors.violetText : colors.emeraldText,
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: Text(
        '${g.memberCount} members${g.recurringCount > 0 ? ' • ${g.recurringCount} recurring' : ' • ${g.inviteCode}'}',
        style: TextStyle(fontSize: 11, color: colors.textMuted),
      ),
      trailing: bal == 0
          ? Text(
              'Settled',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.textMuted,
              ),
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  bal > 0 ? 'OWED' : 'OWE',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: bal > 0 ? AppPalette.emerald600 : AppPalette.amber600,
                  ),
                ),
                Text(
                  formatCents(bal.abs(), currency: g.currency),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: bal > 0 ? AppPalette.emerald600 : AppPalette.amber600,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildGroupCard(GroupSummary g, AppColors colors) {
    final isCircle = g.isCircle;
    final bal = g.myNetCents;

    return InkWell(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => GroupDetailScreen(groupId: g.id)),
        );
      },
      borderRadius: BorderRadius.circular(24),
      child: Container(
        width: 194,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: isCircle ? colors.violetBorder : colors.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GroupAvatar(
                  groupId: g.id,
                  name: g.name,
                  isCircle: isCircle,
                  avatarBytes: g.avatarBytes,
                  size: 44,
                  radius: 14,
                  emojiSize: 20,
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
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: colors.card, width: 1.5),
                            ),
                            child: UserAvatar(
                              userId: g.members[i].id,
                              name: g.members[i].name,
                              avatarBytes: g.members[i].avatarBytes,
                              size: 22,
                              radius: 11,
                              fontSize: 9,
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
                if (isCircle || g.isFamilyTrip)
                  Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: isCircle ? colors.violetBg : colors.emeraldBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      isCircle ? 'Circle' : 'Family Trip',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: isCircle ? colors.violetText : colors.emeraldText,
                      ),
                    ),
                  ),
                Text(
                  g.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                Text(
                  '${g.memberCount} members${g.recurringCount > 0 ? ' • ${g.recurringCount} recurring' : ' • ${g.inviteCode}'}',
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.only(top: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: colors.divider)),
              ),
              child: bal == 0
                  ? Row(
                      children: [
                        Icon(Icons.check_circle_outline_rounded,
                            size: 14, color: colors.textMuted),
                        const SizedBox(width: 4),
                        Text(
                          'Settled up',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.textMuted,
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
                            color: bal > 0 ? AppPalette.emerald600 : AppPalette.amber600,
                          ),
                        ),
                        Text(
                          formatCents(bal.abs(), currency: g.currency),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: bal > 0 ? AppPalette.emerald600 : AppPalette.amber600,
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

  // ---- TAB 1: FRIENDS & BALANCES ----
  Widget _buildFriendsTab(
    List<GroupSummary> groups,
    OverallSummary? summary,
    AppUser? user,
  ) {
    final friends = (summary?.friendBalances ?? [])
        .where((f) => f.name.toLowerCase().contains(_searchQuery.toLowerCase()))
        .toList();
    final colors = AppColors.of(context);

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 110),
          children: [
            Text(
              'Friends & Balances',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Track individual balances and settle up in one tap',
              style: TextStyle(fontSize: 12, color: colors.textMuted),
            ),
            const SizedBox(height: 16),
            TextField(
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: InputDecoration(
                hintText: 'Search friends by name...',
                hintStyle: TextStyle(color: colors.textMuted, fontSize: 14),
                prefixIcon: Icon(Icons.search_rounded, color: colors.textMuted),
                filled: true,
                fillColor: colors.card,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(color: colors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(color: colors.border),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.border),
              ),
              child: friends.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        _searchQuery.isNotEmpty
                            ? 'No friends matching "$_searchQuery"'
                            : 'Invite friends to a group to track balances together.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: colors.textMuted),
                      ),
                    )
                  : Column(
                      children: [
                        for (var i = 0; i < friends.length; i++) ...[
                          if (i > 0) Divider(height: 1, color: colors.divider),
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
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          UserAvatar(
            userId: friend.userId,
            name: friend.name,
            avatarBytes: friend.avatarBytes,
            size: 44,
            radius: 14,
            fontSize: 13,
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
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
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
                        ? colors.textMuted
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
                color: colors.pillBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Even',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                ),
              ),
            )
          else if (owesYou)
            Row(
              children: [
                TextButton(
                  onPressed: () => _sendFriendReminder(friend, user),
                  style: TextButton.styleFrom(
                    backgroundColor: colors.pillBg,
                    foregroundColor: colors.textSecondary,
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
                    backgroundColor: colors.emeraldBg,
                    foregroundColor: colors.emeraldText,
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

  // ---- TAB 2: ACTIVITY (GROUPED) ----
  Widget _buildActivityTab(
    AsyncValue<OverallSummary?> summaryAsync,
    List<GroupSummary> groups,
  ) {
    final archivedIds = groups.where((g) => g.isArchived).map((g) => g.id).toSet();
    final colors = AppColors.of(context);
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 110),
          children: [
            Text(
              'Activity Feed',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Grouped by trip & group history',
              style: TextStyle(fontSize: 12, color: colors.textMuted),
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
                final raw = (summary?.recentActivity ?? [])
                    .where((item) => !archivedIds.contains(item.groupId))
                    .toList();
                final filtered = raw.where((item) {
                  if (_activityFilter == 'lent') return item.impactType == 'lent';
                  if (_activityFilter == 'borrowed') return item.impactType == 'borrowed';
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return _buildActivityListCard(const []);
                }

                // Group items by groupId preserving latest-activity group order
                final grouped = <String, List<ActivityItem>>{};
                for (final item in filtered) {
                  grouped.putIfAbsent(item.groupId, () => []).add(item);
                }

                return Column(
                  children: [
                    for (final entry in grouped.entries) ...[
                      _buildGroupedActivityCard(entry.key, entry.value, colors),
                      const SizedBox(height: 14),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupedActivityCard(
    String groupId,
    List<ActivityItem> items,
    AppColors colors,
  ) {
    final groupName = items.first.groupName;
    final emoji = groupEmojiFor(groupName, groupId);
    final collapsed = _collapsedActivityGroups.contains(groupId);

    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () {
              setState(() {
                if (collapsed) {
                  _collapsedActivityGroups.remove(groupId);
                } else {
                  _collapsedActivityGroups.add(groupId);
                }
              });
            },
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: colors.pillBg,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    alignment: Alignment.center,
                    child: Text(emoji, style: const TextStyle(fontSize: 18)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          groupName,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          '${items.length} ${items.length == 1 ? 'activity' : 'activities'}',
                          style: TextStyle(fontSize: 11, color: colors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => GroupDetailScreen(groupId: groupId)),
                      );
                    },
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppPalette.emerald600,
                    ),
                    child: const Text('Open', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                  Icon(
                    collapsed ? Icons.expand_more_rounded : Icons.expand_less_rounded,
                    color: colors.textMuted,
                  ),
                ],
              ),
            ),
          ),
          if (!collapsed) ...[
            Divider(height: 1, color: colors.divider),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) Divider(height: 1, color: colors.divider),
              _buildActivityItemTile(items[i], colors, showGroupBadge: false),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildActivityListCard(List<ActivityItem> items) {
    final colors = AppColors.of(context);
    if (items.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: colors.border),
        ),
        child: Text(
          'No matching activity yet.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: colors.textMuted),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.divider),
            _buildActivityItemTile(items[i], colors, showGroupBadge: true),
          ],
        ],
      ),
    );
  }

  Widget _buildActivityItemTile(
    ActivityItem item,
    AppColors colors, {
    required bool showGroupBadge,
  }) {
    final cat = categoryVisualFor(item.category);
    return InkWell(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => GroupDetailScreen(groupId: item.groupId)),
        );
      },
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
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${item.subtitle} ${formatCents(item.amountCents, currency: item.currency)} • ${formatRelativeDate(item.createdAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.textMuted),
                  ),
                  if (showGroupBadge) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: colors.pillBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${groupEmojiFor(item.groupName, item.groupId)} ${item.groupName}',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            _buildActivityImpact(item, colors),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityImpact(ActivityItem item, AppColors colors) {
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
              style: TextStyle(fontSize: 11, color: colors.textMuted),
            ),
            Text(
              formatCents(item.impactCents, currency: item.currency),
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: colors.textPrimary),
            ),
          ],
        );
      default:
        return Text(
          'not involved',
          style: TextStyle(fontSize: 11, color: colors.textMuted),
        );
    }
  }

  // ---- TAB 3: ACCOUNT ----
  Widget _buildAccountTab(
    AppUser? user,
    OverallSummary? summary,
  ) {
    final colors = AppColors.of(context);
    final themeMode = ref.watch(themeModeProvider);
    final spendStats = summary?.groupSpendStats ?? const <GroupSpendStat>[];
    final primaryCurrency = spendStats.isNotEmpty ? spendStats.first.currency : 'INR';

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 110),
          children: [
            Text(
              'Account',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                children: [
                  UserAvatar(
                    userId: user?.id ?? 'u',
                    name: user?.name ?? 'XP',
                    avatarBytes: user?.avatarBytes,
                    size: 58,
                    radius: 18,
                    fontSize: 18,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.name ?? '',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          user?.email ?? '',
                          style: TextStyle(fontSize: 12, color: colors.textMuted),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: colors.emeraldBg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            (user?.upiId != null && user!.upiId!.isNotEmpty)
                                ? 'UPI: ${user.upiId}'
                                : 'Add Primary UPI ID in Edit',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: colors.emeraldText,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: colors.pillBg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            (user?.whatsappPhone != null && user!.whatsappPhone!.isNotEmpty)
                                ? 'WhatsApp: ${user.whatsappPhone}'
                                : 'Add WhatsApp Number in Edit',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (user != null)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (user.upiId != null && user.upiId!.isNotEmpty)
                          IconButton(
                            onPressed: () => showUpiQrDialog(
                              context: context,
                              upiId: user.upiId!,
                              name: user.name,
                              subtitle: 'Share this QR with friends to receive split payments',
                            ),
                            tooltip: 'Show My Pay QR',
                            icon: Icon(Icons.qr_code_2_rounded, size: 22, color: colors.emeraldText),
                          ),
                        IconButton(
                          onPressed: () => _openEditProfileSheet(user),
                          tooltip: 'Edit Profile',
                          icon: Icon(Icons.edit_rounded, size: 20, color: colors.textSecondary),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Individual Spend Summary (replaces Owed/Owe cards)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TOTAL EXPENSES YOU SPENT ON',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatCents(summary?.totalMySpentCents ?? 0, currency: primaryCurrency),
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Your individual share across ${spendStats.length} ${spendStats.length == 1 ? 'group' : 'groups'} • Paid upfront: ${formatCents(summary?.totalMyPaidCents ?? 0, currency: primaryCurrency)}',
                    style: TextStyle(fontSize: 12, color: colors.textMuted),
                  ),
                  if (spendStats.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Divider(height: 1, color: colors.divider),
                    const SizedBox(height: 12),
                    Text(
                      'PER-HEAD COST BY TRIP / GROUP',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (var i = 0; i < spendStats.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      Builder(builder: (_) {
                        final st = spendStats[i];
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colors.cardAlt,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: colors.border),
                          ),
                          child: Row(
                            children: [
                              Text(st.isCircle ? '🔄' : groupEmojiFor(st.groupName, st.groupId),
                                  style: const TextStyle(fontSize: 18)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      st.groupName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      st.isCircle
                                          ? 'Circle total ${formatCents(st.totalGroupSpendCents, currency: st.currency)} • ${st.memberCount} members'
                                          : 'Trip total ${formatCents(st.totalGroupSpendCents, currency: st.currency)} • Avg ${formatCents(st.avgPerHeadCents, currency: st.currency)}/head (${st.memberCount})',
                                      style: TextStyle(fontSize: 11, color: colors.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    'Your share',
                                    style: TextStyle(fontSize: 10, color: colors.textMuted),
                                  ),
                                  Text(
                                    formatCents(st.myShareCents, currency: st.currency),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: AppPalette.emerald600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Appearance (Light / Dark / System)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'APPEARANCE',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('System', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.brightness_auto_rounded, size: 16),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text('Light', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.light_mode_rounded, size: 16),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text('Dark', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.dark_mode_rounded, size: 16),
                      ),
                    ],
                    selected: {themeMode},
                    onSelectionChanged: (sel) {
                      if (sel.isNotEmpty) {
                        ref.read(themeModeProvider.notifier).setMode(sel.first);
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            Container(
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                children: [
                  Builder(builder: (_) {
                    final allGroups = ref.watch(groupsProvider).valueOrNull ?? const <GroupSummary>[];
                    final archived = allGroups.where((g) => g.isArchived).toList();
                    return Column(
                      children: [
                        ListTile(
                          onTap: () => _openArchivedTripsSheet(archived),
                          leading: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: colors.emeraldBg,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(Icons.inventory_2_outlined,
                                size: 20, color: colors.emeraldText),
                          ),
                          title: Text(
                            'Archived Trips (${archived.length})',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                          trailing: Icon(Icons.chevron_right_rounded, color: colors.textMuted),
                        ),
                        Divider(height: 1, color: colors.divider),
                      ],
                    );
                  }),
                  ListTile(
                    onTap: () => ref.read(authProvider.notifier).logout(),
                    leading: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: colors.pillBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.logout_rounded, size: 20, color: colors.textSecondary),
                    ),
                    title: Text(
                      'Log Out',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  Divider(height: 1, color: colors.divider),
                  ListTile(
                    onTap: _confirmDeleteAccount,
                    leading: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: colors.dangerBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.delete_forever_rounded, size: 20, color: colors.dangerText),
                    ),
                    title: Text(
                      'Delete Account',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.dangerText,
                      ),
                    ),
                    subtitle: Text(
                      'Remove your profile and login access',
                      style: TextStyle(fontSize: 11, color: colors.textMuted),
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
    final colors = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AppPalette.emerald600 : colors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? AppPalette.emerald600 : colors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : colors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _BottomNavBar extends StatelessWidget {
  final int activeIndex;
  final AppUser? user;
  final bool hasActivityAlert;
  final ValueChanged<int> onSelect;
  final VoidCallback onAddTap;

  const _BottomNavBar({
    required this.activeIndex,
    required this.user,
    required this.hasActivityAlert,
    required this.onSelect,
    required this.onAddTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = colors.isDark;
    final barBg = isDark ? const Color(0xFF1A1D24) : colors.card;
    final barBorder = isDark ? Colors.white.withOpacity(0.10) : colors.border;

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: barBg,
          borderRadius: BorderRadius.circular(36),
          border: Border.all(color: barBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.38 : 0.12),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _NavItem(
              icon: activeIndex == 0 ? Icons.home_rounded : Icons.home_outlined,
              label: 'Home',
              active: activeIndex == 0,
              onTap: () => onSelect(0),
            ),
            _NavItem(
              icon: activeIndex == 1 ? Icons.people_alt_rounded : Icons.people_outline_rounded,
              label: 'Friends',
              active: activeIndex == 1,
              onTap: () => onSelect(1),
            ),
            Tooltip(
              message: 'Add Expense',
              child: InkWell(
                onTap: onAddTap,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  width: 50,
                  height: 44,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppPalette.emerald600, AppPalette.teal500],
                      begin: Alignment.bottomLeft,
                      end: Alignment.topRight,
                    ),
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: AppPalette.emerald600.withOpacity(0.32),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
                ),
              ),
            ),
            _NavItem(
              icon: Icons.show_chart_rounded,
              label: 'Activity',
              active: activeIndex == 2,
              showDot: hasActivityAlert,
              onTap: () => onSelect(2),
            ),
            _NavAvatarItem(
              user: user,
              active: activeIndex == 3,
              onTap: () => onSelect(3),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool showDot;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.active,
    this.showDot = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = colors.isDark;
    final activePillBg =
        isDark ? Colors.white.withOpacity(0.12) : AppPalette.emerald600.withOpacity(0.12);
    final fg = active
        ? (isDark ? Colors.white : AppPalette.emerald600)
        : (isDark ? Colors.white70 : colors.textMuted);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? activePillBg : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(icon, size: 24, color: fg),
            if (showDot)
              Positioned(
                right: -2,
                top: -1,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: Colors.red,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NavAvatarItem extends StatelessWidget {
  final AppUser? user;
  final bool active;
  final VoidCallback onTap;

  const _NavAvatarItem({
    required this.user,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = colors.isDark;
    final activePillBg =
        isDark ? Colors.white.withOpacity(0.12) : AppPalette.emerald600.withOpacity(0.12);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? activePillBg : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Container(
          padding: const EdgeInsets.all(1.5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: active
                  ? (isDark ? Colors.white : AppPalette.emerald600)
                  : Colors.transparent,
              width: 1.8,
            ),
          ),
          child: user == null
              ? Icon(
                  Icons.person_outline_rounded,
                  size: 24,
                  color: isDark ? Colors.white70 : colors.textMuted,
                )
              : UserAvatar(
                  userId: user!.id,
                  name: user!.name,
                  avatarBytes: user!.avatarBytes,
                  size: 24,
                  radius: 12,
                  fontSize: 10,
                ),
        ),
      ),
    );
  }
}
