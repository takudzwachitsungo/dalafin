import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/ui/kit.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/wallets/money_movement_sheet.dart';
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
    expect(find.text('0.66'), findsOneWidget, reason: 'EcoCash send 1.3% + IMTT 2%');
    await tester.tap(find.byKey(const Key('mm_save')));
    await tester.pumpAndSettle();
    expect(await balances(h), {'eco': 10000 - 2066, 'cash': 2000});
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

  testWidgets('transfer_between_currencies_is_refused', (tester) async {
    final h = await setup(tester);
    final rows = await AccountRepository(h.db).createWallet(
        name: 'EcoCash', accountType: 'mobile_money', openingByCurrency: {'USD': 0, 'ZWG': 0}, now: DateTime(2026, 1, 3));
    await h.pumpScreen(tester, const WalletsScreen());
    await tester.tap(find.byKey(const Key('transfer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('from_${rows[0].walletId}')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('from_cur_USD')));
    await tester.tap(find.byKey(Key('to_${rows[0].walletId}')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('to_cur_ZWG')));
    await fill(tester, 'mm_amount', '20');
    expect(tester.widget<ElevatedButton>(find.byKey(const Key('mm_save'))).onPressed, isNull);
    expect(find.text('Transfers stay in one currency for now.'), findsOneWidget);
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
    expect(find.byType(FormSheet), findsOneWidget, reason: 'a bottom sheet like Income/Transfer, not a pop-up');
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing, reason: 'choices are chips');
  });

  testWidgets('add_wallet_sheet_creates_wallet', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    await tester.tap(find.byKey(const Key('add_wallet')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('wallet_name')), 'EcoCash ZiG');
    await tester.tap(find.byKey(const Key('wtype_mobile_money')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('wholds_zig')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('wallet_opening_ZWG')), '12.50');
    await tester.pump();
    await tester.tap(find.byKey(const Key('wallet_save')));
    await tester.pumpAndSettle();
    final added = (await AccountRepository(h.db).listWithBalances()).where((a) => a.account.name == 'EcoCash ZiG').single;
    expect(added.account.accountType, 'mobile_money');
    expect(added.account.currency, 'ZWG');
    expect(added.account.tariff, TariffType.ecocashZig);
    expect(added.balanceCents, 1250);
    expect(find.byType(FormSheet), findsNothing);
  });

  testWidgets('form_save_stays_above_keyboard', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen(), size: const Size(360, 640));
    await tester.tap(find.byKey(const Key('add_wallet')));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 1.5);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final save = tester.getRect(find.byKey(const Key('wallet_save')));
    expect(save.bottom, lessThanOrEqualTo(640 - 300), reason: 'Save is never hidden behind the keyboard');
    expect(tester.takeException(), isNull);
  });

  testWidgets('long_wallet_name_no_overflow', (tester) async {
    final h = await setup(tester);
    await AccountRepository(h.db).create(Account(
        id: 'long', name: 'My very long savings wallet name for testing', accountType: 'bank',
        openingBalanceCents: 123456789, createdAt: DateTime(2026, 1, 5)));
    await h.pumpScreen(tester, const WalletsScreen());
    expect(tester.takeException(), isNull);
  });

  testWidgets('total_worth_converts_currencies_and_counts_investments', (tester) async {
    final h = await setup(tester);
    await h.prefs.setString('rates_json', '{"ZAR":20.0}');
    await h.prefs.setString('rates_at', DateTime(2026, 11, 10, 8).toIso8601String());
    final repo = AccountRepository(h.db);
    await repo.create(Account(
        id: 'rand', name: 'rand', accountType: 'cash', currency: 'ZAR', openingBalanceCents: 20000, createdAt: DateTime(2026, 1, 3)));
    await repo.create(Account(
        id: 'etf', name: 'ETF', accountType: 'investment', openingBalanceCents: 50000, createdAt: DateTime(2026, 1, 4)));
    await h.pumpScreen(tester, const WalletsScreen());
    expect(find.text('Total worth'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('total_all'))).data, contains(r'$610.00'),
        reason: r'$100 eco + $0 cash + R200 at 20 + $500 ETF');
    expect(find.text('ETF'), findsOneWidget);
  });

  testWidgets('add_wallet_in_rand', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    await tester.tap(find.byKey(const Key('add_wallet')));
    await tester.pumpAndSettle();
    await fill(tester, 'wallet_name', 'Rand cash');
    await tester.tap(find.byKey(const Key('wholds_other')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('wcur_zar')));
    await tester.tap(find.byKey(const Key('wcur_zar')));
    await tester.pump();
    await fill(tester, 'wallet_opening_ZAR', '150');
    await tester.tap(find.byKey(const Key('wallet_save')));
    await tester.pumpAndSettle();
    final rand = (await AccountRepository(h.db).listWithBalances()).firstWhere((a) => a.account.name == 'Rand cash');
    expect(rand.account.currency, 'ZAR');
    expect(rand.balanceCents, 15000);
  });

  group('two balances', () {
    Future<List<Account>> eco(TestHarness h) => AccountRepository(h.db).createWallet(
        name: 'EcoCash', accountType: 'mobile_money', openingByCurrency: {'USD': 4000, 'ZWG': 35000}, now: DateTime(2026, 1, 3));

    testWidgets('wallet_row_shows_both_balances', (tester) async {
      final h = await setup(tester);
      await eco(h);
      await h.pumpScreen(tester, const WalletsScreen());
      expect(find.text('EcoCash'), findsOneWidget);
      expect(find.text(r'$40.00'), findsOneWidget);
      expect(find.text('ZiG 350.00'), findsWidgets);
    });

    testWidgets('hero_shows_usd_and_zig_totals', (tester) async {
      final h = await setup(tester);
      await h.prefs.setString('rates_json', '{"ZWG":25.0}');
      await h.prefs.setString('rates_at', DateTime(2026, 11, 10, 8).toIso8601String());
      await eco(h);
      await h.pumpScreen(tester, const WalletsScreen());
      String text(String key) =>
          tester.widget<Text>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)).first).data!;
      expect(text('total_usd'), r'$140.00', reason: r'$100 eco + $0 cash + $40 EcoCash');
      expect(tester.widget<Text>(find.byKey(const Key('total_zig'))).data, 'ZiG 350.00');
      expect(tester.widget<Text>(find.byKey(const Key('total_all'))).data, r"About $154.00 in all at today's rate");
    });

    testWidgets('usd_only_wallet_shows_no_zig_line', (tester) async {
      final h = await setup(tester);
      await h.pumpScreen(tester, const WalletsScreen());
      expect(find.byKey(const Key('total_zig')), findsNothing);
      expect(find.textContaining('ZiG'), findsNothing);
    });

    Future<void> openEdit(WidgetTester tester, String name) async {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('edit_wallet')));
      await tester.pumpAndSettle();
    }

    testWidgets('edit_wallet_sets_balance_now', (tester) async {
      final h = await setup(tester);
      await TransactionRepository(h.db).add(testTxn('x', TxnType.expense, 'cash', amount: 300));
      await h.pumpScreen(tester, const WalletsScreen());
      await openEdit(tester, 'cash');
      await fill(tester, 'ew_balance_USD', '75.00');
      await tester.tap(find.byKey(const Key('ew_save')));
      await tester.pumpAndSettle();
      expect((await balances(h))['cash'], 7500);
      expect(await TransactionRepository(h.db).byId('x'), isNotNull, reason: 'spending stays in History');
    });

    testWidgets('edit_wallet_adds_zig_balance', (tester) async {
      final h = await setup(tester);
      await h.pumpScreen(tester, const WalletsScreen());
      await openEdit(tester, 'eco');
      await tester.tap(find.byKey(const Key('ew_add_ZWG')));
      await tester.pump();
      await fill(tester, 'ew_balance_ZWG', '100');
      await tester.tap(find.byKey(const Key('ew_save')));
      await tester.pumpAndSettle();
      final rows = (await AccountRepository(h.db).listWithBalances()).where((a) => a.account.name == 'eco').toList();
      expect([for (final r in rows) r.account.currency], ['USD', 'ZWG']);
      expect(rows.every((r) => r.account.walletId == 'eco'), isTrue);
      expect(rows.last.balanceCents, 10000);
      expect(rows.last.account.tariff, TariffType.ecocashZig);
    });

    testWidgets('edit_wallet_renames_it', (tester) async {
      final h = await setup(tester);
      await h.pumpScreen(tester, const WalletsScreen());
      await openEdit(tester, 'eco');
      await fill(tester, 'ew_name', 'My EcoCash');
      await tester.tap(find.byKey(const Key('ew_save')));
      await tester.pumpAndSettle();
      expect((await AccountRepository(h.db).listWithBalances()).first.account.name, 'My EcoCash');
    });

    testWidgets('add_wallet_holds_usd_and_zig', (tester) async {
      final h = await setup(tester);
      await h.pumpScreen(tester, const WalletsScreen());
      await tester.tap(find.byKey(const Key('add_wallet')));
      await tester.pumpAndSettle();
      await fill(tester, 'wallet_name', 'OneMoney');
      await tester.tap(find.byKey(const Key('wtype_mobile_money')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('wholds_both')));
      await tester.pump();
      await fill(tester, 'wallet_opening_USD', '10');
      await fill(tester, 'wallet_opening_ZWG', '200');
      await tester.tap(find.byKey(const Key('wallet_save')));
      await tester.pumpAndSettle();
      final rows = (await AccountRepository(h.db).listWithBalances()).where((a) => a.account.name == 'OneMoney').toList();
      expect([for (final r in rows) (r.account.currency, r.balanceCents, r.account.tariff)],
          [('USD', 1000, TariffType.ecocashUsd), ('ZWG', 20000, TariffType.ecocashZig)]);
      expect(rows[0].account.walletId, rows[1].account.walletId);
      expect(rows[0].account.walletId, isNotNull);
    });
  });

  group('amounts show the picked currency', () {
    Future<TestHarness> open(WidgetTester tester, MoneyMovementSheet sheet) async {
      final h = await TestHarness.create(tester);
      for (final name in ['EcoCash', 'Bank']) {
        await AccountRepository(h.db).createWallet(
            name: name, accountType: 'mobile_money', openingByCurrency: {'USD': 1000, 'ZWG': 1000}, now: DateTime(2026, 1, 3));
      }
      await h.pumpScreen(tester, Scaffold(body: sheet));
      return h;
    }

    String? prefix(WidgetTester tester, String key) => tester.widget<DTextField>(find.byKey(Key(key))).prefix;

    testWidgets('income_into_zig_says_zig', (tester) async {
      await open(tester, const MoneyMovementSheet.income());
      expect(prefix(tester, 'mm_amount'), r'$ ');
      await tester.tap(find.byKey(const Key('to_cur_ZWG')));
      await tester.pumpAndSettle();
      expect(prefix(tester, 'mm_amount'), 'ZiG ');
    });

    testWidgets('transfer_from_zig_says_zig_for_amount_and_fee', (tester) async {
      await open(tester, const MoneyMovementSheet.transfer());
      await tester.tap(find.byKey(const Key('from_cur_ZWG')));
      await tester.pumpAndSettle();
      expect((prefix(tester, 'mm_amount'), prefix(tester, 'mm_fee')), ('ZiG ', 'ZiG '));
    });
  });

  testWidgets('double_tapping_add_wallet_makes_one', (tester) async {
    final h = await TestHarness.create(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    await tester.tap(find.byKey(const Key('add_wallet')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('wallet_name')), 'CBZ');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('wallet_save')));
    await tester.pumpAndSettle();
    // Both taps land before the first save is done, as on a slow phone.
    final save = tester.widget<ElevatedButton>(find.byKey(const Key('wallet_save'))).onPressed!;
    save();
    save();
    await tester.pumpAndSettle();
    expect(await AccountRepository(h.db).listWithBalances(), hasLength(1));
  });
}
