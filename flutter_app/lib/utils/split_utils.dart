import 'package:intl/intl.dart';
import '../models/models.dart';

/// Supported sort keys for the Group -> Expenses list.
enum ExpenseSortField { date, description, type, amount }

/// Returns a sorted copy of [expenses] ordered by [field] and [ascending].
List<ExpenseItem> sortExpenses(
  List<ExpenseItem> expenses, {
  ExpenseSortField field = ExpenseSortField.date,
  bool ascending = false,
}) {
  final copy = List<ExpenseItem>.from(expenses);
  copy.sort((a, b) {
    final aDate = a.expenseDate.isNotEmpty ? a.expenseDate : a.createdAt;
    final bDate = b.expenseDate.isNotEmpty ? b.expenseDate : b.createdAt;
    int cmp;
    switch (field) {
      case ExpenseSortField.description:
        cmp = a.description.trim().toLowerCase().compareTo(
              b.description.trim().toLowerCase(),
            );
        break;
      case ExpenseSortField.type:
        cmp = a.category.trim().toLowerCase().compareTo(
              b.category.trim().toLowerCase(),
            );
        break;
      case ExpenseSortField.amount:
        cmp = a.amountCents.compareTo(b.amountCents);
        break;
      case ExpenseSortField.date:
        cmp = aDate.compareTo(bDate);
        if (cmp == 0) cmp = a.createdAt.compareTo(b.createdAt);
        break;
    }
    if (cmp == 0) {
      cmp = aDate.compareTo(bDate);
    }
    if (cmp == 0) {
      cmp = a.createdAt.compareTo(b.createdAt);
    }
    return ascending ? cmp : -cmp;
  });
  return copy;
}

String currencySymbol(String currency) {
  switch (currency.toUpperCase()) {
    case 'INR':
      return '₹';
    case 'USD':
      return '\$';
    case 'EUR':
      return '€';
    case 'GBP':
      return '£';
    case 'AED':
      return 'AED ';
    default:
      return '$currency ';
  }
}

String formatCents(int cents, {String currency = 'INR', bool signed = false}) {
  final symbol = currencySymbol(currency);
  final absAmount = cents.abs() / 100.0;
  final formatter = NumberFormat('#,##0.00');
  final formatted = '$symbol${formatter.format(absAmount)}';
  if (!signed) return formatted;
  if (cents > 0) return '+$formatted';
  if (cents < 0) return '-$formatted';
  return formatted;
}

/// Distributes [totalCents] equally across [userIds], allocating any
/// remainder cents deterministically to the first participants.
Map<String, int> calculateEqualSplits(int totalCents, List<String> userIds) {
  if (userIds.isEmpty) return {};
  final count = userIds.length;
  final base = totalCents ~/ count;
  var remainder = totalCents % count;
  final result = <String, int>{};
  for (final id in userIds) {
    final extra = remainder > 0 ? 1 : 0;
    if (remainder > 0) remainder--;
    result[id] = base + extra;
  }
  return result;
}

/// Distributes [totalCents] according to [percentagesByUserId] (summing to 100),
/// adjusting any rounding residual onto the last participant with a positive share.
Map<String, int> calculatePercentageSplits(
  int totalCents,
  Map<String, double> percentagesByUserId,
) {
  final result = <String, int>{};
  var allocated = 0;
  String? lastPositiveUser;

  for (final entry in percentagesByUserId.entries) {
    final share = ((totalCents * entry.value) / 100.0).round();
    result[entry.key] = share;
    allocated += share;
    if (entry.value > 0) {
      lastPositiveUser = entry.key;
    }
  }

  final diff = totalCents - allocated;
  if (diff != 0 && lastPositiveUser != null) {
    result[lastPositiveUser] = (result[lastPositiveUser] ?? 0) + diff;
  }
  return result;
}

/// Splits line [items] across each item's `sharedBy` participants and allocates
/// [adjustmentCents] (positive for tax/tip, negative for discount) proportionally
/// to each participant's item subtotal using largest-remainder rounding.
Map<String, int> calculateItemizedSplits(
  List<ExpenseLineItem> items, {
  int adjustmentCents = 0,
}) {
  final subtotalByUser = <String, int>{};
  var itemsSubtotal = 0;

  for (final item in items) {
    if (item.amountCents <= 0) continue;
    final uniqueUsers = <String>[];
    final seen = <String>{};
    for (final uid in item.sharedBy) {
      if (uid.isNotEmpty && seen.add(uid)) {
        uniqueUsers.add(uid);
      }
    }
    if (uniqueUsers.isEmpty) continue;
    itemsSubtotal += item.amountCents;
    final perItem = calculateEqualSplits(item.amountCents, uniqueUsers);
    for (final entry in perItem.entries) {
      subtotalByUser[entry.key] = (subtotalByUser[entry.key] ?? 0) + entry.value;
    }
  }

  final finalByUser = Map<String, int>.from(subtotalByUser);
  if (adjustmentCents != 0 && itemsSubtotal > 0) {
    final entries = subtotalByUser.entries
        .where((e) => e.value > 0)
        .map((e) {
          final exact = (adjustmentCents * e.value) / itemsSubtotal;
          final baseAdj = exact.truncate();
          return (
            userId: e.key,
            sub: e.value,
            adj: baseAdj,
            frac: (exact - baseAdj).abs(),
          );
        })
        .toList();

    var adjSum = 0;
    for (final e in entries) {
      adjSum += e.adj;
    }
    var remaining = adjustmentCents - adjSum;
    final mutableAdj = {for (final e in entries) e.userId: e.adj};
    final subMap = {for (final e in entries) e.userId: e.sub};
    final sorted = List.of(entries)..sort((a, b) => b.frac.compareTo(a.frac));
    final step = remaining > 0 ? 1 : -1;
    var idx = 0;
    var guard = 0;
    while (remaining != 0 && sorted.isNotEmpty && guard < sorted.length * 4) {
      final target = sorted[idx % sorted.length];
      final curTotal = (subMap[target.userId] ?? 0) + (mutableAdj[target.userId] ?? 0);
      if (step > 0 || curTotal > 0) {
        mutableAdj[target.userId] = (mutableAdj[target.userId] ?? 0) + step;
        remaining -= step;
      }
      idx++;
      guard++;
    }

    for (final e in entries) {
      final total = e.sub + (mutableAdj[e.userId] ?? 0);
      finalByUser[e.userId] = total < 0 ? 0 : total;
    }
  }

  finalByUser.removeWhere((_, v) => v <= 0);
  return finalByUser;
}
