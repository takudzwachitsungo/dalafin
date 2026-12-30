import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/money/rates.dart';
import 'package:dalafin/core/providers.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart' show TariffType;
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/recurring_repository.dart';
import 'package:dalafin/data/settings_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/recurring.dart';
import 'package:dalafin/features/log_spend/presentation/screens/log_spend_screen.dart';
import 'package:dalafin/features/recurring/recurring.dart';
import 'package:dalafin/features/recurring/recurring_actions.dart';
import 'package:dalafin/features/recurring/recurring_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

final now = DateTime(2026, 11, 10, 12); // a Tuesday

Future<TestHarness> setup(WidgetTester tester) async {
  final h = await TestHarness.create(tester,
      now: now,
      settings: BudgetSettings(monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 11, 1)));
  await AccountRepository(h.db).create(testAccount('cash', opening: 50000));
  return h;
}

Future<List<Txn>> allTxns(TestHarness h) => TransactionRepository(h.db).inRange(DateTime(2026, 1, 1), DateTime(2027, 1, 1));

RecurringRule transport({DateTime? lastRun, String account = 'cash'}) => RecurringRule(
      id: 'r1',
      amountCents: 200,
      category: 'Transport',
      note: 'Kombi',
      accountId: account,
      repeat: Repeat.daily,
      startDay: DateTime(2026, 11, 1),
      lastRunDay: lastRun,
    );

/// Each read answers later than the one before, so a second tap can read before the
/// first has finished and act after it.
class _SlowReads extends RecurringRepository {
  _SlowReads(super.app);
  int _reads = 0;

  @override
  Future<RecurringRule?> byId(String id) async {
    final wait = 2000 * _reads++;
    final r = await super.byId(id);
    for (var i = 0; i < wait; i++) {
      await null;
    }
    return r;
  }
}

