import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/ui/kit.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/data/wishlist_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/log_spend/presentation/screens/log_spend_screen.dart';
import 'dart:convert';
import 'dart:io';
import 'package:dalafin/core/fees/fee_engine.dart';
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
    expect(find.textContaining(r'$10.40'), findsOneWidget, reason: 'fee banner total: 2% + IMTT 2%');
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect(await balance(h), 8960);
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
    expect(await balance(h), 10000 - 6000 - 240);
  });

  for (final category in ['Rent', 'School fees']) {
    testWidgets('planned_costs_skip_pause_$category', (tester) async {
      final h = await setup(tester);
      await h.pumpScreen(tester, const LogSpendScreen());
      await typeAmount(tester, '60');
      await tester.tap(find.text(category));
      await tester.pump();
      await tester.tap(find.byKey(const Key('save_expense')));
      await tester.pumpAndSettle();
      expect(find.text('Emergency pause'), findsNothing);
      final t = (await TransactionRepository(h.db).inRange(DateTime(2000), DateTime(2100))).single;
      expect(t.category, category);
    });
  }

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
    expect(back.feeCents, 0, reason: r'amount changed: recomputed; EcoCash charges nothing up to $5');
    expect(back.occurredAt, DateTime(2026, 11, 10, 9), reason: 'edit keeps the original time');
  });

  testWidgets('editing_a_logged_bill_keeps_it_fixed', (tester) async {
    final h = await setup(tester);
    final bill = testTxn('b', TxnType.expense, 'eco', amount: 579, category: 'Entertainment', at: DateTime(2026, 11, 10, 9))
        .copyWith(fixed: true);
    await TransactionRepository(h.db).add(bill);
    await h.pumpScreen(tester, LogSpendScreen(editing: bill));
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect((await TransactionRepository(h.db).byId('b'))!.fixed, isTrue);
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
    expect(await balance(h), 10000 - 6000 - 240);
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

  String breakdown(WidgetTester tester) =>
      tester.widget<Text>(find.descendant(of: find.byKey(const Key('fee_breakdown')), matching: find.byType(Text)).first).data!;

  Future<Txn> onlyTxn(TestHarness h) async =>
      (await TransactionRepository(h.db).inRange(DateTime(2026, 1, 1), DateTime(2027, 1, 1))).single;

  testWidgets('ecocash_merchant_default_and_breakdown', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    await typeAmount(tester, '10');
    final pill = tester.widget<SelectPill>(find.byKey(const Key('kind_merchant')));
    expect(pill.selected, isTrue);
    expect(breakdown(tester), r'EcoCash 2% $0.20 + IMTT $0.20');
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    final t = await onlyTxn(h);
    expect(t.feeCents, 40);
    expect(t.kind, 'merchant');
  });

  testWidgets('switching_to_send_recomputes', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    await typeAmount(tester, '10');
    await tester.tap(find.byKey(const Key('kind_send')));
    await tester.pump();
    expect(breakdown(tester), r'EcoCash 1.3% $0.13 + IMTT $0.20');
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect((await onlyTxn(h)).feeCents, 33);
    expect((await onlyTxn(h)).kind, 'send');
  });

  testWidgets('kind_remembered_per_wallet', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    await typeAmount(tester, '3');
    await tester.tap(find.byKey(const Key('kind_send')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect(h.prefs.getString('kind_eco'), 'send');
    await h.pumpScreen(tester, const LogSpendScreen());
    expect(tester.widget<SelectPill>(find.byKey(const Key('kind_send'))).selected, isTrue);
  });

  testWidgets('over_limit_warns_but_saves', (tester) async {
    final h = await setup(tester);
    await AccountRepository(h.db).create(testAccount('big', opening: 100000, tariff: TariffType.ecocashUsd));
    await h.pumpScreen(tester, const LogSpendScreen());
    await tester.tap(find.text('big'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('kind_send')));
    await tester.pump();
    await typeAmount(tester, '600');
    expect(find.byKey(const Key('over_limit')), findsOneWidget);
    expect(find.text(r"Over EcoCash's $500.00 limit"), findsOneWidget);
    expect(tester.widget<ElevatedButton>(find.byKey(const Key('save_expense'))).onPressed, isNotNull);
  });

  testWidgets('manual_fee_override', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    await typeAmount(tester, '10');
    await tester.tap(find.byKey(const Key('fee_breakdown')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('fee_field')), '0.50');
    await tester.tap(find.byKey(const Key('fee_save')));
    await tester.pumpAndSettle();
    expect(breakdown(tester), r'Fee set by you: $0.50');
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect((await onlyTxn(h)).feeCents, 50);
  });

  testWidgets('edit_keeps_frozen_fee', (tester) async {
    final h = await setup(tester);
    final txn = Txn(id: 't1', type: TxnType.expense, accountId: 'eco', amountCents: 1000, feeCents: 99,
        category: 'Food & Dining', kind: 'merchant', occurredAt: DateTime(2026, 11, 10, 9));
    await TransactionRepository(h.db).add(txn);
    await h.pumpScreen(tester, LogSpendScreen(editing: txn));
    await tester.enterText(find.byType(TextField).last, 'Lunch');
    await tester.pump();
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    final back = await TransactionRepository(h.db).byId('t1');
    expect(back!.feeCents, 99, reason: 'fee frozen when amount, wallet and kind are unchanged');
    expect(back.note, 'Lunch');
  });

  testWidgets('zig_wallet_uses_zwg_rule', (tester) async {
    final h = await setup(tester);
    await AccountRepository(h.db).create(Account(
        id: 'zig', name: 'EcoCash ZiG', accountType: 'mobile_money', currency: 'ZWG', tariff: TariffType.ecocashZig,
        openingBalanceCents: 100000, createdAt: DateTime(2026, 1, 3)));
    await h.pumpScreen(tester, const LogSpendScreen());
    await tester.tap(find.text('EcoCash ZiG'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('kind_send')));
    await tester.pump();
    await typeAmount(tester, '500');
    expect(find.text('+ZiG 14.00 fee · ZiG 514.00 total'), findsOneWidget);
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect((await onlyTxn(h)).feeCents, 1400, reason: 'ZiG 500 send: 1.3% (6.50) + IMTT 1.5% (7.50)');
  });

  group('two balances', () {
    Future<(TestHarness, List<Account>)> dual(WidgetTester tester) async {
      final h = await TestHarness.create(tester);
      final rows = await AccountRepository(h.db).createWallet(
          name: 'EcoCash', accountType: 'mobile_money', openingByCurrency: {'USD': 10000, 'ZWG': 100000}, now: DateTime(2026, 1, 1));
      return (h, rows);
    }

    FeeRules rules() => FeeRules.fromJson(jsonDecode(File('assets/fees/tariffs.json').readAsStringSync()) as Map<String, dynamic>);

    testWidgets('dual_wallet_shows_currency_toggle_and_logs_to_zig_balance', (tester) async {
      final (h, rows) = await dual(tester);
      await h.pumpScreen(tester, const LogSpendScreen());
      expect(find.text('EcoCash'), findsOneWidget, reason: 'one pill for the wallet');
      expect(find.byKey(const Key('bp_cur_ZWG')), findsOneWidget);
      await tester.tap(find.byKey(const Key('bp_cur_ZWG')));
      await tester.pump();
      await typeAmount(tester, '100');
      await tester.tap(find.byKey(const Key('save_expense')));
      await tester.pumpAndSettle();
      final t = (await TransactionRepository(h.db).inRange(DateTime(2000), DateTime(2100))).single;
      expect(t.accountId, rows[1].id);
      expect(t.feeCents, quoteFee(rules(), 10000, 'ecocash', t.kind!, 'ZWG').chargeCents);
    });

    testWidgets('remembers_last_currency_per_wallet', (tester) async {
      final (h, rows) = await dual(tester);
      await h.pumpScreen(tester, const LogSpendScreen());
      await tester.tap(find.byKey(const Key('bp_cur_ZWG')));
      await tester.pump();
      expect(h.prefs.getString('cur_${rows[0].walletId}'), 'ZWG');
      await h.pumpScreen(tester, const LogSpendScreen());
      await typeAmount(tester, '5');
      await tester.tap(find.byKey(const Key('save_expense')));
      await tester.pumpAndSettle();
      final t = (await TransactionRepository(h.db).inRange(DateTime(2000), DateTime(2100))).single;
      expect(t.accountId, rows[1].id, reason: 'ZiG still picked after reopening');
    });

    testWidgets('single_currency_wallet_has_no_toggle', (tester) async {
      final h = await setup(tester);
      await h.pumpScreen(tester, const LogSpendScreen());
      expect(find.byKey(const Key('bp_cur_USD')), findsNothing);
      expect(find.byKey(const Key('bp_cur_ZWG')), findsNothing);
    });
  });
}
