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
    expect(txns.first.feeCents, 4, reason: r'EcoCash merchant 2% of $2, under the IMTT threshold');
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
}
