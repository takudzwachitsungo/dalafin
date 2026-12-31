import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/money/rates.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/history/history_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

Future<TestHarness> setup(WidgetTester tester) async {
  final h = await TestHarness.create(tester, now: DateTime(2026, 11, 10, 12));
  final accounts = AccountRepository(h.db);
  await accounts.create(testAccount('A', opening: 10000));
  await accounts.create(testAccount('B'));
  final txns = TransactionRepository(h.db);
  await txns.add(Txn(
      id: 'lunch', type: TxnType.expense, accountId: 'A', amountCents: 500, category: 'Food & Dining',
      note: 'Lunch', occurredAt: DateTime(2026, 11, 10, 9)));
  await txns.add(Txn(
      id: 'taxi', type: TxnType.expense, accountId: 'B', amountCents: 200, category: 'Transport',
      note: 'Kombi', occurredAt: DateTime(2026, 11, 9, 9)));
  await txns.add(Txn(
      id: 'move', type: TxnType.transfer, accountId: 'B', toAccountId: 'A', amountCents: 1000,
      occurredAt: DateTime(2026, 11, 8, 9)));
  await txns.add(Txn(
      id: 'old', type: TxnType.expense, accountId: 'A', amountCents: 100, category: 'Other',
      note: 'Ancient', occurredAt: DateTime(2026, 6, 1)));
  return h;
}

void main() {
  testWidgets('lists_last_90_days_newest_first', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const HistoryScreen());
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.text('Kombi'), findsOneWidget);
    expect(find.text('Ancient'), findsNothing);
    expect(tester.getTopLeft(find.text('Lunch')).dy, lessThan(tester.getTopLeft(find.text('Kombi')).dy));
  });

  testWidgets('filter_by_account', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const HistoryScreen(walletId: 'A'));
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.text('Kombi'), findsNothing);
    expect(find.byKey(const Key('txn_move')), findsOneWidget, reason: 'transfers into A are listed');
  });

  testWidgets('delete_with_undo_restores', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const HistoryScreen());
    await tester.drag(find.byKey(const Key('txn_lunch')), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Lunch'), findsNothing);
    expect(await TransactionRepository(h.db).byId('lunch'), isNull);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Lunch'), findsOneWidget);
    expect((await TransactionRepository(h.db).byId('lunch'))!.amountCents, 500);
  });

  testWidgets('cancel_delete_keeps_row', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const HistoryScreen());
    await tester.drag(find.byKey(const Key('txn_lunch')), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Lunch'), findsOneWidget);
  });

  testWidgets('tap_expense_opens_editor', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const HistoryScreen());
    await tester.tap(find.text('Lunch'));
    await tester.pumpAndSettle();
    expect(find.text('Edit expense'), findsOneWidget);
  });

  testWidgets('tap_transfer_opens_sheet', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const HistoryScreen());
    await tester.tap(find.byKey(const Key('txn_move')));
    await tester.pumpAndSettle();
    expect(find.text('Edit transfer'), findsOneWidget);
  });

  testWidgets('history_groups_by_day', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const HistoryScreen());
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Sun 8 Nov'), findsOneWidget);
  });

  testWidgets('wallet_history_lists_both_balances', (tester) async {
    final h = await setup(tester);
    final rows = await AccountRepository(h.db).createWallet(
        name: 'EcoCash', accountType: 'mobile_money', openingByCurrency: {'USD': 0, 'ZWG': 0}, now: DateTime(2026, 1, 3));
    await TransactionRepository(h.db).add(testTxn('usdspend', TxnType.expense, rows[0].id, amount: 100, at: h.now));
    await TransactionRepository(h.db).add(testTxn('zigspend', TxnType.expense, rows[1].id, amount: 2000, at: h.now));
    await h.pumpScreen(tester, HistoryScreen(walletId: rows[0].walletId));
    expect(find.byKey(const Key('txn_usdspend')), findsOneWidget);
    expect(find.byKey(const Key('txn_zigspend')), findsOneWidget);
    expect(find.text('EcoCash'), findsWidgets);
  });

  group('a day with USD and ZiG spending', () {
    Future<TestHarness> mixed(WidgetTester tester, Map<String, double> rates) async {
      final h = await TestHarness.create(tester, now: DateTime(2026, 11, 10, 12));
      if (rates.isNotEmpty) {
        h.rates.perUsd = rates;
        final c = ProviderContainer(overrides: h.overrides);
        await c.read(ratesProvider.notifier).refreshIfStale();
        c.dispose();
      }
      final rows = await AccountRepository(h.db).createWallet(
          name: 'EcoCash', accountType: 'mobile_money', openingByCurrency: {'USD': 0, 'ZWG': 0}, now: DateTime(2026, 1, 3));
      await TransactionRepository(h.db).add(testTxn('usd', TxnType.expense, rows[0].id, amount: 100, at: h.now));
      await TransactionRepository(h.db).add(testTxn('zig', TxnType.expense, rows[1].id, amount: 2000, at: h.now));
      await h.pumpScreen(tester, const HistoryScreen());
      return h;
    }

    testWidgets('day_total_converts_zig_to_usd', (tester) async {
      await mixed(tester, {'ZWG': 25});
      expect(find.text('−\$1.80'), findsOneWidget, reason: r'$1.00 + ZiG 20.00 at 25');
    });

    testWidgets('day_total_keeps_zig_apart_without_a_rate', (tester) async {
      await mixed(tester, const {});
      expect(find.text('−\$1.00 · −ZiG 20.00'), findsOneWidget);
    });
  });
}
