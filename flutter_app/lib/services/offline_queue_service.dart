import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import 'api_client.dart';

class QueuedExpenseMutation {
  final String localId;
  final String clientMutationId;
  final String groupId;
  final String groupName;
  final String description;
  final int amountCents;
  final String paidBy;
  final String paidByName;
  final List<Map<String, dynamic>>? payers;
  final String splitType;
  final int adjustmentCents;
  final List<Map<String, dynamic>>? items;
  final String category;
  final String expenseDate;
  final List<Map<String, dynamic>> splits;
  final Map<String, dynamic>? recurring;
  final String createdAt;

  const QueuedExpenseMutation({
    required this.localId,
    required this.clientMutationId,
    required this.groupId,
    required this.groupName,
    required this.description,
    required this.amountCents,
    required this.paidBy,
    required this.paidByName,
    this.payers,
    required this.splitType,
    this.adjustmentCents = 0,
    this.items,
    required this.category,
    required this.expenseDate,
    required this.splits,
    this.recurring,
    required this.createdAt,
  });

  factory QueuedExpenseMutation.fromJson(Map<String, dynamic> json) {
    return QueuedExpenseMutation(
      localId: json['localId'] as String,
      clientMutationId: json['clientMutationId'] as String,
      groupId: json['groupId'] as String,
      groupName: (json['groupName'] as String?) ?? 'Trip',
      description: json['description'] as String,
      amountCents: (json['amountCents'] as num).toInt(),
      paidBy: json['paidBy'] as String,
      paidByName: (json['paidByName'] as String?) ?? 'Member',
      payers: (json['payers'] as List<dynamic>?)
          ?.map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      splitType: (json['splitType'] as String?) ?? 'equal',
      adjustmentCents: (json['adjustmentCents'] as num?)?.toInt() ?? 0,
      items: (json['items'] as List<dynamic>?)
          ?.map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      category: (json['category'] as String?) ?? 'Other',
      expenseDate: (json['expenseDate'] as String?) ?? '',
      splits: (json['splits'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      recurring: json['recurring'] is Map
          ? Map<String, dynamic>.from(json['recurring'] as Map)
          : null,
      createdAt: (json['createdAt'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'localId': localId,
        'clientMutationId': clientMutationId,
        'groupId': groupId,
        'groupName': groupName,
        'description': description,
        'amountCents': amountCents,
        'paidBy': paidBy,
        'paidByName': paidByName,
        if (payers != null) 'payers': payers,
        'splitType': splitType,
        if (adjustmentCents != 0) 'adjustmentCents': adjustmentCents,
        if (items != null) 'items': items,
        'category': category,
        'expenseDate': expenseDate,
        'splits': splits,
        if (recurring != null) 'recurring': recurring,
        'createdAt': createdAt,
      };

  ExpenseItem toPendingExpenseItem(Map<String, String> memberNames) {
    return ExpenseItem(
      id: 'pending_$localId',
      groupId: groupId,
      description: description,
      amountCents: amountCents,
      paidBy: paidBy,
      paidByName: paidByName,
      payers: (payers ?? [])
          .map(
            (p) => ExpensePayerItem(
              userId: (p['userId'] as String?) ?? '',
              userName: memberNames[p['userId']] ?? 'Member',
              paidCents: (p['paidCents'] as num?)?.toInt() ?? 0,
            ),
          )
          .toList(),
      splitType: splitType,
      adjustmentCents: adjustmentCents,
      items: (items ?? [])
          .map((it) => ExpenseLineItem.fromJson(it))
          .toList(),
      category: category,
      expenseDate: expenseDate,
      createdAt: createdAt,
      isPendingSync: true,
      localQueueId: localId,
      splits: splits
          .map(
            (s) => ExpenseSplitItem(
              userId: (s['userId'] as String?) ?? '',
              userName: memberNames[s['userId']] ?? 'Member',
              shareCents: (s['shareCents'] as num?)?.toInt() ?? 0,
            ),
          )
          .toList(),
    );
  }
}

class OfflineQueueService {
  static const _queueKey = 'xpense_offline_expense_queue_v1';
  static const _groupsCacheKey = 'xpense_cache_groups_v1';
  static const _summaryCacheKey = 'xpense_cache_summary_v1';
  static const _groupDetailPrefix = 'xpense_cache_group_';

  Future<List<QueuedExpenseMutation>> getQueue() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_queueKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => QueuedExpenseMutation.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveQueue(List<QueuedExpenseMutation> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _queueKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> enqueueExpense(QueuedExpenseMutation item) async {
    final items = await getQueue();
    items.add(item);
    await _saveQueue(items);
  }

  Future<void> removeQueuedExpense(String localId) async {
    final items = await getQueue();
    items.removeWhere((e) => e.localId == localId);
    await _saveQueue(items);
  }

  Future<({int synced, int failed})> flushQueue(ApiClient api) async {
    final items = await getQueue();
    if (items.isEmpty) return (synced: 0, failed: 0);

    final remaining = <QueuedExpenseMutation>[];
    var synced = 0;
    var failed = 0;

    for (final item in items) {
      try {
        await api.createExpense(
          groupId: item.groupId,
          description: item.description,
          amountCents: item.amountCents,
          paidBy: item.paidBy,
          payers: item.payers,
          splitType: item.splitType,
          adjustmentCents: item.adjustmentCents,
          items: item.items,
          category: item.category,
          expenseDate: item.expenseDate,
          splits: item.splits,
          recurring: item.recurring,
          clientMutationId: item.clientMutationId,
        );
        synced++;
      } on ApiException catch (e) {
        // Drop invalid/locked mutations cleanly so they don't loop forever
        if (e.statusCode >= 400 && e.statusCode < 500 && e.statusCode != 408 && e.statusCode != 429) {
          failed++;
        } else {
          remaining.add(item);
          failed++;
        }
      } catch (_) {
        remaining.add(item);
        failed++;
      }
    }

    await _saveQueue(remaining);
    return (synced: synced, failed: failed);
  }

  Future<void> cacheGroupsJson(Map<String, dynamic> rawJson) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_groupsCacheKey, jsonEncode(rawJson));
  }

  Future<List<GroupSummary>?> readCachedGroups() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_groupsCacheKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final list = map['groups'] as List<dynamic>? ?? [];
      return list
          .map((e) => GroupSummary.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> cacheSummaryJson(Map<String, dynamic> rawJson) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_summaryCacheKey, jsonEncode(rawJson));
  }

  Future<OverallSummary?> readCachedSummary() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_summaryCacheKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return OverallSummary.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> cacheGroupDetailJson(String groupId, Map<String, dynamic> rawJson) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_groupDetailPrefix$groupId', jsonEncode(rawJson));
  }

  Future<GroupDetail?> readCachedGroupDetail(String groupId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_groupDetailPrefix$groupId');
    if (raw == null || raw.isEmpty) return null;
    try {
      return GroupDetail.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearAllCaches() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_queueKey);
    await prefs.remove(_groupsCacheKey);
    await prefs.remove(_summaryCacheKey);
    for (final k in prefs.getKeys()) {
      if (k.startsWith(_groupDetailPrefix)) {
        await prefs.remove(k);
      }
    }
  }
}
