import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_split/models/models.dart';
import 'package:xpense_split/services/offline_queue_service.dart';
import 'package:xpense_split/utils/csv_export.dart';
import 'package:xpense_split/utils/split_utils.dart';
import 'package:xpense_split/utils/ui_helpers.dart';
import 'package:xpense_split/utils/voice_expense_parser.dart';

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

  test('parseVoiceExpense extracts amount, description, category, payer, and split', () {
    final members = [
      AppUser(id: 'u1', name: 'Sanoj M', email: 's@example.com'),
      AppUser(id: 'u2', name: 'Lijo Abraham', email: 'l@example.com'),
      AppUser(id: 'u3', name: 'Arun', email: 'guest@guest.xpensesplit.local', isGuest: true),
    ];

    final d1 = parseVoiceExpense(
      transcript: '100 rs paid for tea split even',
      members: members,
      currentUserId: 'u1',
      defaultCategory: 'Other',
    );
    expect(d1.amountCents, 10000);
    expect(d1.category, 'Food');
    expect(d1.splitType, 'equal');
    expect(d1.paidByUserId, 'u1');
    expect(d1.description.toLowerCase(), contains('tea'));

    final d2 = parseVoiceExpense(
      transcript: 'paid by Lijo 450 fuel except Arun',
      members: members,
      currentUserId: 'u1',
      defaultCategory: 'Other',
    );
    expect(d2.amountCents, 45000);
    expect(d2.category, 'Transport');
    expect(d2.paidByUserId, 'u2');
    expect(d2.includedUserIds, ['u1', 'u2']);

    final d3 = parseVoiceExpense(
      transcript: '2.5 lakhs hotel stay',
      members: members,
      currentUserId: 'u1',
      defaultCategory: 'Other',
    );
    expect(d3.amountCents, 25000000);
    expect(d3.category, 'Stay');
    expect(d3.description, 'Hotel stay');

    final d4 = parseVoiceExpense(
      transcript: 'make it 2,50000',
      members: members,
      currentUserId: 'u1',
      defaultCategory: 'Food',
      existingDescription: 'Office dinner',
    );
    expect(d4.amountCents, 25000000);
    expect(d4.description, 'Office dinner');
  });

  test('GroupSummary and SimplifiedDebt parse family trip, archive, and guest fields', () {
    final g = GroupSummary.fromJson({
      'id': 'g10',
      'name': 'Ooty Family Trip',
      'currency': 'INR',
      'inviteCode': 'OOTY26',
      'createdBy': 'u1',
      'groupType': 'trip',
      'tripMode': 'family',
      'status': 'completed',
      'archived': 1,
      'archivedAt': '2026-12-26T00:00:00Z',
      'createdAt': '2026-12-20T00:00:00Z',
      'memberCount': 4,
      'myNetCents': 0,
    });
    expect(g.isFamilyTrip, isTrue);
    expect(g.isArchived, isTrue);

    final debt = SimplifiedDebt.fromJson({
      'fromUserId': 'u3',
      'fromUserName': 'Lijo',
      'toUserId': 'u1',
      'toUserName': 'Sanoj',
      'amountCents': 125000,
      'fromFamilyName': "Lijo's Family",
      'toFamilyName': "Sanoj's Family",
    });
    expect(debt.fromFamilyName, "Lijo's Family");
    expect(debt.toFamilyName, "Sanoj's Family");

    final guest = AppUser.fromJson({
      'id': 'u_g',
      'name': 'Arun',
      'email': 'guest_1@guest.xpensesplit.local',
      'isGuest': 1,
    });
    expect(guest.isGuest, isTrue);
  });

  test('OfflineQueueService persists and removes queued expenses', () async {
    SharedPreferences.setMockInitialValues({});
    final svc = OfflineQueueService();
    const mutation = QueuedExpenseMutation(
      localId: 'mut1',
      clientMutationId: 'mut1',
      groupId: 'g1',
      groupName: 'Munnar Trip',
      description: 'Breakfast',
      amountCents: 60000,
      paidBy: 'u1',
      paidByName: 'Sanoj',
      splitType: 'equal',
      category: 'Food',
      expenseDate: '2026-12-26',
      splits: [
        {'userId': 'u1', 'shareCents': 30000},
        {'userId': 'u2', 'shareCents': 30000},
      ],
      createdAt: '2026-12-26T10:00:00Z',
    );

    await svc.enqueueExpense(mutation);
    final loaded = await svc.getQueue();
    expect(loaded.length, 1);
    expect(loaded.first.clientMutationId, 'mut1');
    final pendingItem = loaded.first.toPendingExpenseItem({'u1': 'Sanoj', 'u2': 'Lijo'});
    expect(pendingItem.isPendingSync, isTrue);

    await svc.removeQueuedExpense('mut1');
    expect(await svc.getQueue(), isEmpty);
  });

  test('sortExpenses sorts by date, description, type, and amount in either direction', () {
    final items = [
      const ExpenseItem(
        id: 'e1',
        groupId: 'g1',
        description: 'Tea',
        amountCents: 10000,
        paidBy: 'u1',
        paidByName: 'Sanoj',
        splitType: 'equal',
        category: 'Food',
        expenseDate: '2026-12-24',
        createdAt: '2026-12-24T10:00:00Z',
        splits: [],
      ),
      const ExpenseItem(
        id: 'e2',
        groupId: 'g1',
        description: 'Bus Ticket',
        amountCents: 50000,
        paidBy: 'u2',
        paidByName: 'Lijo',
        splitType: 'equal',
        category: 'Travel',
        expenseDate: '2026-12-26',
        createdAt: '2026-12-26T08:00:00Z',
        splits: [],
      ),
      const ExpenseItem(
        id: 'e3',
        groupId: 'g1',
        description: 'Netflix',
        amountCents: 20000,
        paidBy: 'u1',
        paidByName: 'Sanoj',
        splitType: 'equal',
        category: 'OTT',
        expenseDate: '2026-12-25',
        createdAt: '2026-12-25T12:00:00Z',
        splits: [],
      ),
    ];

    expect(
      sortExpenses(items, field: ExpenseSortField.date, ascending: false).map((e) => e.id).toList(),
      ['e2', 'e3', 'e1'],
    );
    expect(
      sortExpenses(items, field: ExpenseSortField.description, ascending: true).map((e) => e.id).toList(),
      ['e2', 'e3', 'e1'],
    );
    expect(
      sortExpenses(items, field: ExpenseSortField.type, ascending: true).map((e) => e.id).toList(),
      ['e1', 'e3', 'e2'],
    );
    expect(
      sortExpenses(items, field: ExpenseSortField.amount, ascending: false).map((e) => e.id).toList(),
      ['e2', 'e3', 'e1'],
    );
    expect(
      sortExpenses(items, field: ExpenseSortField.amount, ascending: true).map((e) => e.id).toList(),
      ['e1', 'e3', 'e2'],
    );
  });

  test('formatRelativeDate handles date-only YYYY-MM-DD without fake hours and uses createdAt time', () {
    final now = DateTime(2027, 1, 1, 21, 5);
    expect(formatRelativeDate('2027-01-01', nowOverride: now), 'Today');
    expect(formatRelativeDate('2026-12-31', nowOverride: now), 'Yesterday');

    final justNowIso = DateTime(2027, 1, 1, 21, 4, 40).toUtc().toIso8601String();
    expect(
      formatExpenseRelativeTime('2027-01-01', justNowIso, nowOverride: now),
      'Just now',
    );
  });

  test('calculateItemizedSplits splits per item and distributes tax/discount proportionally', () {
    final items = [
      const ExpenseLineItem(name: 'Starters', amountCents: 60000, sharedBy: ['u1', 'u2', 'u3']),
      const ExpenseLineItem(name: 'Drinks', amountCents: 80000, sharedBy: ['u1', 'u2']),
      const ExpenseLineItem(name: 'Dessert', amountCents: 20000, sharedBy: ['u3']),
    ];
    // Subtotals: u1 = 20000+40000=60000, u2 = 60000, u3 = 20000+20000=40000 (total 160000)
    // +10% tax (16000): u1 +6000 = 66000, u2 +6000 = 66000, u3 +4000 = 44000
    final withTax = calculateItemizedSplits(items, adjustmentCents: 16000);
    expect(withTax['u1'], 66000);
    expect(withTax['u2'], 66000);
    expect(withTax['u3'], 44000);
    expect(withTax.values.reduce((a, b) => a + b), 176000);

    // Discount with odd remainder (-3333 cents): total must equal 160000 - 3333 = 156667
    final withDiscount = calculateItemizedSplits(items, adjustmentCents: -3333);
    expect(withDiscount.values.reduce((a, b) => a + b), 156667);
  });

  test('ExpenseItem parses multi-payer & itemized fields and CSV reflects multi-payer net', () {
    final exp = ExpenseItem.fromJson({
      'id': 'e_multi',
      'groupId': 'g1',
      'description': 'Team Dinner',
      'amountCents': 300000,
      'paidBy': 'u1',
      'paidByName': 'Sanoj + 1',
      'payers': [
        {'userId': 'u1', 'userName': 'Sanoj', 'paidCents': 200000},
        {'userId': 'u2', 'userName': 'Ranjit', 'paidCents': 100000},
      ],
      'splitType': 'items',
      'adjustmentCents': 0,
      'items': [
        {'name': 'Pizza', 'amountCents': 200000, 'sharedBy': ['u1', 'u2']},
        {'name': 'Mocktail', 'amountCents': 100000, 'sharedBy': ['u2']},
      ],
      'category': 'Food',
      'expenseDate': '2027-01-02',
      'createdAt': '2027-01-02T12:00:00Z',
      'splits': [
        {'userId': 'u1', 'userName': 'Sanoj', 'shareCents': 100000},
        {'userId': 'u2', 'userName': 'Ranjit', 'shareCents': 200000},
      ],
    });
    expect(exp.isMultiPayer, isTrue);
    expect(exp.isItemized, isTrue);
    expect(exp.paidCentsFor('u1'), 200000);
    expect(exp.paidCentsFor('u2'), 100000);
    expect(exp.items.length, 2);

    final detail = GroupDetail(
      group: GroupSummary(
        id: 'g1',
        name: 'Trip',
        currency: 'INR',
        inviteCode: 'ABC123',
        createdBy: 'u1',
        createdAt: '2027-01-01T00:00:00Z',
        memberCount: 2,
        myNetCents: 100000,
      ),
      members: const [
        AppUser(id: 'u1', name: 'Sanoj', email: 's@example.com'),
        AppUser(id: 'u2', name: 'Ranjit', email: 'r@example.com'),
      ],
      expenses: [exp],
      settlements: const [],
      balances: const [
        MemberBalance(userId: 'u1', name: 'Sanoj', email: 's@example.com', netCents: 100000),
        MemberBalance(userId: 'u2', name: 'Ranjit', email: 'r@example.com', netCents: -100000),
      ],
      simplifiedDebts: const [],
    );
    final csv = buildGroupCsv(detail);
    expect(csv, contains('2027-01-02,Team Dinner,Food,3000.00,INR,1000.00,-1000.00'));
  });
}
