import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_split/models/models.dart';
import 'package:xpense_split/utils/csv_export.dart';
import 'package:xpense_split/utils/split_utils.dart';
import 'package:xpense_split/utils/ui_helpers.dart';

void main() {
  test('calculateEqualSplits distributes remainder cents deterministically', () {
    final splits = calculateEqualSplits(1000, ['u1', 'u2', 'u3']);
    expect(splits['u1'], 334);
    expect(splits['u2'], 333);
    expect(splits['u3'], 333);
    expect(splits.values.reduce((a, b) => a + b), 1000);
  });

  test('calculatePercentageSplits sums exactly to total cents', () {
    final splits = calculatePercentageSplits(1001, {'u1': 50.0, 'u2': 30.0, 'u3': 20.0});
    expect(splits.values.reduce((a, b) => a + b), 1001);
  });

  test('buildGroupCsv outputs header, expense net impacts, and total balance', () {
    final detail = GroupDetail(
      group: GroupSummary(
        id: 'g1',
        name: 'Trip',
        currency: 'INR',
        inviteCode: 'ABC123',
        createdBy: 'u1',
        createdAt: '2026-11-29T00:00:00Z',
        memberCount: 2,
        myNetCents: 15000,
      ),
      members: [
        AppUser(id: 'u1', name: 'Sanoj', email: 's@example.com'),
        AppUser(id: 'u2', name: 'Ranjit', email: 'r@example.com'),
      ],
      expenses: [
        ExpenseItem(
          id: 'e1',
          groupId: 'g1',
          description: 'Tea, Snacks',
          amountCents: 30000,
          paidBy: 'u1',
          paidByName: 'Sanoj',
          splitType: 'equal',
          category: 'Food',
          expenseDate: '2026-11-29',
          createdAt: '2026-11-29T00:00:00Z',
          splits: [
            ExpenseSplitItem(userId: 'u1', userName: 'Sanoj', shareCents: 15000),
            ExpenseSplitItem(userId: 'u2', userName: 'Ranjit', shareCents: 15000),
          ],
        ),
      ],
      settlements: [],
      balances: [
        MemberBalance(userId: 'u1', name: 'Sanoj', email: 's@example.com', netCents: 15000),
        MemberBalance(userId: 'u2', name: 'Ranjit', email: 'r@example.com', netCents: -15000),
      ],
      simplifiedDebts: [],
    );

    final csv = buildGroupCsv(detail);
    expect(csv, contains('Date,Description,Category,Cost,Currency,Sanoj,Ranjit'));
    expect(csv, contains('2026-11-29,"Tea, Snacks",Food,300.00,INR,150.00,-150.00'));
    expect(csv, contains(',Total balance,,,INR,150.00,-150.00'));
  });

  test('SettlementItem and OverallSummary parse receipt method and paymentReminders', () {
    final settlement = SettlementItem.fromJson({
      'id': 's1',
      'groupId': 'g1',
      'fromUserId': 'u2',
      'fromUserName': 'Lijo',
      'toUserId': 'u1',
      'toUserName': 'Sanoj',
      'amountCents': 20000,
      'method': 'upi',
      'receiptRef': 'UTR4455',
      'note': 'Paid via UPI',
      'createdBy': 'u2',
      'createdAt': '2026-12-04T09:00:00Z',
    });
    expect(settlement.method, 'upi');
    expect(settlement.receiptRef, 'UTR4455');
    expect(settlement.createdBy, 'u2');

    final summary = OverallSummary.fromJson({
      'totalOwedToYouCents': 20000,
      'totalYouOweCents': 0,
      'netCents': 20000,
      'friendBalances': [],
      'recentActivity': [],
      'paymentReminders': [
        {
          'id': 'r1',
          'groupId': 'g1',
          'groupName': 'Office Food Time',
          'currency': 'INR',
          'fromUserId': 'u2',
          'fromUserName': 'Lijo',
          'toUserId': 'u1',
          'toUserName': 'Sanoj',
          'toUpiId': 'sanoj@okicici',
          'settlementId': 's1',
          'kind': 'settlement_confirm',
          'amountCents': 20000,
          'message': 'Lijo confirmed paying you ₹200.00 via UPI',
          'channel': 'system',
          'createdAt': '2026-12-04T09:00:00Z',
        },
      ],
    });
    expect(summary.paymentReminders.length, 1);
    expect(summary.paymentReminders.first.kind, 'settlement_confirm');
    expect(summary.paymentReminders.first.settlementId, 's1');
  });

  test('buildUpiQrPayload and formatWhatsAppDigits normalize UPI and phone inputs', () {
    expect(
      buildUpiQrPayload(upiId: 'sanoj@okaxis', name: 'Sanoj M'),
      'upi://pay?pa=sanoj%40okaxis&pn=Sanoj%20M&cu=INR',
    );
    expect(formatWhatsAppDigits('98765 43210'), '919876543210');
    expect(formatWhatsAppDigits('+91-98765-43210'), '919876543210');
    expect(formatWhatsAppDigits('12345'), isNull);
  });

  test('GroupSummary decodes optional base64 avatarData into avatarBytes', () {
    final g = GroupSummary.fromJson({
      'id': 'g9',
      'name': 'Goa Trip',
      'currency': 'INR',
      'inviteCode': 'GOA123',
      'createdBy': 'u1',
      'groupType': 'trip',
      'avatarData': 'AQID',
      'createdAt': '2026-12-04T00:00:00Z',
      'memberCount': 3,
      'myNetCents': 0,
    });
    expect(g.avatarData, 'AQID');
    expect(g.avatarBytes, [1, 2, 3]);
  });
}
