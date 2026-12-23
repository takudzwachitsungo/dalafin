import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/ui/kit.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/wallets/wallets_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

Future<TestHarness> setup(WidgetTester tester) async {
  final h = await TestHarness.create(tester);
  final repo = AccountRepository(h.db);
  await repo.create(testAccount('eco', opening: 10000, tariff: TariffType.ecocashUsd));
  await repo.create(Account(
      id: 'cash', name: 'cash', accountType: 'cash', openingBalanceCents: 0, createdAt: DateTime(2026, 1, 2)));
  return h;
}

Future<Map<String, int>> balances(TestHarness h) async =>
    {for (final a in await AccountRepository(h.db).listWithBalances()) a.account.id: a.balanceCents};

Future<void> fill(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

void main() {
  testWidgets('shows_wallets_and_total', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    expect(find.text('eco'), findsOneWidget);
    expect(find.text(r'$100.00'), findsWidgets);
  });

  testWidgets('transfer_moves_money_and_charges_source_fee', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    await tester.tap(find.byKey(const Key('transfer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('from_eco')));
    await tester.tap(find.byKey(const Key('to_cash')));
    await fill(tester, 'mm_amount', '20');
    expect(find.text('0.45'), findsOneWidget, reason: 'fee prefilled from EcoCash tariff');
    await tester.tap(find.byKey(const Key('mm_save')));
    await tester.pumpAndSettle();
    expect(await balances(h), {'eco': 10000 - 2045, 'cash': 2000});
  });

  testWidgets('transfer_fee_override', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    await tester.tap(find.byKey(const Key('transfer')));
    await tester.pumpAndSettle();
    await fill(tester, 'mm_amount', '20');
    await fill(tester, 'mm_fee', '1');
    await tester.tap(find.byKey(const Key('mm_save')));
    await tester.pumpAndSettle();
    expect(await balances(h), {'eco': 10000 - 2100, 'cash': 2000});
  });

  testWidgets('transfer_same_wallet_blocked', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    await tester.tap(find.byKey(const Key('transfer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('from_eco')));
    await tester.tap(find.byKey(const Key('to_eco')));
    await fill(tester, 'mm_amount', '20');
    expect(tester.widget<ElevatedButton>(find.byKey(const Key('mm_save'))).onPressed, isNull);
  });

  testWidgets('cross_currency_transfer_blocked', (tester) async {
    final h = await setup(tester);
    await AccountRepository(h.db).create(Account(
        id: 'zig', name: 'zig', accountType: 'mobile_money', currency: 'ZWG', openingBalanceCents: 0, createdAt: DateTime(2026, 1, 3)));
    await h.pumpScreen(tester, const WalletsScreen());
    await tester.tap(find.byKey(const Key('transfer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('from_eco')));
    await tester.tap(find.byKey(const Key('to_zig')));
    await fill(tester, 'mm_amount', '20');
    expect(tester.widget<ElevatedButton>(find.byKey(const Key('mm_save'))).onPressed, isNull);
    expect(find.textContaining('same currency'), findsOneWidget);
  });

  testWidgets('income_credits_wallet', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    await tester.tap(find.byKey(const Key('add_income')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('to_cash')));
    await fill(tester, 'mm_amount', '250');
    await tester.tap(find.byKey(const Key('mm_save')));
    await tester.pumpAndSettle();
    expect(await balances(h), {'eco': 10000, 'cash': 25000});
    expect(find.text(r'$250.00'), findsOneWidget, reason: 'wallet card refreshed');
  });

  testWidgets('transfer_not_counted_as_spend', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    await tester.tap(find.byKey(const Key('transfer')));
    await tester.pumpAndSettle();
    await fill(tester, 'mm_amount', '20');
    await tester.tap(find.byKey(const Key('mm_save')));
    await tester.pumpAndSettle();
    expect(await TransactionRepository(h.db).expenseSpentOn(dayKey(h.now)), 0);
  });

  testWidgets('negative_balance_shown', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db).add(testTxn('x', TxnType.expense, 'cash', amount: 300));
    await h.pumpScreen(tester, const WalletsScreen());
    expect(find.text(r'-$3.00'), findsOneWidget);
  });

  testWidgets('tap_wallet_opens_history', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db).add(testTxn('x', TxnType.expense, 'eco', amount: 300, at: h.now));
    await h.pumpScreen(tester, const WalletsScreen());
    await tester.tap(find.text('eco'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('txn_x')), findsOneWidget);
  });

  testWidgets('total_sits_in_lime_card', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    expect(find.descendant(of: find.byType(HeroCard), matching: find.text(r'$100.00')), findsOneWidget);
  });

  testWidgets('header_plus_adds_wallet', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    expect(find.byType(RoundIconButton), findsOneWidget, reason: 'one + in the header, like Budget');
    await tester.tap(find.byKey(const Key('add_wallet')));
    await tester.pumpAndSettle();
    expect(find.text('Add wallet'), findsWidgets);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('long_wallet_name_no_overflow', (tester) async {
    final h = await setup(tester);
    await AccountRepository(h.db).create(Account(
        id: 'long', name: 'My very long savings wallet name for testing', accountType: 'bank',
        openingBalanceCents: 123456789, createdAt: DateTime(2026, 1, 5)));
    await h.pumpScreen(tester, const WalletsScreen());
    expect(tester.takeException(), isNull);
  });
}
