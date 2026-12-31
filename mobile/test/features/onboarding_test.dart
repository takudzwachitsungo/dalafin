import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/quick_spend_repository.dart';
import 'package:dalafin/data/recurring_repository.dart';
import 'package:dalafin/data/settings_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/recurring.dart';
import '../helpers/test_app.dart';

Future<void> enter(WidgetTester tester, String key, String value) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.enterText(find.byKey(Key(key)), value);
  await tester.pump();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> next(WidgetTester tester) => tapKey(tester, 'onboarding_next');
Future<void> skip(WidgetTester tester) => tapKey(tester, 'onboarding_skip');
Future<void> finish(WidgetTester tester) => tapKey(tester, 'onboarding_finish');

bool nextEnabled(WidgetTester tester) =>
    tester.widget<ElevatedButton>(find.byKey(const Key('onboarding_next'))).onPressed != null;

/// What the DTextField keyed [key] holds.
String fieldText(WidgetTester tester, String key) => tester
    .widget<TextField>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)))
    .controller!
    .text;

/// From the plan page to Home, skipping the reminder.
Future<void> planToHome(WidgetTester tester) async {
  await next(tester);
  await skip(tester);
  await finish(tester);
}

Future<List<AccountWithBalance>> accountsOf(TestHarness h) => AccountRepository(h.db).listWithBalances();

