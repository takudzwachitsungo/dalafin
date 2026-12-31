import 'package:flutter/material.dart';
import 'package:dalafin/core/notifications/reminders.dart';
import 'package:dalafin/core/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/loans_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/loans.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';
import 'package:dalafin/features/history/history_screen.dart';
import 'package:dalafin/features/loans/loan_screen.dart';
import 'package:dalafin/features/loans/loans.dart';
import 'package:dalafin/features/loans/loans_screen.dart';
import 'package:dalafin/features/wallets/wallets_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

final now = DateTime(2026, 12, 31, 12);

Future<TestHarness> setup(WidgetTester tester) async {
  final h = await TestHarness.create(tester, now: now);
  await h.prefsSave(tester);
  final repo = AccountRepository(h.db);
  await repo.create(testAccount('Cash', opening: 50000));
  await repo.create(testAccount('EcoCash', opening: 50000, tariff: TariffType.ecocashUsd, type: 'mobile_money'));
  return h;
}

Future<void> tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester, String key, String text) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

Future<void> settleToast(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 10));
  await tester.pumpAndSettle();
}

Future<int> balance(TestHarness h, String id) async =>
    (await AccountRepository(h.db).listWithBalances()).firstWhere((a) => a.account.id == id).balanceCents;

Future<List<Txn>> txns(TestHarness h) => TransactionRepository(h.db).inRange(DateTime(2026), DateTime(2028));

Loan lent(String id, {int principal = 10000, LoanPlan plan = LoanPlan.date, DateTime? due, int n = 1, String person = 'Tendai',
        LoanDirection direction = LoanDirection.lent, String currency = 'USD'}) =>
    Loan(id: id, direction: direction, person: person, principalCents: principal, currency: currency,
        startDate: DateTime(2026, 12, 1), plan: plan, dueDate: due ?? (plan == LoanPlan.none ? null : DateTime(2027, 1, 20)), instalments: n);

ElevatedButton button(WidgetTester tester, String key) => tester.widget<ElevatedButton>(find.byKey(Key(key)));

