import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dalafin/core/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/wallets.dart';
import 'package:dalafin/features/wallets/balances_now_screen.dart';
import 'package:dalafin/features/wallets/wallets_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

Future<TestHarness> setup(WidgetTester tester) async {
  final h = await TestHarness.create(tester, now: DateTime(2026, 12, 31, 12));
  await h.prefsSave(tester);
  final repo = AccountRepository(h.db);
  await repo.create(testAccount('Cash', opening: 10000));
  await repo.createWallet(
      name: 'EcoCash', accountType: 'mobile_money', openingByCurrency: {'USD': 2000, 'ZWG': 50000}, now: DateTime(2026, 2, 1));
  await repo.create(testAccount('Old shares', opening: 99900, type: 'investment'));
  await TransactionRepository(h.db).add(testTxn('t', TxnType.expense, 'Cash', amount: 2500, at: DateTime(2026, 12, 30)));
  return h;
}

Future<Map<String, int>> balances(TestHarness h) async => {
      for (final a in await AccountRepository(h.db).listWithBalances()) '${a.account.name} ${a.account.currency}': a.balanceCents
    };

String field(WidgetTester tester, Key key) =>
    tester.widget<TextField>(find.descendant(of: find.byKey(key), matching: find.byType(TextField))).controller!.text;

void main() {
  testWidgets('opens_from_wallets_filled_with_what_is_there', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    await tester.ensureVisible(find.byKey(const Key('update_balances')));
    await tester.tap(find.byKey(const Key('update_balances')));
    await tester.pumpAndSettle();
    expect(field(tester, const Key('now_Cash_USD')), '75.00');
    expect(find.text('Old shares'), findsNothing, reason: 'investments are not money you have now');
  });

  testWidgets('saving_sets_the_balance_and_keeps_history', (tester) async {
    final h = await setup(tester);
    final eco = groupWallets(await AccountRepository(h.db).listWithBalances()).firstWhere((w) => w.name == 'EcoCash');
    await h.pumpScreen(tester, const BalancesNowScreen());
    await tester.enterText(find.byKey(const Key('now_Cash_USD')), '300');
    await tester.enterText(find.byKey(Key('now_${eco.id}_USD')), '18.14');
    await tester.pump();
    await tester.tap(find.byKey(const Key('now_save')));
    await tester.pumpAndSettle();
    final b = await balances(h);
    expect((b['Cash USD'], b['EcoCash USD'], b['EcoCash ZWG']), (30000, 1814, 50000));
    expect((await TransactionRepository(h.db).byId('t'))!.amountCents, 2500);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('adds_rand_to_cash', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const BalancesNowScreen());
    await tester.tap(find.byKey(const Key('now_add_Cash')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('now_cur_USD')), findsNothing, reason: 'already there');
    await tester.tap(find.byKey(const Key('now_cur_ZAR')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('now_Cash_ZAR')), '450');
    await tester.pump();
    final onPressed = tester.widget<ElevatedButton>(find.byKey(const Key('now_save'))).onPressed!;
    onPressed();
    onPressed(); // a double tap adds one balance
    await tester.pumpAndSettle();
    final cash = groupWallets(await AccountRepository(h.db).listWithBalances()).firstWhere((w) => w.name == 'Cash');
    expect(cash.currencies, ['USD', 'ZAR']);
    expect((cash.balanceIn('USD')!.balanceCents, cash.balanceIn('ZAR')!.balanceCents), (7500, 45000));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('empty_or_unreadable_boxes', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const BalancesNowScreen());
    await tester.enterText(find.byKey(const Key('now_Cash_USD')), '12.345');
    await tester.pump();
    expect(find.text('Type it like 1200.50'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(find.byKey(const Key('now_save'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('now_Cash_USD')), '');
    await tester.pump();
    await tester.tap(find.byKey(const Key('now_save')));
    await tester.pumpAndSettle();
    expect((await balances(h))['Cash USD'], 7500, reason: 'an empty box changes nothing');
  });

  testWidgets('a_negative_balance_can_be_put_right', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db).add(testTxn('big', TxnType.expense, 'Cash', amount: 20000, at: DateTime(2026, 12, 30)));
    await h.pumpScreen(tester, const BalancesNowScreen());
    expect(field(tester, const Key('now_Cash_USD')), '', reason: 'you cannot hold less than nothing');
    expect(find.textContaining(r'shows -$125.00'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('now_Cash_USD')), '5');
    await tester.pump();
    await tester.tap(find.byKey(const Key('now_save')));
    await tester.pumpAndSettle();
    expect((await balances(h))['Cash USD'], 500);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('a_box_nobody_touched_follows_the_balance', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const BalancesNowScreen());
    expect(field(tester, const Key('now_Cash_USD')), '75.00');
    await TransactionRepository(h.db).add(testTxn('bill', TxnType.expense, 'Cash', amount: 5000, at: DateTime(2026, 12, 31)));
    ProviderScope.containerOf(tester.element(find.byType(BalancesNowScreen))).read(dataVersionProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(field(tester, const Key('now_Cash_USD')), '25.00');
    await tester.tap(find.byKey(const Key('now_save')));
    await tester.pumpAndSettle();
    expect((await balances(h))['Cash USD'], 2500);
  });

  testWidgets('a_currency_added_with_an_empty_box_starts_at_nothing', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const BalancesNowScreen());
    await tester.tap(find.byKey(const Key('now_add_Cash')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('now_cur_ZAR')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('now_save')));
    await tester.pumpAndSettle();
    expect((await balances(h))['Cash ZAR'], 0);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

}
