import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart' show TariffType;
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/recurring_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/recurring.dart';
import 'package:dalafin/features/log_spend/presentation/screens/log_spend_screen.dart';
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
}
