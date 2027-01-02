import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/models.dart';
import '../services/offline_queue_service.dart';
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
  bool _expenseListView = false;
  ExpenseSortField _expenseSortBy = ExpenseSortField.date;
  bool _expenseSortAsc = false;

  void _selectExpenseSort(ExpenseSortField field) {
    setState(() {
      if (_expenseSortBy == field) {
        _expenseSortAsc = !_expenseSortAsc;
      } else {
        _expenseSortBy = field;
        _expenseSortAsc =
            field == ExpenseSortField.description || field == ExpenseSortField.type;
      }
    });
  }

  Future<void> _addMemberDialog(GroupDetail detail) async {
    final emailCtrl = TextEditingController();
    final guestNameCtrl = TextEditingController();
    final guestPhoneCtrl = TextEditingController();
    final guestUpiCtrl = TextEditingController();
    bool guestMode = false;
    String? err;
    bool busy = false;

    final existingIds = detail.members.map((m) => m.id).toSet();
    final allGroups = ref.read(groupsProvider).valueOrNull ?? const <GroupSummary>[];
    final knownFriendsMap = <String, AppUser>{};
    for (final g in allGroups) {
      for (final m in g.members) {
        if (!existingIds.contains(m.id) && !m.isGuest && m.email.isNotEmpty) {
          knownFriendsMap.putIfAbsent(m.id, () => m);
        }
      }
    }
    final quickFriends = knownFriendsMap.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(detail.group.isCircle ? 'Add Circle Member' : 'Add Member'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (detail.group.isCircle) ...[
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: false,
                        label: Text('App User', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.person_outline_rounded, size: 16),
                      ),
                      ButtonSegment(
                        value: true,
                        label: Text('Guest Member', style: TextStyle(fontSize: 12)),
                        icon: Icon(Icons.badge_outlined, size: 16),
                      ),
                    ],
                    selected: {guestMode},
                    onSelectionChanged: busy
                        ? null
                        : (sel) {
                            if (sel.isNotEmpty) {
                              setDialogState(() {
                                guestMode = sel.first;
                                err = null;
                              });
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                ],
                if (!guestMode) ...[
                  if (quickFriends.isNotEmpty) ...[
                    const Text(
                      'Quick add from previous groups:',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final friend in quickFriends)
                          ActionChip(
                            avatar: UserAvatar(
                              userId: friend.id,
                              name: friend.name,
                              avatarBytes: friend.avatarBytes,
                              size: 22,
                              radius: 11,
                              fontSize: 9,
                            ),
                            label: Text(friend.name, style: const TextStyle(fontSize: 12)),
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
                                            email: friend.email,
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
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Divider(),
                    const SizedBox(height: 10),
                  ],
                  Text(
                    'Or share invite code ${detail.group.inviteCode} / enter email:',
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
                ] else ...[
                  const Text(
                    'Add someone without an app account. Track their splits and send Pay Info / receipts directly on WhatsApp.',
                    style: TextStyle(fontSize: 12, color: AppPalette.slate500),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: guestNameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Guest Name *',
                      hintText: 'e.g. Arun (Office)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: guestPhoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'WhatsApp Number (Optional)',
                      hintText: '10-digit or +91...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: guestUpiCtrl,
                    decoration: const InputDecoration(
                      labelText: 'UPI ID (Optional)',
                      hintText: 'name@bank',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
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
              onPressed: busy
                  ? null
                  : () async {
                      setDialogState(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        if (guestMode) {
                          await ref.read(apiClientProvider).addGuestMember(
                                groupId: detail.group.id,
                                name: guestNameCtrl.text.trim(),
                                whatsappPhone: guestPhoneCtrl.text.trim(),
                                upiId: guestUpiCtrl.text.trim(),
                              );
                        } else {
                          await ref.read(apiClientProvider).addMemberByEmail(
                                groupId: detail.group.id,
                                email: emailCtrl.text.trim(),
                              );
                        }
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
              child: Text(busy ? 'Adding...' : (guestMode ? 'Add Guest' : 'Add')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmCompleteGroup(GroupDetail detail) async {
    final hasPendingDebts = detail.simplifiedDebts.isNotEmpty;
    final creatorName = detail.group.createdByName ?? 'the group creator';
    bool busy = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Mark Group as Completed?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasPendingDebts) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppPalette.amber50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppPalette.amber200),
                  ),
                  child: const Text(
                    'Warning: Some balances in this group are not settled up yet.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.amber700,
                    ),
                  ),
                ),
              ],
              Text(
                'Once marked Completed:\n'
                '• Expenses, members, and settlements are locked (read-only history).\n'
                '• Any member can mark it completed, but ONLY $creatorName can reopen it later.',
                style: const TextStyle(fontSize: 13, height: 1.45),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setDialogState(() => busy = true);
                      try {
                        await ref.read(apiClientProvider).completeGroup(detail.group.id);
                        ref.invalidate(groupDetailProvider(widget.groupId));
                        ref.invalidate(groupsProvider);
                        ref.invalidate(summaryProvider);
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setDialogState(() => busy = false);
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text(e.toString())),
                          );
                        }
                      }
                    },
              style: FilledButton.styleFrom(backgroundColor: AppPalette.emerald600),
              child: Text(busy ? 'Locking...' : 'Mark Completed'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Group marked as Completed (read-only).')),
      );
    }
  }

  Future<void> _reopenGroup(GroupDetail detail) async {
    try {
      await ref.read(apiClientProvider).reopenGroup(detail.group.id);
      ref.invalidate(groupDetailProvider(widget.groupId));
      ref.invalidate(groupsProvider);
      ref.invalidate(summaryProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Group reopened for editing.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _archiveGroup(GroupDetail detail) async {
    try {
      await ref.read(apiClientProvider).archiveGroup(detail.group.id);
      ref.invalidate(groupDetailProvider(widget.groupId));
      ref.invalidate(groupsProvider);
      ref.invalidate(summaryProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Trip archived. Access anytime from Home / Account.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _unarchiveGroup(GroupDetail detail) async {
    try {
      await ref.read(apiClientProvider).unarchiveGroup(detail.group.id);
      ref.invalidate(groupDetailProvider(widget.groupId));
      ref.invalidate(groupsProvider);
      ref.invalidate(summaryProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Restored to Completed Trips.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _openSetFamilyDialog(GroupDetail detail, AppUser member) async {
    final existingFamilies = detail.members
        .map((m) => m.familyGroup?.trim() ?? '')
        .where((f) => f.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final familyCtrl = TextEditingController(text: member.familyGroup ?? '');
    bool busy = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Link Family • ${member.shortName}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Members in the same family share one pooled settlement balance (no spouse-to-spouse transfers).',
                  style: TextStyle(fontSize: 12, color: AppPalette.slate500),
                ),
                const SizedBox(height: 12),
                if (existingFamilies.isNotEmpty) ...[
                  const Text(
                    'Tap an existing family:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final f in existingFamilies)
                        ActionChip(
                          label: Text(f, style: const TextStyle(fontSize: 12)),
                          onPressed: busy
                              ? null
                              : () => setDialogState(() => familyCtrl.text = f),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: familyCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: 'Family Name',
                    hintText: 'e.g. ${member.shortName} Family',
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            if ((member.familyGroup ?? '').isNotEmpty)
              TextButton(
                onPressed: busy
                    ? null
                    : () async {
                        setDialogState(() => busy = true);
                        try {
                          await ref.read(apiClientProvider).setMemberFamilyGroup(
                                groupId: detail.group.id,
                                userId: member.id,
                                familyGroup: null,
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
                child: const Text('Unlink', style: TextStyle(color: Colors.red)),
              ),
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setDialogState(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        await ref.read(apiClientProvider).setMemberFamilyGroup(
                              groupId: detail.group.id,
                              userId: member.id,
                              familyGroup: familyCtrl.text.trim(),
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
              child: Text(busy ? 'Saving...' : 'Save Family'),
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
    bool autoLaunchUpi = false,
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
      return SettleUpTarget(
        userId: m.id,
        name: m.name,
        netCents: net,
        avatarBytes: m.avatarBytes,
        upiId: m.upiId,
      );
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
      autoLaunchUpi: autoLaunchUpi,
    );

    if (settled == true && mounted) {
      final friendId = targetUserId ?? fromUserId ?? toUserId;
      final friend = friendId == null
          ? null
          : detail.members.where((m) => m.id == friendId).firstOrNull;
      final amtText = suggestedCents != null
          ? formatCents(suggestedCents, currency: detail.group.currency)
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Receipt confirmed & balance settled!'),
          action: friend != null
              ? SnackBarAction(
                  label: 'WhatsApp Receipt',
                  onPressed: () {
                    final msg =
                        'Settled in *${detail.group.name}*${amtText.isNotEmpty ? ' ($amtText)' : ''}. Payment receipt confirmed in XpenseSplit!';
                    _launchWhatsAppMessage(
                      msg,
                      phone: friend.whatsappPhone,
                      fallbackSubject: '${detail.group.name} Settlement Receipt',
                    );
                  },
                )
              : null,
        ),
      );
    }
  }

  Future<void> _sendDebtReminder(
    GroupDetail detail,
    SimplifiedDebt debt,
  ) async {
    try {
      final res = await ref.read(apiClientProvider).sendPaymentReminder(
            groupId: detail.group.id,
            fromUserId: debt.fromUserId,
            toUserId: debt.toUserId,
            amountCents: debt.amountCents,
          );
      ref.invalidate(summaryProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res.emailSent
                  ? 'Reminder sent to ${debt.fromUserName} (App + Email)!'
                  : 'In-app reminder sent to ${debt.fromUserName}!',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _shareReminderToWhatsApp(
    GroupDetail detail,
    SimplifiedDebt debt,
    AppUser? receiver,
    String currency,
  ) async {
    final amt = formatCents(debt.amountCents, currency: currency);
    final upi = receiver?.upiId?.trim() ?? '';
    final payer = detail.members.where((m) => m.id == debt.fromUserId).firstOrNull;
    final lines = [
      'Hi ${debt.fromUserName}, gentle reminder for ${detail.group.name}:',
      'Pending: $amt to ${debt.toUserName}.',
      if (upi.isNotEmpty)
        'Pay via UPI: $upi'
      else
        'Please settle outside and confirm receipt in XpenseSplit.',
    ];
    await _launchWhatsAppMessage(
      lines.join('\n'),
      phone: payer?.whatsappPhone,
      fallbackSubject: '${detail.group.name} Payment Reminder',
    );
  }

  Future<void> _undoSettlement(GroupDetail detail, SettlementItem s, String currency) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Not Received / Undo?'),
        content: Text(
          'Remove ${s.fromUserName} → ${s.toUserName} (${formatCents(s.amountCents, currency: currency)}) settlement and reopen this balance?',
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
            groupId: detail.group.id,
            settlementId: s.id,
          );
      ref.invalidate(groupDetailProvider(detail.group.id));
      ref.invalidate(groupsProvider);
      ref.invalidate(summaryProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Settlement undone and balance reopened.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _quickAddMyUpiDialog(AppUser user, String groupId) async {
    final upiCtrl = TextEditingController(text: user.upiId ?? '');
    String? err;
    bool saving = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Your Primary UPI ID'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Makes it 1-tap easy for circle members to pay you right after expenses are split.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: upiCtrl,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Primary UPI ID',
                  hintText: 'e.g. sanoj@okicici',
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
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final val = upiCtrl.text.trim();
                      if (!RegExp(r'^[a-zA-Z0-9._-]{2,}@[a-zA-Z0-9.-]{2,}$').hasMatch(val)) {
                        setDialogState(
                          () => err = 'Enter a valid UPI ID (e.g. name@okicici).',
                        );
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        await ref.read(authProvider.notifier).updateProfile(
                              name: user.name,
                              upiId: val,
                              updateUpi: true,
                            );
                        ref.invalidate(groupDetailProvider(groupId));
                        ref.invalidate(groupsProvider);
                        ref.invalidate(summaryProvider);
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          err = e.toString();
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save UPI ID'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('UPI ID saved! Circle members can now pay you via UPI.')),
      );
    }
  }

  Future<void> _openEditGroupPhotoSheet(GroupDetail detail) async {
    String? avatarData = detail.group.avatarData;
    Uint8List? previewBytes = detail.group.avatarBytes;
    bool saving = false;
    String? err;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('${detail.group.name} Photo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GroupAvatar(
                groupId: detail.group.id,
                name: detail.group.name,
                isCircle: detail.group.isCircle,
                avatarBytes: previewBytes,
                size: 84,
                radius: 24,
                emojiSize: 36,
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: saving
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
                    icon: const Icon(Icons.photo_library_outlined, size: 17),
                    label: const Text('Choose Photo'),
                  ),
                  if (previewBytes != null) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: saving
                          ? null
                          : () => setDialogState(() {
                                previewBytes = null;
                                avatarData = null;
                              }),
                      child: const Text('Remove', style: TextStyle(color: Colors.red)),
                    ),
                  ],
                ],
              ),
              if (err != null) ...[
                const SizedBox(height: 8),
                Text(err!, style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        await ref.read(apiClientProvider).updateGroup(
                              groupId: detail.group.id,
                              avatarData: avatarData,
                              updateAvatar: true,
                            );
                        ref.invalidate(groupDetailProvider(detail.group.id));
                        ref.invalidate(groupsProvider);
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          err = e.toString();
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save Photo'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Group photo updated!')),
      );
    }
  }

  Future<void> _launchWhatsAppMessage(
    String text, {
    String? phone,
    String? fallbackSubject,
  }) async {
    final digits = formatWhatsAppDigits(phone);
    final path = digits != null
        ? 'https://wa.me/$digits?text=${Uri.encodeComponent(text)}'
        : 'https://wa.me/?text=${Uri.encodeComponent(text)}';
    var launched = false;
    try {
      launched = await launchUrl(Uri.parse(path), mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (!launched) {
      await Share.share(text, subject: fallbackSubject);
    }
  }

  String _buildGroupStatementText(GroupDetail detail, String currency) {
    final totalSpend = detail.expenses.fold<int>(0, (acc, e) => acc + e.amountCents);
    final memberMap = {for (final m in detail.members) m.id: m};
    final lines = <String>[
      '*${detail.group.name} — Statement*',
      'Total Spend: ${formatCents(totalSpend, currency: currency)} (${detail.expenses.length} bills)',
      '',
    ];

    if (detail.expenses.isNotEmpty) {
      lines.add('*Recent Bills:*');
      for (final e in detail.expenses.take(12)) {
        final dateTag = e.expenseDate.isNotEmpty ? '${e.expenseDate} • ' : '';
        final paidLabel = e.isMultiPayer
            ? e.payers
                .map((p) => '${p.userName} ${formatCents(p.paidCents, currency: currency)}')
                .join(' + ')
            : e.paidByName;
        lines.add(
          '• $dateTag${e.description}: ${formatCents(e.amountCents, currency: currency)} (Paid by $paidLabel)',
        );
      }
      if (detail.expenses.length > 12) {
        lines.add('...and ${detail.expenses.length - 12} more bills');
      }
      lines.add('');
    }

    if (detail.simplifiedDebts.isEmpty) {
      lines.add('✅ *Everyone is settled up!*');
    } else {
      lines.add('*Pending Settlements:*');
      for (final d in detail.simplifiedDebts) {
        final recUpi = memberMap[d.toUserId]?.upiId?.trim() ?? '';
        lines.add(
          '• ${d.fromUserName} → ${d.toUserName}: ${formatCents(d.amountCents, currency: currency)}${recUpi.isNotEmpty ? ' (UPI: $recUpi)' : ''}',
        );
      }
    }
    lines.add('');
    lines.add('Sent via XpenseSplit');
    return lines.join('\n');
  }

  Future<void> _openWhatsAppSharePicker(
    GroupDetail detail,
    String text,
    String title,
  ) async {
    final withPhone = detail.members
        .where((m) => formatWhatsAppDigits(m.whatsappPhone) != null)
        .toList();
    if (withPhone.isEmpty) {
      await _launchWhatsAppMessage(text, fallbackSubject: title);
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final colors = AppColors.of(ctx);
        return Container(
          padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).padding.bottom + 20),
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
                      'Send $title via WhatsApp',
                      style: TextStyle(
                        fontSize: 17,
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
              const SizedBox(height: 6),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _launchWhatsAppMessage(text, fallbackSubject: title);
                },
                icon: const Icon(Icons.groups_rounded, size: 18),
                label: const Text('Pick Any Chat / Group in WhatsApp'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppPalette.emerald600,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'OR SEND DIRECTLY TO A MEMBER',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: colors.textMuted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in withPhone)
                    ActionChip(
                      avatar: UserAvatar(
                        userId: m.id,
                        name: m.name,
                        avatarBytes: m.avatarBytes,
                        size: 22,
                        radius: 11,
                        fontSize: 9,
                      ),
                      label: Text('${m.shortName} (${m.whatsappPhone})'),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _launchWhatsAppMessage(
                          text,
                          phone: m.whatsappPhone,
                          fallbackSubject: title,
                        );
                      },
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _shareExpenseToWhatsApp(
    GroupDetail detail,
    ExpenseItem exp,
    String currency,
  ) async {
    final payer = detail.members.where((m) => m.id == exp.paidBy).firstOrNull;
    final splitMap = {for (final s in exp.splits) s.userId: s.shareCents};
    final paidByLine = exp.isMultiPayer
        ? 'Paid by: ${exp.payers.map((p) => '${p.userName} (${formatCents(p.paidCents, currency: currency)})').join(' + ')}'
        : 'Paid by: ${exp.paidByName}${(payer?.upiId ?? '').isNotEmpty ? ' (UPI: ${payer!.upiId})' : ''}';
    final lines = <String>[
      '*${exp.description}* (${formatCents(exp.amountCents, currency: currency)})',
      'Group: ${detail.group.name}',
      paidByLine,
      if (exp.items.isNotEmpty) ...[
        '',
        'Items:',
        ...exp.items.map(
          (it) => '• ${it.name}: ${formatCents(it.amountCents, currency: currency)}',
        ),
        if (exp.adjustmentCents != 0)
          '• ${exp.adjustmentCents > 0 ? 'Tax / Tip' : 'Discount'}: ${exp.adjustmentCents > 0 ? '+' : '-'}${formatCents(exp.adjustmentCents.abs(), currency: currency)}',
      ],
      '',
      'Split breakdown:',
      ...exp.splits.where((s) => s.shareCents > 0).map(
            (s) => '• ${s.userName}: ${formatCents(splitMap[s.userId] ?? s.shareCents, currency: currency)}',
          ),
      '',
      'Open XpenseSplit to settle up via UPI.',
    ];
    await _openWhatsAppSharePicker(detail, lines.join('\n'), exp.description);
  }

  Future<void> _postRecurringBillNow(RecurringBillItem bill) async {
    try {
      await ref.read(apiClientProvider).postRecurringBill(
            groupId: bill.groupId,
            billId: bill.id,
          );
      ref.invalidate(groupDetailProvider(widget.groupId));
      ref.invalidate(groupsProvider);
      ref.invalidate(summaryProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Posted "${bill.description}" for this cycle!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _skipRecurringBillNow(RecurringBillItem bill) async {
    try {
      await ref.read(apiClientProvider).skipRecurringBill(
            groupId: bill.groupId,
            billId: bill.id,
          );
      ref.invalidate(groupDetailProvider(widget.groupId));
      ref.invalidate(groupsProvider);
      ref.invalidate(summaryProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Skipped "${bill.description}" until next cycle.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _stopRecurringBillNow(RecurringBillItem bill) async {
    try {
      await ref.read(apiClientProvider).deleteRecurringBill(
            groupId: bill.groupId,
            billId: bill.id,
          );
      ref.invalidate(groupDetailProvider(widget.groupId));
      ref.invalidate(groupsProvider);
      ref.invalidate(summaryProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Stopped recurring schedule for "${bill.description}".')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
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
    final colors = AppColors.of(context);

    return detailAsync.when(
      loading: () => Scaffold(
        backgroundColor: colors.bg,
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => Scaffold(
        backgroundColor: colors.bg,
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
        final isCircle = detail.group.isCircle;
        final accentColor = isCircle ? AppPalette.violet600 : AppPalette.emerald600;
        final gradient = isCircle
            ? const [AppPalette.violet700, AppPalette.indigo600]
            : groupGradientFor(detail.group.id);
        final isCompleted = detail.group.isCompleted;
        final isCreator = currentUser?.id == detail.group.createdBy;
        final myNet = detail.balances
            .firstWhere(
              (b) => b.userId == currentUser?.id,
              orElse: () => const MemberBalance(userId: '', name: '', email: '', netCents: 0),
            )
            .netCents;

        return Scaffold(
          backgroundColor: colors.bg,
          floatingActionButton: isCompleted
              ? null
              : FloatingActionButton(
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
                                lockGroup: true,
                              ),
                            ),
                          );
                        },
                  backgroundColor: accentColor,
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
                              if (!isCompleted) ...[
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
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          GestureDetector(
                            onTap: isCompleted ? null : () => _openEditGroupPhotoSheet(detail),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                GroupAvatar(
                                  groupId: detail.group.id,
                                  name: detail.group.name,
                                  isCircle: isCircle,
                                  avatarBytes: detail.group.avatarBytes,
                                  size: 56,
                                  radius: 18,
                                  emojiSize: 28,
                                  translucentFallback: true,
                                ),
                                if (!isCompleted)
                                  Positioned(
                                    right: -4,
                                    bottom: -4,
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withOpacity(0.18),
                                            blurRadius: 4,
                                          ),
                                        ],
                                      ),
                                      child: Icon(
                                        Icons.camera_alt_rounded,
                                        size: 12,
                                        color: accentColor,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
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
                            if (!isCompleted)
                              FilledButton(
                                onPressed: (currentUser == null || detail.simplifiedDebts.isEmpty)
                                    ? null
                                    : () => _openSettleSheet(
                                          detail,
                                          currentUser.id,
                                        ),
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: AppPalette.slate900,
                                  disabledBackgroundColor: Colors.white.withOpacity(0.28),
                                  disabledForegroundColor: Colors.white.withOpacity(0.75),
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                ),
                                child: const Text(
                                  'Settle Up',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              )
                            else
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.24),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'Completed',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                if (isCompleted)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.amberBg,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: colors.amberBorder),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.lock_outline_rounded, size: 20, color: colors.amberText),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              detail.group.isArchived
                                  ? 'Archived (read-only history). Only ${detail.group.createdByName ?? 'the creator'} can reopen this group.'
                                  : 'Completed (read-only history). Only ${detail.group.createdByName ?? 'the creator'} can reopen this group.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.amberText,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () => detail.group.isArchived
                                ? _unarchiveGroup(detail)
                                : _archiveGroup(detail),
                            style: TextButton.styleFrom(
                              backgroundColor: colors.card,
                              foregroundColor: colors.textPrimary,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                            ),
                            child: Text(
                              detail.group.isArchived ? 'Unarchive' : 'Archive',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (isCreator) ...[
                            const SizedBox(width: 6),
                            TextButton(
                              onPressed: () => _reopenGroup(detail),
                              style: TextButton.styleFrom(
                                backgroundColor: colors.card,
                                foregroundColor: colors.textPrimary,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                minimumSize: Size.zero,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                              ),
                              child: const Text('Reopen',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                else if (!isCircle && detail.expenses.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: detail.simplifiedDebts.isEmpty ? colors.emeraldBg : colors.card,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color:
                              detail.simplifiedDebts.isEmpty ? colors.emeraldBorder : colors.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            detail.simplifiedDebts.isEmpty
                                ? Icons.verified_rounded
                                : Icons.archive_outlined,
                            size: 18,
                            color: detail.simplifiedDebts.isEmpty
                                ? colors.emeraldText
                                : colors.textSecondary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              detail.simplifiedDebts.isEmpty
                                  ? 'All settled up! Ready to mark this group as Completed?'
                                  : 'Trip finished? Archive it as Completed when ready.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: detail.simplifiedDebts.isEmpty
                                    ? colors.emeraldText
                                    : colors.textSecondary,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => _confirmCompleteGroup(detail),
                            style: TextButton.styleFrom(
                              backgroundColor: AppPalette.emerald600,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                              minimumSize: Size.zero,
                              shape:
                                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            child: const Text('Mark Completed',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ),
                  ),

                if (detail.group.isCircle &&
                    !isCompleted &&
                    currentUser != null &&
                    (currentUser.upiId == null || currentUser.upiId!.trim().isEmpty))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: colors.violetBg,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: colors.violetBorder),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.qr_code_2_rounded, size: 20, color: colors.violetText),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Add your UPI ID so circle members can pay you in 1 tap right after expenses are split.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.violetText,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () => _quickAddMyUpiDialog(currentUser, detail.group.id),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppPalette.violet600,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text(
                              'Add UPI ID',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Sub-navigation Pills
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: colors.pillBg,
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
    final pendingItems =
        ref.watch(pendingExpensesProvider(detail.group.id)).valueOrNull ??
            const <QueuedExpenseMutation>[];
    final memberNameMap = {for (final m in detail.members) m.id: m.name};
    final sortedExpenses = sortExpenses(
      detail.expenses,
      field: _expenseSortBy,
      ascending: _expenseSortAsc,
    );
    final groupedByMonth = <String, List<ExpenseItem>>{};
    for (final exp in sortedExpenses) {
      final month = formatMonthLabel(exp.expenseDate.isNotEmpty ? exp.expenseDate : exp.createdAt);
      groupedByMonth.putIfAbsent(month, () => []).add(exp);
    }
    final colors = AppColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pendingItems.isNotEmpty) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.amberBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: colors.amberBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.cloud_upload_outlined, size: 18, color: colors.amberText),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'PENDING OFFLINE SYNC (${pendingItems.length})',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: colors.amberText,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        final res = await syncOfflineQueueAndRefresh(ref);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                res.synced > 0
                                    ? 'Synced ${res.synced} expense${res.synced == 1 ? '' : 's'}!'
                                    : 'Still offline — queued safely.',
                              ),
                            ),
                          );
                        }
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: colors.amberText,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('Sync Now',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                for (final q in pendingItems) ...[
                  Builder(builder: (_) {
                    final item = q.toPendingExpenseItem(memberNameMap);
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${item.description} • Paid by ${item.paidByName}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            formatCents(item.amountCents, currency: currency),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.amberText,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ],
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total group spending',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colors.textMuted,
                ),
              ),
              Text(
                formatCents(totalSpendCents, currency: currency),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (detail.expenses.isNotEmpty) ...[
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final opt in const [
                        (field: ExpenseSortField.date, label: 'Date'),
                        (field: ExpenseSortField.description, label: 'Description'),
                        (field: ExpenseSortField.type, label: 'Type'),
                        (field: ExpenseSortField.amount, label: 'Amount'),
                      ]) ...[
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InkWell(
                            onTap: () => _selectExpenseSort(opt.field),
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: _expenseSortBy == opt.field
                                    ? (detail.group.isCircle
                                        ? colors.violetBg
                                        : colors.emeraldBg)
                                    : colors.card,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: _expenseSortBy == opt.field
                                      ? (detail.group.isCircle
                                          ? colors.violetBorder
                                          : colors.emeraldBorder)
                                      : colors.border,
                                ),
                              ),
                              child: Text(
                                _expenseSortBy == opt.field
                                    ? '${opt.label} ${_expenseSortAsc ? '↑' : '↓'}'
                                    : opt.label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: _expenseSortBy == opt.field
                                      ? (detail.group.isCircle
                                          ? colors.violetText
                                          : colors.emeraldText)
                                      : colors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: colors.pillBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ExpenseViewIconBtn(
                      icon: Icons.view_agenda_outlined,
                      tooltip: 'Grouped by Month',
                      active: !_expenseListView,
                      onTap: () => setState(() => _expenseListView = false),
                    ),
                    _ExpenseViewIconBtn(
                      icon: Icons.table_rows_outlined,
                      tooltip: 'Compact List View',
                      active: _expenseListView,
                      onTap: () => setState(() => _expenseListView = true),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        if (!detail.group.isCompleted && detail.recurringBills.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'RECURRING SCHEDULES (${detail.recurringBills.length})',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: colors.textMuted,
              ),
            ),
          ),
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: detail.group.isCircle ? colors.violetBorder : colors.border,
              ),
            ),
            child: Column(
              children: [
                for (var i = 0; i < detail.recurringBills.length; i++) ...[
                  if (i > 0) Divider(height: 18, color: colors.divider),
                  Builder(
                    builder: (_) {
                      final bill = detail.recurringBills[i];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            bill.description,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: colors.textPrimary,
                                            ),
                                          ),
                                        ),
                                        if (bill.isDue) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: colors.amberBg,
                                              borderRadius: BorderRadius.circular(999),
                                              border: Border.all(color: colors.amberBorder),
                                            ),
                                            child: Text(
                                              'DUE',
                                              style: TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.w800,
                                                color: colors.amberText,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${formatCents(bill.amountCents, currency: currency)} • ${bill.scheduleLabel} • Next: ${bill.nextDueDate}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: bill.isDue ? colors.amberText : colors.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              FilledButton(
                                onPressed: () => _postRecurringBillNow(bill),
                                style: FilledButton.styleFrom(
                                  backgroundColor: detail.group.isCircle
                                      ? AppPalette.violet600
                                      : AppPalette.emerald600,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  minimumSize: Size.zero,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                child: const Text('Post',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                              ),
                              OutlinedButton(
                                onPressed: () async {
                                  final posted = await Navigator.of(context).push<bool>(
                                    MaterialPageRoute(
                                      builder: (_) => AddExpenseScreen(
                                        groups: [detail.group],
                                        initialGroupId: detail.group.id,
                                        currentUserId: currentUserId ?? detail.members.first.id,
                                        preloadedDetail: detail,
                                        lockGroup: true,
                                        prefillRecurringBill: bill,
                                      ),
                                    ),
                                  );
                                  if (posted == true && mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('Updated bill posted!')),
                                    );
                                  }
                                },
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  minimumSize: Size.zero,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                child: const Text('Edit & Post',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                              ),
                              TextButton(
                                onPressed: () => _skipRecurringBillNow(bill),
                                style: TextButton.styleFrom(
                                  foregroundColor: colors.textSecondary,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                  minimumSize: Size.zero,
                                ),
                                child: const Text('Skip', style: TextStyle(fontSize: 11)),
                              ),
                              TextButton(
                                onPressed: () => _stopRecurringBillNow(bill),
                                style: TextButton.styleFrom(
                                  foregroundColor: colors.dangerText,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                  minimumSize: Size.zero,
                                ),
                                child: const Text('Stop', style: TextStyle(fontSize: 11)),
                              ),
                            ],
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
        if (detail.expenses.isEmpty && detail.settlements.isEmpty && pendingItems.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              children: [
                Icon(Icons.receipt_long_rounded, size: 42, color: colors.textMuted),
                const SizedBox(height: 10),
                Text(
                  'No expenses yet',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  detail.group.isCompleted
                      ? 'No expenses were recorded in this group.'
                      : 'Tap the + button below to add the first bill.',
                  style: TextStyle(fontSize: 12, color: colors.textMuted),
                ),
              ],
            ),
          ),
        if (_expenseListView && sortedExpenses.isNotEmpty)
          _buildExpenseLedgerList(detail, sortedExpenses, currentUserId, currency)
        else
          for (final entry in groupedByMonth.entries) ...[
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                entry.key.toUpperCase(),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: colors.textMuted,
                ),
              ),
            ),
            Container(
              margin: const EdgeInsets.only(bottom: 18),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < entry.value.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: colors.divider),
                    _buildExpenseRow(detail, entry.value[i], currentUserId, currency),
                  ],
                ],
              ),
            ),
          ],
        if (detail.settlements.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'SETTLEMENT HISTORY',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: colors.textMuted,
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              children: [
                for (var i = 0; i < detail.settlements.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: colors.divider),
                  _buildSettlementRow(detail, detail.settlements[i], currentUserId, currency),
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
    if (detail.group.isCircle) {
      return '${includedIds.length} included';
    }
    final excluded = detail.members.where((m) => !includedIds.contains(m.id)).toList();
    final methodLabel = exp.splitType == 'items'
        ? 'Itemized'
        : (exp.splitType == 'exact'
            ? 'Exact'
            : (exp.splitType == 'percentage' ? 'Percentage' : 'Equally'));
    if (exp.splitType == 'items' && exp.items.isNotEmpty) {
      return 'Itemized (${exp.items.length} items • ${includedIds.length}/$totalMembers)';
    }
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
    final payerMap = {for (final p in exp.payers) p.userId: p.paidCents};
    final memberNameMap = {for (final m in detail.members) m.id: m.shortName};
    final includedCount = splitMap.values.where((c) => c > 0).length;
    final splitTypeLabel = exp.splitType == 'items'
        ? 'Itemized Split'
        : (exp.splitType == 'exact'
            ? 'Exact Amounts'
            : (exp.splitType == 'percentage' ? 'Percentages' : 'Equal Split'));
    final isCompleted = detail.group.isCompleted;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final colors = AppColors.of(ctx);
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.of(ctx).padding.bottom + 20),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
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
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: colors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${cat.label} • ${exp.expenseDate.isNotEmpty ? exp.expenseDate : formatRelativeDate(exp.createdAt)}',
                            style: TextStyle(fontSize: 12, color: colors.textMuted),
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
                    color: colors.cardAlt,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: colors.border),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              exp.isMultiPayer
                                  ? 'PAID BY ${exp.payers.length} PEOPLE'
                                  : 'PAID BY ${exp.paidByName.toUpperCase()}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.7,
                                color: colors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              formatCents(exp.amountCents, currency: currency),
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: colors.textPrimary,
                              ),
                            ),
                            if (exp.isMultiPayer) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  for (final p in exp.payers)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: colors.card,
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(color: colors.border),
                                      ),
                                      child: Text(
                                        '${p.userId == currentUserId ? 'You' : (memberNameMap[p.userId] ?? p.userName)}: ${formatCents(p.paidCents, currency: currency)}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: colors.emeraldBg,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: colors.emeraldBorder),
                        ),
                        child: Text(
                          '$splitTypeLabel ($includedCount/${detail.members.length})',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: colors.emeraldText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (exp.items.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'ITEMS (${exp.items.length})',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: colors.border),
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < exp.items.length; i++) ...[
                          if (i > 0) Divider(height: 1, color: colors.divider),
                          Builder(builder: (_) {
                            final item = exp.items[i];
                            final sharedLabel = item.sharedBy.length == detail.members.length
                                ? 'Everyone'
                                : item.sharedBy
                                    .map((uid) => uid == currentUserId
                                        ? 'You'
                                        : (memberNameMap[uid] ?? 'Member'))
                                    .join(', ');
                            return Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.name,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: colors.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          sharedLabel,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: colors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    formatCents(item.amountCents, currency: currency),
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                        if (exp.adjustmentCents != 0) ...[
                          Divider(height: 1, color: colors.divider),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  exp.adjustmentCents > 0
                                      ? 'Tax / Tip (proportional)'
                                      : 'Discount (proportional)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textSecondary,
                                  ),
                                ),
                                Text(
                                  '${exp.adjustmentCents > 0 ? '+' : '-'}${formatCents(exp.adjustmentCents.abs(), currency: currency)}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: exp.adjustmentCents > 0
                                        ? colors.textPrimary
                                        : AppPalette.emerald600,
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
                const SizedBox(height: 16),
                Text(
                  detail.group.isCircle
                      ? 'INVOLVED ($includedCount INCLUDED)'
                      : 'SPLIT BREAKDOWN',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Builder(
                  builder: (_) {
                    final displayMembers = detail.group.isCircle
                        ? detail.members.where((m) => (splitMap[m.id] ?? 0) > 0).toList()
                        : detail.members;
                    return Container(
                      decoration: BoxDecoration(
                        color: colors.card,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: colors.border),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < displayMembers.length; i++) ...[
                            if (i > 0) Divider(height: 1, color: colors.divider),
                            Builder(
                              builder: (_) {
                                final member = displayMembers[i];
                                final share = splitMap[member.id] ?? 0;
                                final paidByMember = exp.isMultiPayer
                                    ? (payerMap[member.id] ?? 0)
                                    : (member.id == exp.paidBy ? exp.amountCents : 0);
                                final isExcluded = share <= 0;
                                final isPayer = paidByMember > 0;
                                return Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                  child: Row(
                                    children: [
                                      UserAvatar(
                                        userId: member.id,
                                        name: member.name,
                                        avatarBytes: isExcluded ? null : member.avatarBytes,
                                        size: 34,
                                        radius: 11,
                                        fontSize: 11,
                                        fallbackBg: isExcluded ? colors.pillBg : null,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                member.id == currentUserId
                                                    ? '${member.name} (You)'
                                                    : member.name,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: isExcluded
                                                      ? colors.textMuted
                                                      : colors.textPrimary,
                                                ),
                                              ),
                                            ),
                                            if (isPayer) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 7, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: detail.group.isCircle
                                                      ? colors.violetBg
                                                      : colors.emeraldBg,
                                                  borderRadius: BorderRadius.circular(999),
                                                ),
                                                child: Text(
                                                  exp.isMultiPayer
                                                      ? 'Paid ${formatCents(paidByMember, currency: currency)}'
                                                      : 'Payer',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: detail.group.isCircle
                                                        ? colors.violetText
                                                        : colors.emeraldText,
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
                                            color: colors.pillBg,
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            'Excluded',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: colors.textMuted,
                                            ),
                                          ),
                                        )
                                      else
                                        Text(
                                          formatCents(share, currency: currency),
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: colors.textPrimary,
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
                    );
                  },
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () => _shareExpenseToWhatsApp(detail, exp, currency),
                  icon: const Icon(Icons.share_rounded, size: 17),
                  label: const Text('Share Split on WhatsApp'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppPalette.emerald600,
                    side: BorderSide(color: colors.emeraldBorder),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                if (!isCompleted) ...[
                  const SizedBox(height: 12),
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
                            foregroundColor: colors.dangerText,
                            side: BorderSide(color: colors.dangerBorder),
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
                                  lockGroup: true,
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
                            backgroundColor: detail.group.isCircle
                                ? AppPalette.violet600
                                : AppPalette.emerald600,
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
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildExpenseLedgerList(
    GroupDetail detail,
    List<ExpenseItem> expenses,
    String? currentUserId,
    String currency,
  ) {
    final colors = AppColors.of(context);
    final activeTextColor =
        detail.group.isCircle ? colors.violetText : colors.emeraldText;

    Widget headerCell(
      String title,
      ExpenseSortField field, {
      TextAlign align = TextAlign.left,
    }) {
      final isActive = _expenseSortBy == field;
      final label = isActive ? '$title ${_expenseSortAsc ? '↑' : '↓'}' : title;
      return InkWell(
        onTap: () => _selectExpenseSort(field),
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            label,
            textAlign: align,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: isActive ? activeTextColor : colors.textMuted,
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colors.cardAlt,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 56,
                  child: headerCell('DATE', ExpenseSortField.date),
                ),
                Expanded(
                  flex: 3,
                  child: headerCell('DESCRIPTION', ExpenseSortField.description),
                ),
                SizedBox(
                  width: 78,
                  child: headerCell('TYPE', ExpenseSortField.type),
                ),
                SizedBox(
                  width: 74,
                  child: headerCell('AMOUNT', ExpenseSortField.amount, align: TextAlign.right),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.divider),
          for (var i = 0; i < expenses.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.divider),
            Builder(builder: (_) {
              final exp = expenses[i];
              final cat = categoryVisualFor(exp.category);
              final myShare = exp.splits
                  .where((s) => s.userId == currentUserId)
                  .fold<int>(0, (a, b) => a + b.shareCents);
              final net = exp.paidCentsFor(currentUserId) - myShare;
              final dateStr = formatExpenseRelativeTime(exp.expenseDate, exp.createdAt);
              return InkWell(
                onTap: () => _openExpenseDetailSheet(detail, exp, currentUserId, currency),
                onLongPress:
                    detail.group.isCompleted ? null : () => _deleteExpense(detail, exp),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 56,
                        child: Text(
                          dateStr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: colors.textMuted),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              exp.description,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary,
                              ),
                            ),
                            Text(
                              exp.paidByName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10, color: colors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 78,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: cat.bg,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: cat.border),
                            ),
                            child: Text(
                              cat.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: cat.fg,
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 74,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              formatCents(exp.amountCents, currency: currency),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: colors.textPrimary,
                              ),
                            ),
                            if (net != 0)
                              Text(
                                net > 0
                                    ? '+${formatCents(net, currency: currency)}'
                                    : '-${formatCents(net.abs(), currency: currency)}',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: net > 0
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
            }),
          ],
        ],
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
    final netForExpense = exp.paidCentsFor(currentUserId) - myShare;
    final splitSummary = _splitSummaryText(detail, exp);
    final colors = AppColors.of(context);

    return InkWell(
      onTap: () => _openExpenseDetailSheet(detail, exp, currentUserId, currency),
      onLongPress: detail.group.isCompleted ? null : () => _deleteExpense(detail, exp),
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
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${exp.paidByName} paid ${formatCents(exp.amountCents, currency: currency)} • ${formatExpenseRelativeTime(exp.expenseDate, exp.createdAt)}',
                    style: TextStyle(fontSize: 12, color: colors.textMuted),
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
                            ? AppPalette.amber600
                            : colors.textMuted,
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
                        : (netForExpense < 0 ? AppPalette.amber600 : colors.textMuted),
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

  Widget _buildSettlementRow(
    GroupDetail detail,
    SettlementItem s,
    String? currentUserId,
    String currency,
  ) {
    final colors = AppColors.of(context);
    final canUndo = !detail.group.isCompleted &&
        currentUserId != null &&
        (currentUserId == s.toUserId ||
            currentUserId == s.createdBy ||
            currentUserId == detail.group.createdBy);
    final methodLabel = s.method == 'upi'
        ? 'UPI'
        : s.method == 'outside'
            ? 'Outside'
            : null;
    final subtitleParts = <String>[
      if (s.note.isNotEmpty) s.note else formatRelativeDate(s.createdAt),
      if (s.receiptRef != null && s.receiptRef!.isNotEmpty) 'Ref: ${s.receiptRef}',
    ];

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: colors.emeraldBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.emeraldBorder),
            ),
            child: Icon(
              s.method == 'upi'
                  ? Icons.account_balance_wallet_rounded
                  : Icons.credit_card_rounded,
              size: 20,
              color: AppPalette.emerald600,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${s.fromUserName} paid ${s.toUserName}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (methodLabel != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: s.method == 'upi' ? colors.emeraldBg : colors.pillBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          methodLabel,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: s.method == 'upi' ? colors.emeraldText : colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  subtitleParts.join(' • '),
                  style: TextStyle(fontSize: 12, color: colors.textMuted),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatCents(s.amountCents, currency: currency),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppPalette.emerald600,
                ),
              ),
              if (canUndo)
                GestureDetector(
                  onTap: () => _undoSettlement(detail, s, currency),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      currentUserId == s.toUserId ? 'Not received?' : 'Undo',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colors.dangerText,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBalancesTab(GroupDetail detail, String? currentUserId, String currency) {
    final colors = AppColors.of(context);
    final memberMap = {for (final m in detail.members) m.id: m};
    final isCompleted = detail.group.isCompleted;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Suggested settlements (simplified)',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colors.textMuted),
              ),
              TextButton.icon(
                onPressed: () => _openWhatsAppSharePicker(
                  detail,
                  _buildGroupStatementText(detail, currency),
                  '${detail.group.name} Statement',
                ),
                icon: const Icon(Icons.chat_rounded, size: 14),
                label: const Text(
                  'WhatsApp Statement',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: colors.emeraldText,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                ),
              ),
            ],
          ),
        ),
        if (detail.simplifiedDebts.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: AppPalette.emerald600),
                const SizedBox(width: 10),
                Text(
                  'Everyone in this group is all settled up!',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: colors.textPrimary,
                  ),
                ),
              ],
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
                for (var i = 0; i < detail.simplifiedDebts.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: colors.divider),
                  Builder(builder: (_) {
                    final d = detail.simplifiedDebts[i];
                    final receiver = memberMap[d.toUserId];
                    final hasReceiverUpi = (receiver?.upiId ?? '').trim().isNotEmpty;
                    final isPayer = currentUserId == d.fromUserId;
                    final isReceiver = currentUserId == d.toUserId;
                    final involvesMe = isPayer || isReceiver;
                    final targetId = isPayer ? d.toUserId : d.fromUserId;

                    return Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              UserAvatar(
                                userId: d.fromUserId,
                                name: d.fromUserName,
                                avatarBytes: memberMap[d.fromUserId]?.avatarBytes,
                                size: 40,
                                radius: 14,
                                fontSize: 12,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${d.fromUserName} owes ${d.toUserName}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                    if (d.fromFamilyName != null || d.toFamilyName != null)
                                      Text(
                                        'Family: ${d.fromFamilyName ?? d.fromUserName} -> ${d.toFamilyName ?? d.toUserName}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: colors.emeraldText,
                                        ),
                                      ),
                                    Text(
                                      formatCents(d.amountCents, currency: currency),
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppPalette.amber600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      hasReceiverUpi
                                          ? 'UPI ready: ${receiver!.upiId}'
                                          : 'No UPI ID saved — settle outside & confirm receipt',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: hasReceiverUpi
                                            ? colors.emeraldText
                                            : colors.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (currentUserId != null && !isCompleted) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: WrapAlignment.end,
                              children: [
                                if (isPayer && hasReceiverUpi)
                                  FilledButton.icon(
                                    onPressed: () => _openSettleSheet(
                                      detail,
                                      currentUserId,
                                      targetUserId: d.toUserId,
                                      suggestedCents: d.amountCents,
                                      autoLaunchUpi: true,
                                    ),
                                    icon: const Icon(Icons.account_balance_wallet_rounded, size: 15),
                                    label: const Text(
                                      'Pay via UPI',
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                    ),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: AppPalette.emerald600,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                      minimumSize: Size.zero,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(11),
                                      ),
                                    ),
                                  ),
                                if (!isPayer) ...[
                                  if (memberMap[d.fromUserId]?.isGuest != true)
                                    OutlinedButton.icon(
                                      onPressed: () => _sendDebtReminder(detail, d),
                                      icon: const Icon(Icons.notifications_active_outlined, size: 14),
                                      label: const Text(
                                        'Remind',
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: colors.textSecondary,
                                        side: BorderSide(color: colors.border),
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                        minimumSize: Size.zero,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(11),
                                        ),
                                      ),
                                    ),
                                  OutlinedButton(
                                    onPressed: () =>
                                        _shareReminderToWhatsApp(detail, d, receiver, currency),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: colors.emeraldText,
                                      side: BorderSide(color: colors.emeraldBorder),
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                      minimumSize: Size.zero,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(11),
                                      ),
                                    ),
                                    child: Text(
                                      memberMap[d.fromUserId]?.isGuest == true
                                          ? 'WhatsApp Pay Info'
                                          : 'WhatsApp',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ],
                                TextButton(
                                  onPressed: () => _openSettleSheet(
                                    detail,
                                    currentUserId,
                                    targetUserId: involvesMe ? targetId : null,
                                    fromUserId: involvesMe ? null : d.fromUserId,
                                    toUserId: involvesMe ? null : d.toUserId,
                                    suggestedCents: d.amountCents,
                                  ),
                                  style: TextButton.styleFrom(
                                    backgroundColor: colors.emeraldBg,
                                    foregroundColor: colors.emeraldText,
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                    minimumSize: Size.zero,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                  ),
                                  child: Text(
                                    isPayer && !hasReceiverUpi
                                        ? 'Settle Outside'
                                        : 'Confirm Receipt',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        const SizedBox(height: 18),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'Member net balances',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colors.textMuted),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            children: [
              for (var i = 0; i < detail.balances.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.divider),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          UserAvatar(
                            userId: detail.balances[i].userId,
                            name: detail.balances[i].name,
                            avatarBytes: memberMap[detail.balances[i].userId]?.avatarBytes,
                            size: 36,
                            radius: 12,
                            fontSize: 11,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            detail.balances[i].name,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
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
                                  : colors.textMuted),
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
    final colors = AppColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Spending by category',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colors.textMuted),
              ),
              Text(
                formatCents(totalSpend, currency: currency),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: colors.textPrimary),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: colors.border),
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
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            Text(
                              '$pct%',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colors.textMuted,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              formatCents(entry.value, currency: currency),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: colors.textPrimary,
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
                            backgroundColor: colors.pillBg,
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
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.emeraldBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.emeraldBorder),
          ),
          child: Row(
            children: [
              Icon(Icons.vpn_key_rounded, color: colors.emeraldText),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Invite Code: ${detail.group.inviteCode}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      'Friends can join this group using this code.',
                      style: TextStyle(fontSize: 12, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(Icons.copy_rounded, color: colors.emeraldText),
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
        if (detail.group.isFamilyTrip) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.emeraldBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.emeraldBorder),
            ),
            child: Row(
              children: [
                Icon(Icons.family_restroom_rounded, color: colors.emeraldText),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Family Trip Mode: Tap "Link Family" on spouses/partners to pool their expenses and settle family-to-family.',
                    style: TextStyle(fontSize: 12, color: colors.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ],
        Container(
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            children: [
              for (var i = 0; i < detail.members.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.divider),
                Builder(builder: (_) {
                  final member = detail.members[i];
                  final hasUpi = member.upiId != null && member.upiId!.isNotEmpty;
                  final hasWa = member.whatsappPhone != null && member.whatsappPhone!.isNotEmpty;
                  final identityLabel = member.isGuest ? 'Guest member' : member.email;
                  return ListTile(
                    leading: UserAvatar(
                      userId: member.id,
                      name: member.name,
                      avatarBytes: member.avatarBytes,
                      size: 40,
                      radius: 14,
                      fontSize: 12,
                    ),
                    title: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      children: [
                        Text(
                          member.id == detail.group.createdBy
                              ? '${member.name} (Creator)'
                              : member.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: colors.textPrimary,
                          ),
                        ),
                        if (member.isGuest)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: colors.violetBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Guest',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: colors.violetText,
                              ),
                            ),
                          ),
                      ],
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hasUpi
                              ? '$identityLabel • UPI: ${member.upiId}'
                              : '$identityLabel • No UPI ID yet',
                          style: TextStyle(fontSize: 12, color: colors.textMuted),
                        ),
                        if (hasWa)
                          Text(
                            'WhatsApp: ${member.whatsappPhone}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: colors.emeraldText,
                            ),
                          ),
                        if (detail.group.isFamilyTrip) ...[
                          const SizedBox(height: 4),
                          GestureDetector(
                            onTap: detail.group.isCompleted
                                ? null
                                : () => _openSetFamilyDialog(detail, member),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: (member.familyGroup ?? '').isNotEmpty
                                    ? colors.emeraldBg
                                    : colors.pillBg,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: (member.familyGroup ?? '').isNotEmpty
                                      ? colors.emeraldBorder
                                      : colors.border,
                                ),
                              ),
                              child: Text(
                                (member.familyGroup ?? '').isNotEmpty
                                    ? 'Family: ${member.familyGroup}${detail.group.isCompleted ? '' : ' • Edit'}'
                                    : (detail.group.isCompleted
                                        ? 'Individual'
                                        : '+ Link Family'),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: (member.familyGroup ?? '').isNotEmpty
                                      ? colors.emeraldText
                                      : colors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (member.isGuest)
                          IconButton(
                            tooltip: 'Send WhatsApp Pay Info',
                            icon: Icon(Icons.share_outlined, color: colors.emeraldText, size: 20),
                            onPressed: () {
                              final guestDebt = detail.simplifiedDebts
                                  .where((d) => d.fromUserId == member.id)
                                  .firstOrNull;
                              if (guestDebt != null) {
                                _shareReminderToWhatsApp(
                                  detail,
                                  guestDebt,
                                  detail.members
                                      .where((m) => m.id == guestDebt.toUserId)
                                      .firstOrNull,
                                  detail.group.currency,
                                );
                              } else {
                                _launchWhatsAppMessage(
                                  'Hi ${member.name}, here is your update for ${detail.group.name} on XpenseSplit!',
                                  phone: member.whatsappPhone,
                                  fallbackSubject: detail.group.name,
                                );
                              }
                            },
                          ),
                        if (hasUpi)
                          IconButton(
                            tooltip: 'Show Pay QR',
                            icon: Icon(Icons.qr_code_2_rounded, color: colors.emeraldText),
                            onPressed: () => showUpiQrDialog(
                              context: context,
                              upiId: member.upiId!,
                              name: member.name,
                              currency: detail.group.currency,
                            ),
                          ),
                      ],
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ExpenseViewIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

  const _ExpenseViewIconBtn({
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: active ? colors.card : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(
            icon,
            size: 16,
            color: active ? colors.textPrimary : colors.textMuted,
          ),
        ),
      ),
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
              color: active ? colors.textPrimary : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
