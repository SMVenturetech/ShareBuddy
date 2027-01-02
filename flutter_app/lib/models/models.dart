import 'dart:convert';
import 'dart:typed_data';

Uint8List? decodeAvatarBytes(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final cleaned = raw.contains(',') ? raw.split(',').last : raw;
    return base64Decode(cleaned);
  } catch (_) {
    return null;
  }
}

class AppUser {
  final String id;
  final String name;
  final String email;
  final String? avatarData;
  final String? upiId;
  final String? whatsappPhone;
  final bool isGuest;
  final String? familyGroup;
  final Uint8List? avatarBytes;

  AppUser({
    required this.id,
    required this.name,
    required this.email,
    this.avatarData,
    this.upiId,
    this.whatsappPhone,
    this.isGuest = false,
    this.familyGroup,
  }) : avatarBytes = decodeAvatarBytes(avatarData);

  String get shortName {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'User';
    return trimmed.split(RegExp(r'\s+')).first;
  }

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: json['id'] as String,
      name: json['name'] as String,
      email: (json['email'] as String?) ?? '',
      avatarData: json['avatarData'] as String?,
      upiId: json['upiId'] as String?,
      whatsappPhone: json['whatsappPhone'] as String?,
      isGuest: json['isGuest'] == true || json['isGuest'] == 1,
      familyGroup: json['familyGroup'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        if (avatarData != null) 'avatarData': avatarData,
        if (upiId != null) 'upiId': upiId,
        if (whatsappPhone != null) 'whatsappPhone': whatsappPhone,
        if (isGuest) 'isGuest': true,
        if (familyGroup != null) 'familyGroup': familyGroup,
      };
}

class GroupSummary {
  final String id;
  final String name;
  final String currency;
  final String inviteCode;
  final String createdBy;
  final String? createdByName;
  final String groupType; // 'trip' | 'circle'
  final String tripMode; // 'friends' | 'family'
  final String status;
  final String? completedAt;
  final String? completedBy;
  final String? completedByName;
  final bool archived;
  final String? archivedAt;
  final String? avatarData;
  final Uint8List? avatarBytes;
  final String createdAt;
  final int memberCount;
  final int recurringCount;
  final int myNetCents;
  final int totalGroupSpendCents;
  final int myShareCents;
  final int myPaidCents;
  final List<AppUser> members;

  GroupSummary({
    required this.id,
    required this.name,
    required this.currency,
    required this.inviteCode,
    required this.createdBy,
    this.createdByName,
    this.groupType = 'trip',
    this.tripMode = 'friends',
    this.status = 'active',
    this.completedAt,
    this.completedBy,
    this.completedByName,
    this.archived = false,
    this.archivedAt,
    this.avatarData,
    required this.createdAt,
    required this.memberCount,
    this.recurringCount = 0,
    required this.myNetCents,
    this.totalGroupSpendCents = 0,
    this.myShareCents = 0,
    this.myPaidCents = 0,
    this.members = const [],
  }) : avatarBytes = decodeAvatarBytes(avatarData);

  bool get isCompleted => status == 'completed';
  bool get isCircle => groupType == 'circle';
  bool get isFamilyTrip => !isCircle && tripMode == 'family';
  bool get isArchived => archived;

