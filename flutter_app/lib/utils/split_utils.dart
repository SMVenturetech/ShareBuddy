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