void main() {
  testWidgets('log_spend_repeat_daily_saves_a_rule', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    await tester.tap(find.byKey(const Key('key_2')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('log_repeat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('repeat_daily')));
    await tester.pumpAndSettle();
    expect(find.text('Every day'), findsOneWidget);
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();

    final rules = await RecurringRepository(h.db).list();
    expect(rules, hasLength(1));
    expect(rules.single.repeat, Repeat.daily);
    expect(rules.single.amountCents, 200);
    expect(rules.single.lastRunDay, DateTime(2026, 11, 10), reason: "today's spend was just logged");
    expect(await allTxns(h), hasLength(1));
  });

  testWidgets('repeat_monthly_uses_todays_date', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LogSpendScreen());
    await tester.tap(find.byKey(const Key('key_9')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('log_repeat')));
    await tester.pumpAndSettle();
    expect(find.text('Every Tuesday'), findsOneWidget);
    expect(find.text('Every month on the 10th'), findsOneWidget);
    await tester.tap(find.byKey(const Key('repeat_monthly')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    final rule = (await RecurringRepository(h.db).list()).single;
    expect(rule.repeat, Repeat.monthly);
    expect(rule.monthDay, 10);
  });

  testWidgets('due_rules_log_on_open_with_fees_and_undo', (tester) async {
    final h = await setup(tester);
    await AccountRepository(h.db).create(testAccount('eco', tariff: TariffType.ecocashUsd));
    await RecurringRepository(h.db).create(transport(lastRun: DateTime(2026, 11, 7), account: 'eco'));
    await h.pumpApp(tester);
    await tester.pumpAndSettle();

    final txns = await allTxns(h);
    expect(txns.map((t) => DateTime(t.occurredAt.year, t.occurredAt.month, t.occurredAt.day)).toSet(),
        {DateTime(2026, 11, 8), DateTime(2026, 11, 9), DateTime(2026, 11, 10)});
    expect(txns.every((t) => t.category == 'Transport' && t.note == 'Kombi' && t.amountCents == 200), isTrue);
    expect(txns.first.feeCents, 0, reason: r'EcoCash charges nothing on $5 or less');
    expect(txns.first.kind, 'merchant');
    expect((await RecurringRepository(h.db).list()).single.lastRunDay, DateTime(2026, 11, 10));
    expect(find.textContaining('Logged Kombi'), findsOneWidget);
    expect(find.textContaining('×3'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(await allTxns(h), isEmpty);
    expect((await RecurringRepository(h.db).list()).single.lastRunDay, DateTime(2026, 11, 10),
        reason: 'undo does not log them again next time');
  });

  testWidgets('nothing_logged_when_up_to_date', (tester) async {
    final h = await setup(tester);
    await RecurringRepository(h.db).create(transport(lastRun: DateTime(2026, 11, 10)));
    await h.pumpApp(tester);
    await tester.pumpAndSettle();
    expect(await allTxns(h), isEmpty);
    expect(find.textContaining('Logged'), findsNothing);
  });

  testWidgets('profile_opens_recurring_to_pause_and_delete', (tester) async {
    final h = await setup(tester);
    await RecurringRepository(h.db).create(transport(lastRun: DateTime(2026, 11, 10)));
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('nav_profile')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('set_recurring')), 200);
    expect(find.text('1 active'), findsOneWidget);
    await tester.tap(find.byKey(const Key('set_recurring')));
    await tester.pumpAndSettle();
    expect(find.byType(RecurringScreen), findsOneWidget);
    expect(find.text('Kombi'), findsOneWidget);
    expect(find.textContaining('Every day'), findsOneWidget);

    await tester.tap(find.byKey(const Key('rec_pause_r1')));
    await tester.pumpAndSettle();
    expect((await RecurringRepository(h.db).list()).single.paused, isTrue);

    await tester.tap(find.byKey(const Key('rec_delete_r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dialog_confirm')));
    await tester.pumpAndSettle();
    expect(await RecurringRepository(h.db).list(), isEmpty);
    expect(find.byKey(const Key('rec_empty')), findsOneWidget);
  });

  RecurringRule salary({String account = 'cash', DateTime? lastRun}) => RecurringRule(
        id: 'pay',
        type: RecurringType.income,
        amountCents: 60000,
        category: 'Income',
        note: 'Salary',
        accountId: account,
        repeat: Repeat.monthly,
        monthDay: 10,
        startDay: DateTime(2026, 11, 1),
        lastRunDay: lastRun,
      );

  testWidgets('income_rule_logs_income_into_its_balance_without_fee', (tester) async {
    final h = await setup(tester);
    final accounts = AccountRepository(h.db);
    await accounts.create(testAccount('eco', tariff: TariffType.ecocashUsd, opening: 1000));
    await RecurringRepository(h.db).create(salary(account: 'eco'));
    await h.pumpApp(tester);
    await tester.pumpAndSettle();

    final t = (await allTxns(h)).single;
    expect(t.type, TxnType.income);
    expect(t.accountId, 'eco');
    expect(t.amountCents, 60000);
    expect(t.feeCents, 0);
    expect(t.category, isNull);
    expect(t.note, 'Salary');
    final eco = (await accounts.listWithBalances()).firstWhere((a) => a.account.id == 'eco');
    expect(eco.balanceCents, 61000);
    expect(find.textContaining(r'Added Salary $600.00'), findsOneWidget);
  });

  testWidgets('add_income_sheet_creates_rule_starting_tomorrow', (tester) async {
    final h = await TestHarness.create(tester,
        now: DateTime(2026, 12, 29, 12),
        settings: BudgetSettings(monthlyIncomeCents: 60000, onboarded: true, startDate: DateTime(2026, 12, 1)));
    await AccountRepository(h.db).create(testAccount('cash', opening: 50000));
    await h.pumpScreen(tester, const RecurringScreen());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rec_add_income')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ir_amount')), '600');
    await tester.enterText(find.byKey(const Key('ir_day')), '29');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ir_save')));
    await tester.tap(find.byKey(const Key('ir_save')));
    await tester.pumpAndSettle();

    final r = (await RecurringRepository(h.db).list()).single;
    expect(r.type, RecurringType.income);
    expect(r.title, 'Salary', reason: 'an empty name becomes Salary');
    expect(r.amountCents, 60000);
    expect(r.repeat, Repeat.monthly);
    expect(r.monthDay, 29);
    expect(r.accountId, 'cash');
    expect(r.startDay, DateTime(2026, 12, 30));
    expect(await allTxns(h), isEmpty, reason: "today's pay is already in the balance they entered");
    expect(find.text('Salary'), findsOneWidget);
  });

  testWidgets('add_income_sheet_weekly_picks_a_weekday', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const RecurringScreen());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rec_add_income')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ir_title')), 'Piece job');
    await tester.enterText(find.byKey(const Key('ir_amount')), '50');
    await tester.tap(find.byKey(const Key('ir_rep_weekly')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ir_wd_5')));
    await tester.tap(find.byKey(const Key('ir_wd_5')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ir_save')));
    await tester.tap(find.byKey(const Key('ir_save')));
    await tester.pumpAndSettle();
    final r = (await RecurringRepository(h.db).list()).single;
    expect((r.title, r.repeat, r.weekday), ('Piece job', Repeat.weekly, DateTime.friday));
  });

  testWidgets('add_income_sheet_wants_a_real_day', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const RecurringScreen());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rec_add_income')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ir_amount')), '600');
    await tester.enterText(find.byKey(const Key('ir_day')), '32');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ir_save')));
    await tester.tap(find.byKey(const Key('ir_save')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(await RecurringRepository(h.db).list(), isEmpty);
  });

  testWidgets('recurring_screen_groups_income_and_spending', (tester) async {
    final h = await setup(tester);
    final repo = RecurringRepository(h.db);
    await repo.create(transport(lastRun: DateTime(2026, 11, 10)));
    await h.pumpScreen(tester, const RecurringScreen());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rec_income_header')), findsNothing);
    expect(find.byKey(const Key('rec_spending_header')), findsOneWidget);

    await repo.create(salary(lastRun: DateTime(2026, 11, 10)));
    await tester.pumpWidget(const SizedBox()); // drop the cached rules
    await h.pumpScreen(tester, const RecurringScreen());
    await tester.pumpAndSettle();
    final income = tester.getTopLeft(find.byKey(const Key('rec_income_header'))).dy;
    final pay = tester.getTopLeft(find.byKey(const Key('recurring_pay'))).dy;
    final spending = tester.getTopLeft(find.byKey(const Key('rec_spending_header'))).dy;
    final kombi = tester.getTopLeft(find.byKey(const Key('recurring_r1'))).dy;
    expect(income < pay && pay < spending && spending < kombi, isTrue);
  });

  group('fixed bills', () {
    RecurringRule bill({String id = 'spotify', int cents = 579, String account = 'cash'}) => RecurringRule(
          id: id,
          amountCents: cents,
          category: 'Entertainment',
          note: 'Spotify Family',
          accountId: account,
          repeat: Repeat.monthly,
          monthDay: 10,
          startDay: DateTime(2026, 11, 1),
          fixed: true,
        );

    /// Fixed bills in the plan start at [fixed].
    Future<(TestHarness, ProviderContainer)> open(WidgetTester tester, {int fixed = 0}) async {
      final h = await TestHarness.create(tester,
          now: now,
          settings: BudgetSettings(
              monthlyIncomeCents: 60000, fixedExpensesCents: fixed, onboarded: true, startDate: DateTime(2026, 11, 1)));
      await AccountRepository(h.db).create(testAccount('cash', opening: 50000));
      final c = ProviderContainer(overrides: h.overrides);
      addTearDown(c.dispose);
      return (h, c);
    }

    int planFixed(ProviderContainer c) => c.read(settingsProvider).fixedExpensesCents;
    Future<RecurringRule> only(TestHarness h) async => (await RecurringRepository(h.db).list()).single;

    testWidgets('adding_a_fixed_bill_adds_its_monthly_cost_to_the_plan', (tester) async {
      final (h, c) = await open(tester);
      final before = c.read(dataVersionProvider);
      expect(await c.read(recurringActionsProvider).addRule(bill()), 579);
      expect(planFixed(c), 579);
      expect((await only(h)).planCents, 579);
      expect(c.read(dataVersionProvider), greaterThan(before));
    });

    testWidgets('a_rule_that_is_not_fixed_leaves_the_plan_alone', (tester) async {
      final (h, c) = await open(tester, fixed: 15000);
      expect(await c.read(recurringActionsProvider).addRule(transport()), 0);
      await c.read(recurringActionsProvider).setPaused(await only(h), true);
      await c.read(recurringActionsProvider).deleteRule(await only(h));
      expect(planFixed(c), 15000);
    });

    testWidgets('zig_bill_converts_at_todays_rate', (tester) async {
      final (h, c) = await open(tester);
      h.rates.perUsd = {'ZWG': 25};
      await c.read(ratesProvider.notifier).refreshIfStale();
      await AccountRepository(h.db).create(testAccount('zig').copyWith(currency: 'ZWG'));
      expect(await c.read(recurringActionsProvider).addRule(bill(cents: 25000, account: 'zig')), 1000);
      expect(planFixed(c), 1000);
      expect((await only(h)).planCents, 1000);
    });

    testWidgets('zig_bill_without_rate_adds_nothing', (tester) async {
      final (h, c) = await open(tester, fixed: 200);
      await AccountRepository(h.db).create(testAccount('zig').copyWith(currency: 'ZWG'));
      expect(await c.read(recurringActionsProvider).addRule(bill(cents: 25000, account: 'zig')), isNull);
      expect(planFixed(c), 200);
      expect((await only(h)).planCents, 0, reason: 'the bill is still saved');
    });

    testWidgets('deleting_and_pausing_take_it_back_off_never_below_zero', (tester) async {
      final (h, c) = await open(tester, fixed: 1000);
      final actions = c.read(recurringActionsProvider);
      await actions.addRule(bill());
      expect(planFixed(c), 1579);
      await actions.setPaused(await only(h), true);
      expect(planFixed(c), 1000);
      await actions.setPaused(await only(h), false);
      expect(planFixed(c), 1579);
      // They typed a lower figure in Plan since.
      await c.read(settingsProvider.notifier).save(c.read(settingsProvider).copyWith(fixedExpensesCents: 300));
      await actions.deleteRule(await only(h));
      expect(planFixed(c), 0);
      expect(await RecurringRepository(h.db).list(), isEmpty);
    });

    testWidgets('deleting_a_paused_bill_does_not_take_it_off_again', (tester) async {
      final (h, c) = await open(tester, fixed: 1000);
      final actions = c.read(recurringActionsProvider);
      await actions.addRule(bill());
      await actions.setPaused(await only(h), true);
      await actions.deleteRule(await only(h));
      expect(planFixed(c), 1000);
    });

    testWidgets('pausing_twice_takes_it_off_once', (tester) async {
      final (h, c) = await open(tester, fixed: 1000);
      final actions = c.read(recurringActionsProvider);
      await actions.addRule(bill());
      final stale = await only(h); // what a quick double tap passes both times
      await actions.setPaused(stale, true);
      await actions.setPaused(stale, true);
      expect(planFixed(c), 1000);
      expect((await only(h)).paused, isTrue);
    });

    testWidgets('two_taps_at_once_take_it_off_once', (tester) async {
      final (h, _) = await open(tester, fixed: 1000);
      final c = ProviderContainer(
          overrides: [...h.overrides, recurringRepositoryProvider.overrideWithValue(_SlowReads(h.db))]);
      addTearDown(c.dispose);
      final actions = c.read(recurringActionsProvider);
      await actions.addRule(bill());
      final r = await only(h);
      await Future.wait([actions.setPaused(r, true), actions.setPaused(r, true)]);
      expect(planFixed(c), 1000);
    });

    testWidgets('changing_the_amount_moves_the_plan_by_the_difference', (tester) async {
      final (h, c) = await open(tester, fixed: 1000);
      final actions = c.read(recurringActionsProvider);
      await actions.addRule(bill());
      await actions.updateAmount(await only(h), 699);
      expect(planFixed(c), 1699);
      expect(((await only(h)).amountCents, (await only(h)).planCents), (699, 699));
      await actions.setPaused(await only(h), true);
      await actions.updateAmount(await only(h), 799);
      expect(planFixed(c), 1000, reason: 'a paused bill is not in the plan');
      await actions.setPaused(await only(h), false);
      expect(planFixed(c), 1799);
    });

    testWidgets('resuming_does_not_log_the_days_it_was_paused', (tester) async {
      final (h, c) = await open(tester);
      final actions = c.read(recurringActionsProvider);
      await actions.addRule(transport(lastRun: DateTime(2026, 10, 20)).copyWith(paused: true));
      await actions.setPaused(await only(h), false);
      await c.read(recurringRunnerProvider).run();
      final days = [for (final t in await allTxns(h)) DateTime(t.occurredAt.year, t.occurredAt.month, t.occurredAt.day)];
      expect(days, [DateTime(2026, 11, 10)], reason: 'only today, not three weeks of kombi nobody took');
    });

    testWidgets('resuming_before_the_start_day_still_waits_for_it', (tester) async {
      final (h, c) = await open(tester);
      final actions = c.read(recurringActionsProvider);
      final r = RecurringRule(
          id: 'r', amountCents: 200, category: 'Transport', accountId: 'cash', repeat: Repeat.daily, startDay: DateTime(2026, 11, 11));
      await actions.addRule(r);
      await actions.setPaused(await only(h), true);
      await actions.setPaused(await only(h), false);
      await c.read(recurringRunnerProvider).run();
      expect(await allTxns(h), isEmpty);
    });

    testWidgets('runner_marks_bill_spends_fixed', (tester) async {
      final (h, c) = await open(tester);
      await c.read(recurringActionsProvider).addRule(bill());
      await c.read(recurringRunnerProvider).run();
      final t = (await allTxns(h)).single;
      expect((t.fixed, t.type, t.note), (true, TxnType.expense, 'Spotify Family'));
      expect(await TransactionRepository(h.db).expenseSpentOn('2026-11-10'), 0);
    });

    testWidgets('screen_pause_and_delete_update_the_plan', (tester) async {
      final (h, c) = await open(tester, fixed: 1000);
      await c.read(recurringActionsProvider).addRule(bill());
      await h.pumpScreen(tester, const RecurringScreen());
      int fixed() => SettingsRepository(h.prefs).load().fixedExpensesCents;
      expect(fixed(), 1579);
      await tester.tap(find.byKey(const Key('rec_pause_spotify')));
      await tester.pumpAndSettle();
      expect(fixed(), 1000);
      await tester.tap(find.byKey(const Key('rec_pause_spotify')));
      await tester.pumpAndSettle();
      expect(fixed(), 1579);
      await tester.tap(find.byKey(const Key('rec_delete_spotify')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dialog_confirm')));
      await tester.pumpAndSettle();
      expect(fixed(), 1000);
    });

    testWidgets('tapping_a_rule_changes_its_amount', (tester) async {
      final (h, c) = await open(tester, fixed: 1000);
      await c.read(recurringActionsProvider).addRule(bill());
      await h.pumpScreen(tester, const RecurringScreen());
      await tester.tap(find.text('Spotify Family'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('rec_amount')), '6.99');
      await tester.pump();
      await tester.tap(find.byKey(const Key('rec_amount_save')));
      await tester.pumpAndSettle();
      expect((await only(h)).amountCents, 699);
      expect(SettingsRepository(h.prefs).load().fixedExpensesCents, 1699);
      expect(find.textContaining(r'$6.99'), findsOneWidget);
    });
  });
}
