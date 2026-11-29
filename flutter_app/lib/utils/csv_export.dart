import '../models/models.dart';

String _csvCell(String raw) {
  if (raw.contains(',') || raw.contains('"') || raw.contains('\n') || raw.contains('\r')) {
    return '"${raw.replaceAll('"', '""')}"';
  }
  return raw;
}

String _centsToDecimal(int cents) => (cents / 100.0).toStringAsFixed(2);

/// Generates a Splitwise-compatible CSV summary of group expenses,
/// settlements, and final member net balances.
String buildGroupCsv(GroupDetail detail) {
  final members = detail.members;
  final currency = detail.group.currency;
  final lines = <String>[];

  final header = [
    'Date',
    'Description',
    'Category',
    'Cost',
    'Currency',
    ...members.map((m) => m.name),
  ];
  lines.add(header.map(_csvCell).join(','));

  for (final exp in detail.expenses) {
    final splitMap = {for (final s in exp.splits) s.userId: s.shareCents};
    final date = exp.expenseDate.isNotEmpty
        ? exp.expenseDate
        : (exp.createdAt.length >= 10 ? exp.createdAt.substring(0, 10) : '');
    final row = [
      date,
      exp.description,
      exp.category,
      _centsToDecimal(exp.amountCents),
      currency,
      ...members.map((m) {
        final paid = exp.paidBy == m.id ? exp.amountCents : 0;
        final share = splitMap[m.id] ?? 0;
        return _centsToDecimal(paid - share);
      }),
    ];
    lines.add(row.map(_csvCell).join(','));
  }

  for (final s in detail.settlements) {
    final date = s.createdAt.length >= 10 ? s.createdAt.substring(0, 10) : '';
    final row = [
      date,
      '${s.fromUserName} paid ${s.toUserName}',
      'Payment',
      _centsToDecimal(s.amountCents),
      currency,
      ...members.map((m) {
        var delta = 0;
        if (s.fromUserId == m.id) delta += s.amountCents;
        if (s.toUserId == m.id) delta -= s.amountCents;
        return _centsToDecimal(delta);
      }),
    ];
    lines.add(row.map(_csvCell).join(','));
  }

  final balanceMap = {for (final b in detail.balances) b.userId: b.netCents};
  final totalRow = [
    '',
    'Total balance',
    '',
    '',
    currency,
    ...members.map((m) => _centsToDecimal(balanceMap[m.id] ?? 0)),
  ];
  lines.add(totalRow.map(_csvCell).join(','));

  return '${lines.join('\n')}\n';
}