void main() {
  final today = DateTime(2026, 11, 10, 12); // a Tuesday

  testWidgets('fresh_install_shows_onboarding', (tester) async {
    final h = await TestHarness.create(tester);
    await h.pumpApp(tester);
    expect(find.byKey(const Key('onboarding')), findsOneWidget);
    expect(find.text('How much do you have right now?'), findsOneWidget);
  });

  testWidgets('plan_income_required', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    await next(tester);
    await skip(tester); // income
    await skip(tester); // bills
    expect(nextEnabled(tester), isFalse);
    await enter(tester, 'income_field', '600');
    expect(nextEnabled(tester), isTrue);
  });

  testWidgets('completing_onboarding_creates_wallets_and_limit', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    await next(tester);
    await skip(tester); // income
    await skip(tester); // bills
    await enter(tester, 'income_field', '600');
    await enter(tester, 'fixed_field', '150');
    await enter(tester, 'savings_field', '0');
    await next(tester);
    await skip(tester); // reminder

    expect(find.text(r'$15.00'), findsOneWidget, reason: 'Nov has 30 days: 450/30');
    await finish(tester);

    expect(find.byKey(const Key('onboarding')), findsNothing);
    expect(find.byKey(const Key('nav_home')), findsOneWidget);
    final settings = SettingsRepository(h.prefs).load();
    expect(settings.onboarded, isTrue);
    expect(settings.monthlyIncomeCents, 60000);
    expect(settings.fixedExpensesCents, 15000);
    expect(settings.startDate, DateTime(2026, 11, 10));
    expect((await accountsOf(h)).map((w) => (w.account.name, w.account.currency)),
        [('Cash', 'USD'), ('EcoCash', 'USD'), ('Bank', 'USD')]);
  });

  testWidgets('money_now_creates_dual_ecocash_wallet', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    await enter(tester, 'ob_ecocash_USD', '40');
    await enter(tester, 'ob_ecocash_ZWG', '350');
    await next(tester);
    await skip(tester); // income
    await skip(tester); // bills
    await enter(tester, 'income_field', '600');
    await planToHome(tester);

    final eco = [for (final a in await accountsOf(h)) if (a.account.name == 'EcoCash') a];
    expect(eco.map((a) => (a.account.currency, a.balanceCents, a.account.tariff)), [
      ('USD', 4000, TariffType.ecocashUsd),
      ('ZWG', 35000, TariffType.ecocashZig),
    ]);
    expect(eco[0].account.walletId, isNotNull);
    expect(eco[0].account.walletId, eco[1].account.walletId);
  });

  testWidgets('usd_only_wallet_gets_no_zig_balance', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    await enter(tester, 'ob_cash_USD', '25');
    await tapKey(tester, 'ob_wallet_bank'); // no bank account
    await next(tester);
    await skip(tester); // income
    await skip(tester); // bills
    await enter(tester, 'income_field', '600');
    await planToHome(tester);
    expect((await accountsOf(h)).map((a) => (a.account.name, a.account.currency, a.balanceCents)),
        [('Cash', 'USD', 2500), ('EcoCash', 'USD', 0)]);
  });

  testWidgets('money_now_needs_a_wallet_and_readable_amounts', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    await enter(tester, 'ob_cash_USD', '1,200');
    expect(nextEnabled(tester), isFalse, reason: 'better to ask than to save it as 0');
    await enter(tester, 'ob_cash_USD', '1200');
    expect(nextEnabled(tester), isTrue);
    for (final w in ['cash', 'ecocash', 'bank']) {
      await tapKey(tester, 'ob_wallet_$w');
    }
    expect(nextEnabled(tester), isFalse);
  });

  testWidgets('salary_rule_starts_tomorrow_and_prefills_plan', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    await enter(tester, 'ob_bank_USD', '80');
    await next(tester);
    await tapKey(tester, 'ob_add_income');
    expect(nextEnabled(tester), isFalse, reason: 'an income needs an amount');
    await enter(tester, 'ob_inc_amount_0', '600');
    await tapKey(tester, 'ob_inc_wallet_0_bank');
    await next(tester);
    await skip(tester); // bills
    expect(fieldText(tester, 'income_field'), '600.00');
    await planToHome(tester);

    final rule = (await RecurringRepository(h.db).list()).single;
    final bank = (await accountsOf(h)).firstWhere((a) => a.account.name == 'Bank');
    expect(rule.type, RecurringType.income);
    expect(rule.title, 'Salary');
    expect((rule.amountCents, rule.repeat, rule.monthDay), (60000, Repeat.monthly, 10));
    expect(rule.accountId, bank.account.id);
    expect(rule.startDay, DateTime(2026, 11, 11));
    expect(bank.balanceCents, 8000, reason: "today's pay is already in what they typed");
    expect(await TransactionRepository(h.db).inRange(DateTime(2026, 11, 1), DateTime(2026, 12, 1)), isEmpty);
    expect(SettingsRepository(h.prefs).load().monthlyIncomeCents, 60000);
  });

  testWidgets('weekly_income_prefills_monthly_equivalent', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    await next(tester);
    await tapKey(tester, 'ob_add_income');
    await enter(tester, 'ob_inc_title_0', 'Market stall');
    await enter(tester, 'ob_inc_amount_0', '100');
    await tapKey(tester, 'ob_inc_rep_0_weekly');
    await tapKey(tester, 'ob_inc_wd_0_5');
    await next(tester);
    await skip(tester); // bills
    expect(fieldText(tester, 'income_field'), '433.33');
    await planToHome(tester);
    final rule = (await RecurringRepository(h.db).list()).single;
    expect((rule.title, rule.repeat, rule.weekday), ('Market stall', Repeat.weekly, DateTime.friday));
  });

  testWidgets('typed_plan_income_is_kept', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    await next(tester);
    await tapKey(tester, 'ob_add_income');
    await enter(tester, 'ob_inc_amount_0', '600');
    await next(tester);
    await skip(tester); // bills
    await enter(tester, 'income_field', '700');
    await tapKey(tester, 'onboarding_back');
    await tapKey(tester, 'onboarding_back');
    await enter(tester, 'ob_inc_amount_0', '650');
    await next(tester);
    await skip(tester); // bills
    expect(fieldText(tester, 'income_field'), '700');
  });

  testWidgets('removed_or_skipped_income_is_not_saved', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    await next(tester);
    await tapKey(tester, 'ob_add_income');
    await enter(tester, 'ob_inc_amount_0', '600');
    await tapKey(tester, 'ob_add_income');
    await enter(tester, 'ob_inc_amount_1', '50');
    await tapKey(tester, 'ob_inc_remove_0');
    expect(fieldText(tester, 'ob_inc_amount_0'), '50', reason: 'the other one stays');
    await skip(tester); // income
    await skip(tester); // bills
    expect(fieldText(tester, 'income_field'), isEmpty);
    await enter(tester, 'income_field', '600');
    await planToHome(tester);
    expect(await RecurringRepository(h.db).list(), isEmpty);
  });

  testWidgets('zig_income_uses_the_rate_and_adds_a_zig_balance', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    h.rates.perUsd = {'ZWG': 25};
    await h.pumpApp(tester);
    await next(tester);
    await tapKey(tester, 'ob_add_income');
    await enter(tester, 'ob_inc_amount_0', '5000');
    await tapKey(tester, 'ob_inc_cur_0_ZWG');
    await tapKey(tester, 'ob_inc_wallet_0_bank');
    await next(tester);
    await skip(tester); // bills
    expect(fieldText(tester, 'income_field'), '200.00', reason: 'rates are fetched during Get started');
    expect(find.byKey(const Key('ob_no_zig_rate')), findsNothing);
    await planToHome(tester);

    final rule = (await RecurringRepository(h.db).list()).single;
    final bank = [for (final a in await accountsOf(h)) if (a.account.name == 'Bank') a.account];
    expect(bank.map((a) => a.currency), ['USD', 'ZWG']);
    expect(rule.accountId, bank[1].id);
    expect(bank[0].walletId, bank[1].walletId);
  });

  testWidgets('zig_income_without_rate_is_left_out_and_says_so', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    await next(tester);
    await tapKey(tester, 'ob_add_income');
    await enter(tester, 'ob_inc_amount_0', '600');
    await tapKey(tester, 'ob_add_income');
    await enter(tester, 'ob_inc_amount_1', '5000');
    await tapKey(tester, 'ob_inc_cur_1_ZWG');
    await next(tester);
    await skip(tester); // bills
    expect(fieldText(tester, 'income_field'), '600.00');
    expect(tester.widget<Text>(find.byKey(const Key('ob_no_zig_rate'))).data,
        contains("No ZiG rate yet, so ZiG income isn't included"));
  });

  testWidgets('onboarding_has_no_first_spend_step', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    expect(find.text('1 of 6'), findsOneWidget);
    await next(tester);
    await skip(tester); // income
    await skip(tester); // bills
    await enter(tester, 'income_field', '600');
    await next(tester);
    expect(find.text('When should Dalafin remind you?'), findsOneWidget);
    await tapKey(tester, 'tour_rem_1930');
    await next(tester);
    expect(find.text('6 of 6'), findsOneWidget);
    await finish(tester);

    expect(await TransactionRepository(h.db).inRange(DateTime(2026, 11, 10), DateTime(2026, 11, 11)), isEmpty);
    expect(h.reminders.log, ['daily 19:30']);
    expect(h.prefs.getString('reminder_time'), '19:30');
  });

  testWidgets('home_has_no_checklist_after_tour', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    await next(tester);
    await skip(tester); // income
    await skip(tester); // bills
    await enter(tester, 'income_field', '600');
    await planToHome(tester);
    expect(find.byKey(const Key('nav_home')), findsOneWidget);
    expect(find.byKey(const Key('get_started')), findsNothing);
    expect(h.reminders.log, isEmpty);
  });

  /// From the start to the bills page, skipping income.
  Future<TestHarness> atBills(WidgetTester tester, {Map<String, double> rates = const {}}) async {
    final h = await TestHarness.create(tester, now: today);
    h.rates.perUsd = rates;
    await h.pumpApp(tester);
    await next(tester);
    await skip(tester);
    expect(find.text('Your bills and everyday spends'), findsOneWidget);
    return h;
  }

  Future<void> addNetflix(WidgetTester tester, {String? currency}) async {
    await tapKey(tester, 'ob_add_bill');
    await tapKey(tester, 'bill_svc_netflix');
    await tapKey(tester, 'bill_plan_standard');
    if (currency != null) await tapKey(tester, 'bill_cur_$currency');
    await tapKey(tester, 'bill_save');
  }

  testWidgets('bills_step_prefills_fixed_bills_and_creates_fixed_rules', (tester) async {
    final h = await atBills(tester);
    await addNetflix(tester);
    expect(find.text('Netflix Standard'), findsOneWidget);
    await next(tester);
    expect(fieldText(tester, 'fixed_field'), '7.99');
    await enter(tester, 'income_field', '600');
    await planToHome(tester);

    final r = (await RecurringRepository(h.db).list()).single;
    expect((r.type, r.fixed, r.amountCents, r.planCents), (RecurringType.expense, true, 799, 799));
    expect((r.note, r.category, r.repeat, r.monthDay), ('Netflix Standard', 'Entertainment', Repeat.monthly, 10));
    expect(r.startDay, DateTime(2026, 11, 11));
    final cash = (await accountsOf(h)).firstWhere((a) => a.account.name == 'Cash');
    expect(r.accountId, cash.account.id, reason: 'the first wallet');
    expect(SettingsRepository(h.prefs).load().fixedExpensesCents, 799, reason: 'counted once');
    expect(await TransactionRepository(h.db).inRange(DateTime(2026), DateTime(2027)), isEmpty);
  });

  testWidgets('removed_bill_leaves_the_plan', (tester) async {
    final h = await atBills(tester);
    await addNetflix(tester);
    await tapKey(tester, 'ob_bill_remove_0');
    expect(find.text('Netflix Standard'), findsNothing);
    await next(tester);
    expect(fieldText(tester, 'fixed_field'), isEmpty);
    await enter(tester, 'income_field', '600');
    await planToHome(tester);
    expect(await RecurringRepository(h.db).list(), isEmpty);
  });

  testWidgets('typed_fixed_bills_are_kept', (tester) async {
    final h = await atBills(tester);
    await addNetflix(tester);
    await next(tester);
    await enter(tester, 'fixed_field', '180');
    await enter(tester, 'income_field', '600');
    await planToHome(tester);
    expect(SettingsRepository(h.prefs).load().fixedExpensesCents, 18000);
  });

  testWidgets('zig_bill_goes_to_a_zig_balance', (tester) async {
    final h = await atBills(tester, rates: {'ZWG': 25});
    await addNetflix(tester, currency: 'ZWG');
    await next(tester);
    expect(fieldText(tester, 'fixed_field'), '7.99', reason: 'back in USD for the plan');
    await enter(tester, 'income_field', '600');
    await planToHome(tester);
    final r = (await RecurringRepository(h.db).list()).single;
    final zig = (await accountsOf(h)).firstWhere((a) => a.account.currency == 'ZWG');
    expect((r.accountId, r.amountCents, r.planCents), (zig.account.id, 19975, 799));
    expect(zig.account.name, 'Cash');
  });

  testWidgets('zig_bill_without_rate_is_left_out_and_says_so', (tester) async {
    final h = await atBills(tester);
    await tapKey(tester, 'ob_add_bill');
    await tester.scrollUntilVisible(find.byKey(const Key('bill_svc_zesa')), 200,
        scrollable: find.descendant(of: find.byKey(const PageStorageKey('bill_list')), matching: find.byType(Scrollable)).first);
    await tapKey(tester, 'bill_svc_zesa');
    await tapKey(tester, 'bill_cur_ZWG');
    await enter(tester, 'bill_amount', '500');
    await tapKey(tester, 'bill_save');
    await next(tester);
    expect(fieldText(tester, 'fixed_field'), isEmpty);
    expect(tester.widget<Text>(find.byKey(const Key('ob_no_zig_rate_bills'))).data,
        contains("No ZiG rate yet, so ZiG bills aren't included"));
    await enter(tester, 'income_field', '600');
    await planToHome(tester);
    expect((await RecurringRepository(h.db).list()).single.planCents, 0);
  });

  testWidgets('everyday_spends_become_quick_spends', (tester) async {
    final h = await atBills(tester);
    await tapKey(tester, 'ob_qs_0');
    await tapKey(tester, 'ob_qs_1');
    expect((fieldText(tester, 'ob_qs_amount_0'), fieldText(tester, 'ob_qs_amount_1')), ('1.00', '3.00'));
    await enter(tester, 'ob_qs_amount_1', '');
    expect(nextEnabled(tester), isFalse, reason: 'a quick spend needs a price');
    await enter(tester, 'ob_qs_amount_1', '3.50');
    await next(tester);
    await enter(tester, 'income_field', '600');
    await planToHome(tester);

    final quick = await QuickSpendRepository(h.db).list();
    expect(quick.map((q) => (q.label, q.amountCents, q.category)),
        [('Kombi', 100, 'Transport'), ('Lunch', 350, 'Food & Dining')]);
    final cash = (await accountsOf(h)).firstWhere((a) => a.account.name == 'Cash');
    expect(quick.map((q) => q.accountId).toSet(), {cash.account.id});
    expect(find.text(r'Kombi $1.00'), findsOneWidget, reason: 'ready on Home');
  });

  testWidgets('bills_step_can_be_skipped', (tester) async {
    final h = await atBills(tester);
    await addNetflix(tester);
    await tapKey(tester, 'ob_qs_0');
    await skip(tester);
    expect(fieldText(tester, 'fixed_field'), isEmpty);
    await enter(tester, 'income_field', '600');
    await planToHome(tester);
    expect(await RecurringRepository(h.db).list(), isEmpty);
    expect(await QuickSpendRepository(h.db).list(), isEmpty);
  });

  testWidgets('get_started_checks_for_new_bill_prices', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    expect(h.bills.calls, 1);
  });

  testWidgets('bill_added_after_typing_the_figure_moves_it', (tester) async {
    final h = await atBills(tester);
    await next(tester);
    await enter(tester, 'fixed_field', '300');
    await tapKey(tester, 'onboarding_back');
    await addNetflix(tester);
    await next(tester);
    expect(fieldText(tester, 'fixed_field'), '307.99');
    expect(find.text(r'Includes $7.99 for the bills you picked.'), findsOneWidget);
    await tapKey(tester, 'onboarding_back');
    await tapKey(tester, 'ob_bill_remove_0');
    await addNetflix(tester);
    await next(tester);
    expect(fieldText(tester, 'fixed_field'), '307.99', reason: 'swapped, not added twice');
    await enter(tester, 'income_field', '600');
    await planToHome(tester);
    expect(SettingsRepository(h.prefs).load().fixedExpensesCents, 30799);
  });

  testWidgets('skipping_bills_takes_them_out_of_a_typed_figure', (tester) async {
    await atBills(tester);
    await addNetflix(tester);
    await next(tester);
    await enter(tester, 'fixed_field', '100');
    await tapKey(tester, 'onboarding_back');
    await skip(tester);
    expect(fieldText(tester, 'fixed_field'), '92.01');
  });

  testWidgets('bills_from_ecocash_include_their_fees', (tester) async {
    final h = await TestHarness.create(tester, now: today);
    await h.pumpApp(tester);
    await tapKey(tester, 'ob_wallet_cash');
    await next(tester);
    await skip(tester);
    await tapKey(tester, 'ob_add_bill');
    await tapKey(tester, 'bill_svc_netflix');
    await tapKey(tester, 'bill_plan_standard');
    await enter(tester, 'bill_amount', '300');
    await tapKey(tester, 'bill_save');
    await next(tester);
    expect(fieldText(tester, 'fixed_field'), '312.30');
    await enter(tester, 'income_field', '600');
    await planToHome(tester);
    expect((await RecurringRepository(h.db).list()).single.planCents, 31230);
  });

  testWidgets('setup_that_fails_halfway_saves_nothing_and_can_be_retried', (tester) async {
    final h = await atBills(tester);
    await addNetflix(tester);
    await next(tester);
    await enter(tester, 'income_field', '600');
    await next(tester);
    await skip(tester);
    final db = await h.db.db;
    await db.execute("CREATE TRIGGER no_rules BEFORE INSERT ON recurring BEGIN SELECT RAISE(ABORT, 'disk full'); END");
    try {
      await finish(tester);
      expect(await accountsOf(h), isEmpty, reason: 'no wallets left behind to double up');
      expect(find.byKey(const Key('onboarding')), findsOneWidget);
      expect(find.text("Couldn't save your setup. Try again."), findsOneWidget);
    } finally {
      await db.execute('DROP TRIGGER no_rules');
    }
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await finish(tester);
    expect(find.byKey(const Key('nav_home')), findsOneWidget);
    expect((await accountsOf(h)).map((a) => a.account.name), ['Cash', 'EcoCash', 'Bank']);
    expect(await RecurringRepository(h.db).list(), hasLength(1));
  });
}