void main() {
  testWidgets('card_is_always_on_wallets_and_adds_up', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WalletsScreen());
    expect(find.descendant(of: find.byKey(const Key('loans_card')), matching: find.textContaining('lend or borrow')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    final repo = LoansRepository(h.db);
    await repo.save(lent('a'));
    await repo.save(lent('b', principal: 2500));
    await repo.save(lent('c', principal: 30000, currency: 'ZWG'));
    await repo.save(lent('d', principal: 4000, direction: LoanDirection.borrowed, person: 'Rudo'));
    await h.pumpScreen(tester, const WalletsScreen());
    final card = find.byKey(const Key('loans_card'));
    expect(find.descendant(of: card, matching: find.text(r'Owed to you $125.00 · ZiG 300.00')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text(r'You owe $40.00')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('total_all'))).data, isNot(contains('125')));
  });

  testWidgets('lend_from_ecocash_adds_the_fee_and_is_not_spending', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LoansScreen());
    await tap(tester, 'empty_add_loan');
    await enter(tester, 'loan_person', 'Tendai');
    await enter(tester, 'loan_amount', '20');
    expect(button(tester, 'loan_save').onPressed, isNull, reason: 'say where the money came from first');
    await tap(tester, 'loan_wallet_EcoCash');
    final save = button(tester, 'loan_save').onPressed!;
    save();
    save(); // a double tap is one loan
    await tester.pumpAndSettle();
    expect((await LoansRepository(h.db).list()).single.person, 'Tendai');
    final t = (await txns(h)).single;
    expect((t.type, t.kind, t.amountCents, t.category), (TxnType.expense, 'loan', 2000, 'Loans'));
    expect(t.feeCents, greaterThan(0));
    expect(await balance(h, 'EcoCash'), 50000 - 2000 - t.feeCents);
    expect(await TransactionRepository(h.db).expenseSpentOn('2026-12-31'), 0);
    expect(find.text(r'$20.00'), findsWidgets);
  });

  testWidgets('borrowed_with_interest_shows_what_to_pay_back', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LoansScreen());
    await tap(tester, 'loan_add');
    await tap(tester, 'loan_dir_borrowed');
    await enter(tester, 'loan_person', 'Rudo');
    await enter(tester, 'loan_amount', '1000');
    await tap(tester, 'loan_plan_monthly');
    await enter(tester, 'loan_count', '12');
    await tap(tester, 'loan_int_year');
    await enter(tester, 'loan_rate', '12');
    await tap(tester, 'loan_method_bank');
    expect(find.textContaining(r'12 × $88.85'), findsOneWidget);
    await tap(tester, 'loan_wallet_Cash');
    await tap(tester, 'loan_save');
    final l = (await LoansRepository(h.db).list()).single;
    expect((l.plan, l.instalments, l.interest, l.rateBp, l.reducing), (LoanPlan.monthly, 12, LoanInterest.year, 1200, true));
    expect(l.dueDate, DateTime(2027, 1, 31), reason: 'a month after 31 December');
    expect(await balance(h, 'Cash'), 150000);
    expect((await txns(h)).single.type, TxnType.income);
  });

  testWidgets('a_typed_instalment_too_small_is_refused', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const LoansScreen());
    await tap(tester, 'loan_add');
    await enter(tester, 'loan_person', 'Rudo');
    await enter(tester, 'loan_amount', '100');
    await tap(tester, 'loan_plan_monthly');
    await enter(tester, 'loan_count', '3');
    await enter(tester, 'loan_instalment', '20');
    await tap(tester, 'loan_wallet_none');
    expect(find.textContaining('less than the loan'), findsOneWidget);
    expect(button(tester, 'loan_save').onPressed, isNull);
    await enter(tester, 'loan_instalment', '40');
    await tap(tester, 'loan_save');
    expect((await LoansRepository(h.db).list()).single.instalmentCents, 4000);
    expect(await txns(h), isEmpty, reason: 'no wallet was changed');
  });

  testWidgets('part_payment_then_overpayment_closes_it_and_undo_reopens', (tester) async {
    final h = await setup(tester);
    await LoansRepository(h.db).save(lent('a'));
    await h.pumpScreen(tester, const LoanScreen(loanId: 'a'));
    await tap(tester, 'loan_pay');
    await enter(tester, 'pay_amount', '30');
    await tap(tester, 'pay_wallet_Cash');
    final save = button(tester, 'pay_save').onPressed!;
    save();
    save(); // one payment
    await tester.pumpAndSettle();
    expect(await balance(h, 'Cash'), 53000);
    expect(find.text(r'$70.00'), findsWidgets);
    await tap(tester, 'loan_pay');
    await enter(tester, 'pay_amount', '75');
    expect(find.textContaining(r'$5.00 more than'), findsOneWidget);
    await tap(tester, 'pay_wallet_Cash');
    await tap(tester, 'pay_save');
    expect(find.textContaining('Paid back on 31 Dec 2026'), findsOneWidget);
    expect(find.textContaining(r'$5.00 extra'), findsOneWidget);
    expect(h.reminders.once, isEmpty);
    final last = (await LoansRepository(h.db).payments()).last;
    await tap(tester, 'pay_undo_${last.id}');
    await tap(tester, 'dialog_confirm');
    expect(find.text(r'$70.00'), findsWidgets);
    expect(await balance(h, 'Cash'), 53000);
    expect((await txns(h)).length, 1);
    expect(h.reminders.once, isNotEmpty);
  });

  testWidgets('reminders_before_on_the_day_and_weekly_after', (tester) async {
    final h = await setup(tester);
    final c = ProviderContainer(overrides: h.overrides);
    final actions = c.read(loanActionsProvider);
    await actions.create(lent('a', due: DateTime(2027, 1, 20)));
    expect(h.reminders.once.map((r) => r.$2), [
      DateTime(2027, 1, 17, 9), DateTime(2027, 1, 20, 9), DateTime(2027, 1, 27, 9),
      DateTime(2027, 2, 3, 9), DateTime(2027, 2, 10, 9), DateTime(2027, 2, 17, 9),
    ]);
    expect(h.reminders.once.first.$3, contains('Tendai'));
    h.reminders.once.clear();
    await actions.create(lent('b', plan: LoanPlan.none));
    await actions.writeOff((await LoansRepository(h.db).list()).firstWhere((l) => l.id == 'a'));
    expect(h.reminders.once, isEmpty, reason: 'no date, or closed: nothing to remind about');
    c.dispose();
  });

  testWidgets('remind_opens_the_share_sheet_with_a_message', (tester) async {
    final h = await setup(tester);
    await LoansRepository(h.db).save(lent('a', due: DateTime(2026, 12, 20)));
    final shared = <String>[];
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [...h.overrides, shareTextProvider.overrideWithValue((t) async => shared.add(t))],
      child: const MaterialApp(home: LoanScreen(loanId: 'a')),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Overdue since 20 Dec'), findsOneWidget);
    await tap(tester, 'loan_remind');
    expect(shared.single, allOf(contains('Tendai'), contains(r'$100.00'), contains('20 Dec 2026')));
  });

  testWidgets('write_off_keeps_it_in_closed_and_can_reopen', (tester) async {
    final h = await setup(tester);
    await LoansRepository(h.db).save(lent('a'));
    await h.pumpScreen(tester, const LoanScreen(loanId: 'a'));
    await tap(tester, 'loan_close');
    await tap(tester, 'dialog_confirm');
    expect(find.textContaining('Written off on 31 Dec 2026'), findsOneWidget);
    expect(find.byKey(const Key('loan_pay')), findsNothing);
    await tap(tester, 'loan_reopen');
    expect(find.byKey(const Key('loan_pay')), findsOneWidget);
  });

  testWidgets('deleting_takes_its_wallet_entries_too', (tester) async {
    final h = await setup(tester);
    final c = ProviderContainer(overrides: h.overrides);
    final cash = (await AccountRepository(h.db).listWithBalances()).first.account;
    await c.read(loanActionsProvider).create(lent('a'), wallet: cash);
    c.dispose();
    expect(await balance(h, 'Cash'), 40000);
    await h.pumpScreen(tester, const LoansScreen());
    await tap(tester, 'loan_a');
    await tap(tester, 'loan_delete');
    await tap(tester, 'dialog_confirm');
    expect(find.byKey(const Key('loan_a')), findsNothing);
    expect(await balance(h, 'Cash'), 50000);
    expect(await txns(h), isEmpty);
  });

  testWidgets('editing_the_amount_moves_the_wallet_entry', (tester) async {
    final h = await setup(tester);
    final c = ProviderContainer(overrides: h.overrides);
    final cash = (await AccountRepository(h.db).listWithBalances()).first.account;
    await c.read(loanActionsProvider).create(lent('a'), wallet: cash);
    c.dispose();
    await h.pumpScreen(tester, const LoanScreen(loanId: 'a'));
    await tap(tester, 'loan_edit');
    expect(find.byKey(const Key('loan_wallet_none')), findsNothing, reason: 'the money already moved');
    await enter(tester, 'loan_amount', '150');
    await tap(tester, 'loan_save');
    expect(await balance(h, 'Cash'), 35000);
    expect((await LoansRepository(h.db).list()).single.principalCents, 15000);
    expect((await txns(h)).length, 1);
  });

  testWidgets('history_opens_the_loan_and_refuses_to_delete_alone', (tester) async {
    final h = await setup(tester);
    final c = ProviderContainer(overrides: h.overrides);
    final cash = (await AccountRepository(h.db).listWithBalances()).first.account;
    await c.read(loanActionsProvider).create(lent('a'), wallet: cash);
    c.dispose();
    await h.pumpScreen(tester, const HistoryScreen());
    final id = (await txns(h)).single.id;
    await tester.drag(find.byKey(Key('txn_$id')), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dialog_confirm')), findsNothing);
    expect((await txns(h)).length, 1);
    await settleToast(tester);
    await tester.tap(find.byKey(Key('txn_$id')));
    await tester.pumpAndSettle();
    expect(find.byType(LoanScreen), findsOneWidget);
  });

  testWidgets('reminder_words_fit_the_loan', (tester) async {
    LoanView view(Loan l) => LoanView(l, const [], loanStatus(l, const [], now));
    expect(LoanScreen.reminderText(view(lent('a', plan: LoanPlan.none))),
        allOf(contains(r'$100.00 is still to be paid'), contains('on 1 Dec 2026'), isNot(contains('due'))));
    final withInterest = Loan.fromMap({...lent('a').toMap(), 'interest': 'once', 'rate_bp': 1000});
    expect(LoanScreen.reminderText(view(withInterest)), allOf(contains(r'$110.00 is due on 20 Jan 2027'), contains(r'the $100.00 I lent you')));
  });

  testWidgets('overdue_reminders_say_everything_that_is_late', (tester) async {
    final h = await setup(tester);
    final c = ProviderContainer(overrides: h.overrides);
    await c.read(loanActionsProvider).create(Loan(
        id: 'm', direction: LoanDirection.lent, person: 'Tendai', principalCents: 9000, currency: 'USD',
        startDate: DateTime(2026, 9, 10), plan: LoanPlan.monthly, dueDate: DateTime(2026, 10, 10), instalments: 3));
    expect(h.reminders.once, isNotEmpty);
    expect(h.reminders.once.first.$3, contains(r'$90.00'));
    c.dispose();
  });

  testWidgets('an_older_loan_warns_about_the_wallet', (tester) async {
    final h = await setup(tester);
    await LoansRepository(h.db).save(lent('a'));
    await h.pumpScreen(tester, const LoansScreen());
    await tap(tester, 'loan_add');
    expect(find.byKey(const Key('loan_wallet_hint')), findsNothing, reason: 'today');
    await tap(tester, 'loan_start');
    await tester.tap(find.text('15'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('loan_wallet_hint')), findsOneWidget);
  });

  testWidgets('a_reminder_that_cannot_be_set_does_not_lose_the_loan', (tester) async {
    final h = await setup(tester);
    final c = ProviderContainer(overrides: [...h.overrides, reminderSchedulerProvider.overrideWithValue(_BrokenReminders())]);
    await c.read(loanActionsProvider).create(lent('a'));
    expect((await LoansRepository(h.db).list()).length, 1);
    c.dispose();
  });

}

class _BrokenReminders implements ReminderScheduler {
  @override
  Future<void> scheduleDaily(int id, int hour, int minute, {required String title, required String body}) async =>
      throw StateError('no reminders');
  @override
  Future<void> scheduleOnce(int id, DateTime at, {required String title, required String body}) async =>
      throw StateError('no reminders');
  @override
  Future<void> cancel(int id) async => throw StateError('no reminders');
}
