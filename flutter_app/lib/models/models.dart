class AppUser {
  final String id;
  final String name;
  final String email;

  const AppUser({
    required this.id,
    required this.name,
    required this.email,
  });

  String get shortName {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'User';
    return trimmed.split(RegExp(r'\s+')).first;
  }

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: json['id'] as String,
      name: json['name'] as String,
      email: json['email'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
      };
}

class GroupSummary {
  final String id;
  final String name;
  final String currency;
  final String inviteCode;
  final String createdBy;
  final String createdAt;
  final int memberCount;
  final int myNetCents;
  final List<AppUser> members;

  const GroupSummary({
    required this.id,
    required this.name,
    required this.currency,
    required this.inviteCode,
    required this.createdBy,
    required this.createdAt,
    required this.memberCount,
    required this.myNetCents,
    this.members = const [],
  });

  factory GroupSummary.fromJson(Map<String, dynamic> json) {
    final rawMembers = (json['members'] as List<dynamic>? ?? []);
    return GroupSummary(
      id: json['id'] as String,
      name: json['name'] as String,
      currency: (json['currency'] as String?) ?? 'INR',
      inviteCode: (json['inviteCode'] as String?) ?? '',
      createdBy: (json['createdBy'] as String?) ?? '',
      createdAt: (json['createdAt'] as String?) ?? '',
      memberCount: (json['memberCount'] as num?)?.toInt() ?? 1,
      myNetCents: (json['myNetCents'] as num?)?.toInt() ?? 0,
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

class ExpenseItem {
  final String id;
  final String groupId;
  final String description;
  final int amountCents;
  final String paidBy;
  final String paidByName;
  final String splitType;
  final String category;
  final String expenseDate;
  final String createdAt;
  final List<ExpenseSplitItem> splits;

  const ExpenseItem({
    required this.id,
    required this.groupId,
    required this.description,
    required this.amountCents,
    required this.paidBy,
    required this.paidByName,
    required this.splitType,
    required this.category,
    required this.expenseDate,
    required this.createdAt,
    required this.splits,
  });

  factory ExpenseItem.fromJson(Map<String, dynamic> json) {
    final rawSplits = (json['splits'] as List<dynamic>? ?? []);
    return ExpenseItem(
      id: json['id'] as String,
      groupId: json['groupId'] as String,
      description: json['description'] as String,
      amountCents: (json['amountCents'] as num).toInt(),
      paidBy: json['paidBy'] as String,
      paidByName: (json['paidByName'] as String?) ?? 'Unknown',
      splitType: (json['splitType'] as String?) ?? 'equal',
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
  final String note;
  final String createdAt;

  const SettlementItem({
    required this.id,
    required this.groupId,
    required this.fromUserId,
    required this.fromUserName,
    required this.toUserId,
    required this.toUserName,
    required this.amountCents,
    required this.note,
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
      note: (json['note'] as String?) ?? '',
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

  const SimplifiedDebt({
    required this.fromUserId,
    required this.fromUserName,
    required this.toUserId,
    required this.toUserName,
    required this.amountCents,
  });

  factory SimplifiedDebt.fromJson(Map<String, dynamic> json) {
    return SimplifiedDebt(
      fromUserId: json['fromUserId'] as String,
      fromUserName: json['fromUserName'] as String,
      toUserId: json['toUserId'] as String,
      toUserName: json['toUserName'] as String,
      amountCents: (json['amountCents'] as num).toInt(),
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

  const GroupDetail({
    required this.group,
    required this.members,
    required this.expenses,
    required this.settlements,
    required this.balances,
    required this.simplifiedDebts,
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
    );
  }
}

class FriendBalance {
  final String userId;
  final String name;
  final String email;
  final int netCents;
  final String currency;
  final String defaultGroupId;

  const FriendBalance({
    required this.userId,
    required this.name,
    required this.email,
    required this.netCents,
    required this.currency,
    required this.defaultGroupId,
  });

  String get shortName => name.trim().split(RegExp(r'\s+')).first;

  factory FriendBalance.fromJson(Map<String, dynamic> json) {
    return FriendBalance(
      userId: json['userId'] as String,
      name: json['name'] as String,
      email: (json['email'] as String?) ?? '',
      netCents: (json['netCents'] as num?)?.toInt() ?? 0,
      currency: (json['currency'] as String?) ?? 'INR',
      defaultGroupId: (json['defaultGroupId'] as String?) ?? '',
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
  final List<FriendBalance> friendBalances;
  final List<ActivityItem> recentActivity;

  const OverallSummary({
    required this.totalOwedToYouCents,
    required this.totalYouOweCents,
    required this.netCents,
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
    return OverallSummary(
      totalOwedToYouCents: (json['totalOwedToYouCents'] as num?)?.toInt() ?? 0,
      totalYouOweCents: (json['totalYouOweCents'] as num?)?.toInt() ?? 0,
      netCents: (json['netCents'] as num?)?.toInt() ?? 0,
      friendBalances: friends,
      recentActivity: activity,
    );
  }
}
