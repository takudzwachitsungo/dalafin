import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/data/wishlist_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/log_spend/presentation/screens/log_spend_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

Future<TestHarness> setup(WidgetTester tester) async {
  final h = await TestHarness.create(tester);
  await AccountRepository(h.db).create(testAccount('eco', opening: 10000, tariff: TariffType.ecocashUsd));
  return h;
}

Future<void> typeAmount(WidgetTester tester, String amount) async {
  for (final c in amount.split('')) {
    await tester.tap(find.byKey(Key('key_$c')));
    await tester.pump();
  }
}

Future<int> balance(TestHarness h) async => (await AccountRepository(h.db).listWithBalances()).single.balanceCents;

void main() {
  testWidgets('save_disabled_for_zero', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    final save = find.byKey(const Key('save_expense'));
    expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
    await typeAmount(tester, '0.00');
    expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
  });

  testWidgets('third_decimal_ignored', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    await typeAmount(tester, '1.234');
    expect(find.text('1.23'), findsOneWidget);
  });

  testWidgets('saving_debits_wallet_with_fee', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    await typeAmount(tester, '10');
    expect(find.textContaining(r'$10.25'), findsOneWidget, reason: 'fee banner total');
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect(await balance(h), 8975);
    expect(find.textContaining('Logged'), findsOneWidget);
    expect(find.text('10'), findsNothing, reason: 'form reset on the tab');
  });

  testWidgets('pause_requires_20_chars', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    await typeAmount(tester, '60');
    await tester.tap(find.text('Shopping'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect(find.text('Emergency pause'), findsOneWidget);

    final override = find.byKey(const Key('pause_override'));
    await tester.enterText(find.byKey(const Key('pause_reason')), 'x' * 19);
    await tester.pump();
    expect(tester.widget<TextButton>(override).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('pause_reason')), 'Replacing broken shoes');
    await tester.pump();
    await tester.tap(override);
    await tester.pumpAndSettle();

    final txns = await TransactionRepository(h.db).inRange(DateTime(2000), DateTime(2100));
    expect(txns.single.isImpulse, isTrue);
    expect(txns.single.emergencyReason, 'Replacing broken shoes');
  });

  testWidgets('pause_wait_24h_creates_wishlist_item', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    await typeAmount(tester, '60');
    await tester.tap(find.text('Shopping'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pause_wait')));
    await tester.pumpAndSettle();

    expect(await TransactionRepository(h.db).inRange(DateTime(2000), DateTime(2100)), isEmpty);
    final items = await WishlistRepository(h.db).list();
    expect(items.single.cooldownDays, 1);
    expect(items.single.priceCents, 6000);
  });

  testWidgets('bills_skip_pause', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    await typeAmount(tester, '60');
    await tester.tap(find.text('Bills & Utilities'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect(find.text('Emergency pause'), findsNothing);
    expect(await balance(h), 10000 - 6000 - 185);
  });

  testWidgets('edit_mode_updates_existing', (tester) async {
    final h = await setup(tester);
    final txn = testTxn('t1', TxnType.expense, 'eco', amount: 1000, fee: 25, at: DateTime(2026, 11, 10, 9));
    await TransactionRepository(h.db).add(txn);
    await h.pumpScreen(tester, LogSpendScreen(editing: txn));
    expect(find.text('10.00'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(const Key('key_DEL')));
      await tester.pump();
    }
    expect(find.text('1'), findsWidgets);
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    final back = await TransactionRepository(h.db).byId('t1');
    expect(back!.amountCents, 100);
    expect(back.feeCents, 5);
    expect(back.occurredAt, DateTime(2026, 11, 10, 9), reason: 'edit keeps the original time');
  });

  testWidgets('wishlist_purchase_skips_pause', (tester) async {
    final h = await setup(tester);
    await WishlistRepository(h.db).add(WishlistItem(
        id: 'w', name: 'Jacket', priceCents: 6000, cooldownDays: 14, addedAt: DateTime(2026, 10, 1)));
    await h.pumpScreen(tester, const LogSpendScreen(prefillName: 'Jacket', prefillCents: 6000, fromWishlistId: 'w'));
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect(find.text('Emergency pause'), findsNothing, reason: 'the icebox already made them wait');
    expect((await WishlistRepository(h.db).list()).single.status, 'purchased');
    expect(await balance(h), 10000 - 6000 - 185);
  });

  testWidgets('zig_wallet_shows_zig_and_skips_pause', (tester) async {
    final h = await setup(tester);
    await AccountRepository(h.db).create(Account(
        id: 'zig', name: 'EcoCash ZiG', accountType: 'mobile_money', currency: 'ZWG',
        openingBalanceCents: 100000, createdAt: DateTime(2026, 1, 3)));
    await h.pumpScreen(tester, const LogSpendScreen());
    await tester.tap(find.text('EcoCash ZiG'));
    await tester.pump();
    await typeAmount(tester, '500');
    expect(find.text('ZiG'), findsOneWidget, reason: 'amount shown in the wallet currency');
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect(find.text('Emergency pause'), findsNothing, reason: 'the \$50 threshold is a USD amount');
    final zig = (await AccountRepository(h.db).listWithBalances()).firstWhere((a) => a.account.id == 'zig');
    expect(zig.balanceCents, 100000 - 50000);
  });

  testWidgets('log_spend_dark_layout_keeps_keys', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    await typeAmount(tester, '12.50');
    expect(find.text('12.50'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(find.descendant(
            of: find.byKey(const Key('save_expense')), matching: find.byType(ElevatedButton), matchRoot: true)).onPressed,
        isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('investment_wallets_not_offered_for_spending', (tester) async {
    final h = await TestHarness.create(tester);
    await h.prefsSave(tester);
    await AccountRepository(h.db).create(testAccount('cash', opening: 1000));
    await AccountRepository(h.db).create(Account(
        id: 'etf', name: 'My ETF', accountType: 'investment', openingBalanceCents: 50000, createdAt: DateTime(2026, 1, 4)));
    await h.pumpScreen(tester, const LogSpendScreen());
    expect(find.text('My ETF'), findsNothing);
    expect(find.text('cash'), findsOneWidget);
  });
}