  factory GroupSummary.fromJson(Map<String, dynamic> json) {
    final rawMembers = (json['members'] as List<dynamic>? ?? []);
    return GroupSummary(
      id: json['id'] as String,
      name: json['name'] as String,
      currency: (json['currency'] as String?) ?? 'INR',
      inviteCode: (json['inviteCode'] as String?) ?? '',
      createdBy: (json['createdBy'] as String?) ?? '',
      createdByName: json['createdByName'] as String?,
      groupType: (json['groupType'] as String?) ?? 'trip',
      tripMode: (json['tripMode'] as String?) ?? 'friends',
      status: (json['status'] as String?) ?? 'active',
      completedAt: json['completedAt'] as String?,
      completedBy: json['completedBy'] as String?,
      completedByName: json['completedByName'] as String?,
      archived: json['archived'] == true || json['archived'] == 1,
      archivedAt: json['archivedAt'] as String?,
      avatarData: json['avatarData'] as String?,
      createdAt: (json['createdAt'] as String?) ?? '',
      memberCount: (json['memberCount'] as num?)?.toInt() ?? 1,
      recurringCount: (json['recurringCount'] as num?)?.toInt() ?? 0,
      myNetCents: (json['myNetCents'] as num?)?.toInt() ?? 0,
      totalGroupSpendCents: (json['totalGroupSpendCents'] as num?)?.toInt() ?? 0,
      myShareCents: (json['myShareCents'] as num?)?.toInt() ?? 0,
      myPaidCents: (json['myPaidCents'] as num?)?.toInt() ?? 0,
      members: rawMembers
          .map((e) => AppUser.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class ExpenseSplitItem {
  final String userId;
  final String userName;
  final int shareCents;

  const ExpenseSplitItem({
    required this.userId,
    required this.userName,
    required this.shareCents,
  });

  factory ExpenseSplitItem.fromJson(Map<String, dynamic> json) {
    return ExpenseSplitItem(
      userId: json['userId'] as String,
      userName: (json['userName'] as String?) ?? 'Member',
      shareCents: (json['shareCents'] as num).toInt(),
    );
  }
}

class ExpensePayerItem {
  final String userId;
  final String userName;
  final int paidCents;

  const ExpensePayerItem({
    required this.userId,
    required this.userName,
    required this.paidCents,
  });

  factory ExpensePayerItem.fromJson(Map<String, dynamic> json) {
    return ExpensePayerItem(
      userId: json['userId'] as String,
      userName: (json['userName'] as String?) ?? 'Member',
      paidCents: (json['paidCents'] as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'userName': userName,
        'paidCents': paidCents,
      };
}

class ExpenseLineItem {
  final String name;
  final int amountCents;
  final List<String> sharedBy;

  const ExpenseLineItem({
    required this.name,
    required this.amountCents,
    required this.sharedBy,
  });

  factory ExpenseLineItem.fromJson(Map<String, dynamic> json) {
    return ExpenseLineItem(
      name: (json['name'] as String?) ?? 'Item',
      amountCents: (json['amountCents'] as num).toInt(),
      sharedBy: (json['sharedBy'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'amountCents': amountCents,
        'sharedBy': sharedBy,
      };
}

class ExpenseItem {
  final String id;
  final String groupId;
  final String description;
  final int amountCents;
  final String paidBy;
  final String paidByName;
  final List<ExpensePayerItem> payers;
  final String splitType;
  final int adjustmentCents;
  final List<ExpenseLineItem> items;
  final String category;
  final String expenseDate;
  final String createdAt;
  final bool isPendingSync;
  final String? localQueueId;
  final List<ExpenseSplitItem> splits;

  const ExpenseItem({
    required this.id,
    required this.groupId,
    required this.description,
    required this.amountCents,
    required this.paidBy,
    required this.paidByName,
    this.payers = const [],
    required this.splitType,
    this.adjustmentCents = 0,
    this.items = const [],
    required this.category,
    required this.expenseDate,
    required this.createdAt,
    this.isPendingSync = false,
    this.localQueueId,
    required this.splits,
  });

  bool get isMultiPayer => payers.length > 1;
  bool get isItemized => splitType == 'items' || items.isNotEmpty;

  int paidCentsFor(String? userId) {
    if (userId == null || userId.isEmpty) return 0;
    if (payers.isNotEmpty) {
      var sum = 0;
      for (final p in payers) {
        if (p.userId == userId) sum += p.paidCents;
      }
      return sum;
    }
    return paidBy == userId ? amountCents : 0;
  }

  factory ExpenseItem.fromJson(Map<String, dynamic> json) {
    final rawSplits = (json['splits'] as List<dynamic>? ?? []);
    final rawPayers = (json['payers'] as List<dynamic>? ?? []);
    final rawItems = (json['items'] as List<dynamic>? ?? []);
    return ExpenseItem(
      id: json['id'] as String,
      groupId: json['groupId'] as String,
      description: json['description'] as String,
      amountCents: (json['amountCents'] as num).toInt(),
      paidBy: json['paidBy'] as String,
      paidByName: (json['paidByName'] as String?) ?? 'Unknown',
      payers: rawPayers
          .map((e) => ExpensePayerItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      splitType: (json['splitType'] as String?) ?? 'equal',
      adjustmentCents: (json['adjustmentCents'] as num?)?.toInt() ?? 0,
      items: rawItems
          .map((e) => ExpenseLineItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      category: (json['category'] as String?) ?? 'Other',
      expenseDate: (json['expenseDate'] as String?) ?? '',
      createdAt: (json['createdAt'] as String?) ?? '',
      splits: rawSplits
          .map((e) => ExpenseSplitItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class SettlementItem {
  final String id;
  final String groupId;
  final String fromUserId;
  final String fromUserName;
  final String toUserId;
  final String toUserName;
  final int amountCents;
  final String method;
  final String? receiptRef;
  final String note;
  final String createdBy;
  final String createdAt;

  const SettlementItem({
    required this.id,
    required this.groupId,
    required this.fromUserId,
    required this.fromUserName,
    required this.toUserId,
    required this.toUserName,
    required this.amountCents,
    this.method = 'manual',
    this.receiptRef,
    required this.note,
    this.createdBy = '',
    required this.createdAt,
  });

  factory SettlementItem.fromJson(Map<String, dynamic> json) {
    return SettlementItem(
      id: json['id'] as String,
      groupId: json['groupId'] as String,
      fromUserId: json['fromUserId'] as String,
      fromUserName: (json['fromUserName'] as String?) ?? 'Unknown',
      toUserId: json['toUserId'] as String,
      toUserName: (json['toUserName'] as String?) ?? 'Unknown',
      amountCents: (json['amountCents'] as num).toInt(),
      method: (json['method'] as String?) ?? 'manual',
      receiptRef: json['receiptRef'] as String?,
      note: (json['note'] as String?) ?? '',
      createdBy: (json['createdBy'] as String?) ?? '',
      createdAt: (json['createdAt'] as String?) ?? '',
    );
  }
}

class PaymentReminderItem {
  final String id;
  final String groupId;
  final String groupName;
  final String currency;
  final String fromUserId;
  final String fromUserName;
  final String toUserId;
  final String toUserName;
  final String? toUpiId;
  final String? settlementId;
  final String kind; // 'due_reminder' | 'settlement_confirm' | 'upi_nudge'
  final int amountCents;
  final String message;
  final String channel;
  final String createdAt;

  const PaymentReminderItem({
    required this.id,
    required this.groupId,
    required this.groupName,
    required this.currency,
    required this.fromUserId,
    required this.fromUserName,
    required this.toUserId,
    required this.toUserName,
    this.toUpiId,
    this.settlementId,
    required this.kind,
    required this.amountCents,
    required this.message,
    required this.channel,
    required this.createdAt,
  });

  factory PaymentReminderItem.fromJson(Map<String, dynamic> json) {
    return PaymentReminderItem(
      id: json['id'] as String,
      groupId: json['groupId'] as String,
      groupName: (json['groupName'] as String?) ?? '',
      currency: (json['currency'] as String?) ?? 'INR',
      fromUserId: (json['fromUserId'] as String?) ?? '',
      fromUserName: (json['fromUserName'] as String?) ?? 'Member',
      toUserId: (json['toUserId'] as String?) ?? '',
      toUserName: (json['toUserName'] as String?) ?? 'Member',
      toUpiId: json['toUpiId'] as String?,
      settlementId: json['settlementId'] as String?,
      kind: (json['kind'] as String?) ?? 'due_reminder',
      amountCents: (json['amountCents'] as num?)?.toInt() ?? 0,
      message: (json['message'] as String?) ?? '',
      channel: (json['channel'] as String?) ?? 'manual',
      createdAt: (json['createdAt'] as String?) ?? '',
    );
  }
}

class MemberBalance {
  final String userId;
  final String name;
  final String email;
  final int netCents;

  const MemberBalance({
    required this.userId,
    required this.name,
    required this.email,
    required this.netCents,
  });

  factory MemberBalance.fromJson(Map<String, dynamic> json) {
    return MemberBalance(
      userId: json['userId'] as String,
      name: json['name'] as String,
      email: (json['email'] as String?) ?? '',
      netCents: (json['netCents'] as num).toInt(),
    );
  }
}

class SimplifiedDebt {
  final String fromUserId;
  final String fromUserName;
  final String toUserId;
  final String toUserName;
  final int amountCents;
  final String? fromFamilyName;
  final String? toFamilyName;

  const SimplifiedDebt({
    required this.fromUserId,
    required this.fromUserName,
    required this.toUserId,
    required this.toUserName,
    required this.amountCents,
    this.fromFamilyName,
    this.toFamilyName,
  });

  factory SimplifiedDebt.fromJson(Map<String, dynamic> json) {
    return SimplifiedDebt(
      fromUserId: json['fromUserId'] as String,
      fromUserName: json['fromUserName'] as String,
      toUserId: json['toUserId'] as String,
      toUserName: json['toUserName'] as String,
      amountCents: (json['amountCents'] as num).toInt(),
      fromFamilyName: json['fromFamilyName'] as String?,
      toFamilyName: json['toFamilyName'] as String?,
    );
  }
}

class RecurringBillItem {
  final String id;
  final String groupId;
  final String groupName;
  final String groupType;
  final String currency;
  final String description;
  final int amountCents;
  final String paidBy;
  final String paidByName;
  final String? payerUpiId;
  final String splitType;
  final String category;
  final String frequency;
  final String scheduleRule;
  final String scheduleLabel;
  final String nextDueDate;
  final bool isDue;
  final List<ExpenseSplitItem> splits;

  const RecurringBillItem({
    required this.id,
    required this.groupId,
    required this.groupName,
    this.groupType = 'circle',
    required this.currency,
    required this.description,
    required this.amountCents,
    required this.paidBy,
    required this.paidByName,
    this.payerUpiId,
    required this.splitType,
    required this.category,
    required this.frequency,
    required this.scheduleRule,
    required this.scheduleLabel,
    required this.nextDueDate,
    required this.isDue,
    required this.splits,
  });

  factory RecurringBillItem.fromJson(Map<String, dynamic> json) {
    final rawSplits = (json['splits'] as List<dynamic>? ?? []);
    return RecurringBillItem(
      id: json['id'] as String,
      groupId: json['groupId'] as String,
      groupName: (json['groupName'] as String?) ?? '',
      groupType: (json['groupType'] as String?) ?? 'circle',
      currency: (json['currency'] as String?) ?? 'INR',
      description: json['description'] as String,
      amountCents: (json['amountCents'] as num).toInt(),
      paidBy: json['paidBy'] as String,
      paidByName: (json['paidByName'] as String?) ?? 'Member',
      payerUpiId: json['payerUpiId'] as String?,
      splitType: (json['splitType'] as String?) ?? 'equal',
      category: (json['category'] as String?) ?? 'OTT',
      frequency: (json['frequency'] as String?) ?? 'monthly',
      scheduleRule: (json['scheduleRule'] as String?) ?? 'monthly_day:1',
      scheduleLabel: (json['scheduleLabel'] as String?) ?? 'Monthly',
      nextDueDate: (json['nextDueDate'] as String?) ?? '',
      isDue: json['isDue'] == true,
      splits: rawSplits
          .map((e) => ExpenseSplitItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class GroupDetail {
  final GroupSummary group;
  final List<AppUser> members;
  final List<ExpenseItem> expenses;
  final List<SettlementItem> settlements;
  final List<MemberBalance> balances;
  final List<SimplifiedDebt> simplifiedDebts;
  final List<RecurringBillItem> recurringBills;

  const GroupDetail({
    required this.group,
    required this.members,
    required this.expenses,
    required this.settlements,
    required this.balances,
    required this.simplifiedDebts,
    this.recurringBills = const [],
  });

  factory GroupDetail.fromJson(Map<String, dynamic> json) {
    final groupJson = json['group'] as Map<String, dynamic>;
    final members = (json['members'] as List<dynamic>? ?? [])
        .map((e) => AppUser.fromJson(e as Map<String, dynamic>))
        .toList();
    final expenses = (json['expenses'] as List<dynamic>? ?? [])
        .map((e) => ExpenseItem.fromJson(e as Map<String, dynamic>))
        .toList();
    final settlements = (json['settlements'] as List<dynamic>? ?? [])
        .map((e) => SettlementItem.fromJson(e as Map<String, dynamic>))
        .toList();
    final balances = (json['balances'] as List<dynamic>? ?? [])
        .map((e) => MemberBalance.fromJson(e as Map<String, dynamic>))
        .toList();
    final simplifiedDebts = (json['simplifiedDebts'] as List<dynamic>? ?? [])
        .map((e) => SimplifiedDebt.fromJson(e as Map<String, dynamic>))
        .toList();
    final recurringBills = (json['recurringBills'] as List<dynamic>? ?? [])
        .map((e) => RecurringBillItem.fromJson(e as Map<String, dynamic>))
        .toList();

    return GroupDetail(
      group: GroupSummary.fromJson({
        ...groupJson,
        'memberCount': members.length,
        'myNetCents': 0,
      }),
      members: members,
      expenses: expenses,
      settlements: settlements,
      balances: balances,
      simplifiedDebts: simplifiedDebts,
      recurringBills: recurringBills,
    );
  }
}

class FriendBalance {
  final String userId;
  final String name;
  final String email;
  final String? avatarData;
  final String? upiId;
  final String? whatsappPhone;
  final Uint8List? avatarBytes;
  final int netCents;
  final String currency;
  final String defaultGroupId;

  FriendBalance({
    required this.userId,
    required this.name,
    required this.email,
    this.avatarData,
    this.upiId,
    this.whatsappPhone,
    required this.netCents,
    required this.currency,
    required this.defaultGroupId,
  }) : avatarBytes = decodeAvatarBytes(avatarData);

  String get shortName => name.trim().split(RegExp(r'\s+')).first;

  factory FriendBalance.fromJson(Map<String, dynamic> json) {
    return FriendBalance(
      userId: json['userId'] as String,
      name: json['name'] as String,
      email: (json['email'] as String?) ?? '',
      avatarData: json['avatarData'] as String?,
      upiId: json['upiId'] as String?,
      whatsappPhone: json['whatsappPhone'] as String?,
      netCents: (json['netCents'] as num?)?.toInt() ?? 0,
      currency: (json['currency'] as String?) ?? 'INR',
      defaultGroupId: (json['defaultGroupId'] as String?) ?? '',
    );
  }
}

class GroupSpendStat {
  final String groupId;
  final String groupName;
  final String groupType;
  final String currency;
  final String status;
  final int totalGroupSpendCents;
  final int myShareCents;
  final int myPaidCents;
  final int memberCount;
  final int avgPerHeadCents;

  const GroupSpendStat({
    required this.groupId,
    required this.groupName,
    this.groupType = 'trip',
    required this.currency,
    required this.status,
    required this.totalGroupSpendCents,
    required this.myShareCents,
    required this.myPaidCents,
    required this.memberCount,
    required this.avgPerHeadCents,
  });

  bool get isCircle => groupType == 'circle';

  factory GroupSpendStat.fromJson(Map<String, dynamic> json) {
    return GroupSpendStat(
      groupId: json['groupId'] as String,
      groupName: json['groupName'] as String,
      groupType: (json['groupType'] as String?) ?? 'trip',
      currency: (json['currency'] as String?) ?? 'INR',
      status: (json['status'] as String?) ?? 'active',
      totalGroupSpendCents: (json['totalGroupSpendCents'] as num?)?.toInt() ?? 0,
      myShareCents: (json['myShareCents'] as num?)?.toInt() ?? 0,
      myPaidCents: (json['myPaidCents'] as num?)?.toInt() ?? 0,
      memberCount: (json['memberCount'] as num?)?.toInt() ?? 1,
      avgPerHeadCents: (json['avgPerHeadCents'] as num?)?.toInt() ?? 0,
    );
  }
}

class ActivityItem {
  final String id;
  final String type;
  final String groupId;
  final String groupName;
  final String currency;
  final String category;
  final String title;
  final String subtitle;
  final int amountCents;
  final String impactType;
  final int impactCents;
  final String createdAt;

  const ActivityItem({
    required this.id,
    required this.type,
    required this.groupId,
    required this.groupName,
    required this.currency,
    required this.category,
    required this.title,
    required this.subtitle,
    required this.amountCents,
    required this.impactType,
    required this.impactCents,
    required this.createdAt,
  });

  factory ActivityItem.fromJson(Map<String, dynamic> json) {
    return ActivityItem(
      id: json['id'] as String,
      type: json['type'] as String,
      groupId: json['groupId'] as String,
      groupName: json['groupName'] as String,
      currency: (json['currency'] as String?) ?? 'INR',
      category: (json['category'] as String?) ?? 'Other',
      title: json['title'] as String,
      subtitle: json['subtitle'] as String,
      amountCents: (json['amountCents'] as num).toInt(),
      impactType: (json['impactType'] as String?) ?? 'not_involved',
      impactCents: (json['impactCents'] as num?)?.toInt() ?? 0,
      createdAt: json['createdAt'] as String,
    );
  }
}

class OverallSummary {
  final int totalOwedToYouCents;
  final int totalYouOweCents;
  final int netCents;
  final int totalMySpentCents;
  final int totalMyPaidCents;
  final List<GroupSpendStat> groupSpendStats;
  final List<RecurringBillItem> dueRecurringBills;
  final List<PaymentReminderItem> paymentReminders;
  final List<FriendBalance> friendBalances;
  final List<ActivityItem> recentActivity;

  const OverallSummary({
    required this.totalOwedToYouCents,
    required this.totalYouOweCents,
    required this.netCents,
    this.totalMySpentCents = 0,
    this.totalMyPaidCents = 0,
    this.groupSpendStats = const [],
    this.dueRecurringBills = const [],
    this.paymentReminders = const [],
    required this.friendBalances,
    required this.recentActivity,
  });

  factory OverallSummary.fromJson(Map<String, dynamic> json) {
    final friends = (json['friendBalances'] as List<dynamic>? ?? [])
        .map((e) => FriendBalance.fromJson(e as Map<String, dynamic>))
        .toList();
    final activity = (json['recentActivity'] as List<dynamic>? ?? [])
        .map((e) => ActivityItem.fromJson(e as Map<String, dynamic>))
        .toList();
    final stats = (json['groupSpendStats'] as List<dynamic>? ?? [])
        .map((e) => GroupSpendStat.fromJson(e as Map<String, dynamic>))
        .toList();
    final dueRecurring = (json['dueRecurringBills'] as List<dynamic>? ?? [])
        .map((e) => RecurringBillItem.fromJson(e as Map<String, dynamic>))
        .toList();
    final reminders = (json['paymentReminders'] as List<dynamic>? ?? [])
        .map((e) => PaymentReminderItem.fromJson(e as Map<String, dynamic>))
        .toList();
    return OverallSummary(
      totalOwedToYouCents: (json['totalOwedToYouCents'] as num?)?.toInt() ?? 0,
      totalYouOweCents: (json['totalYouOweCents'] as num?)?.toInt() ?? 0,
      netCents: (json['netCents'] as num?)?.toInt() ?? 0,
      totalMySpentCents: (json['totalMySpentCents'] as num?)?.toInt() ?? 0,
      totalMyPaidCents: (json['totalMyPaidCents'] as num?)?.toInt() ?? 0,
      groupSpendStats: stats,
      dueRecurringBills: dueRecurring,
      paymentReminders: reminders,
      friendBalances: friends,
      recentActivity: activity,
    );
  }
}
