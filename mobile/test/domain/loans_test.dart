import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/loans.dart';

Loan loan({
  int principal = 10000,
  DateTime? start,
  LoanPlan plan = LoanPlan.none,
  DateTime? due,
  int n = 1,
  LoanInterest interest = LoanInterest.none,
  int bp = 0,
  bool reducing = false,
  int? instalment,
  DateTime? closedOn,
}) =>
    Loan(
        id: 'l', direction: LoanDirection.lent, person: 'Tendai', principalCents: principal, currency: 'USD',
        startDate: start ?? DateTime(2026, 1, 10), plan: plan, dueDate: due, instalments: n, interest: interest,
        rateBp: bp, reducing: reducing, instalmentCents: instalment, closedOn: closedOn);

LoanPayment pay(int cents, DateTime on, [String id = 'p']) => LoanPayment(id: id, loanId: 'l', amountCents: cents, date: on);

void main() {
  final day = DateTime(2026, 4, 10);

  test('interest_free_no_date', () {
    final s = loanStatus(loan(), [pay(3000, DateTime(2026, 2, 1))], day);
    expect((s.totalCents, s.paidCents, s.leftCents, s.closed), (10000, 3000, 7000, false));
    expect(s.nextDue, isNull);
    expect(s.overdueCents, 0);
  });

  test('one_date_adds_interest_to_that_date_and_stops', () {
    final due = DateTime(2026, 4, 10); // 3 months of 30 days
    expect(loanStatus(loan(plan: LoanPlan.date, due: due, interest: LoanInterest.once, bp: 2000), const [], day).totalCents, 12000);
    expect(loanStatus(loan(plan: LoanPlan.date, due: due, interest: LoanInterest.month, bp: 500), const [], day).totalCents, 11500);
    expect(loanStatus(loan(plan: LoanPlan.date, due: due, interest: LoanInterest.year, bp: 1200), const [], day).totalCents, 10300);
    final late = loanStatus(loan(plan: LoanPlan.date, due: due, interest: LoanInterest.month, bp: 500), const [], DateTime(2026, 9, 1));
    expect(late.totalCents, 11500, reason: 'no silent extra interest after the agreed date');
    expect((late.overdueCents, late.overdueSince), (11500, due));
  });

  test('due_today_is_not_overdue', () {
    final s = loanStatus(loan(plan: LoanPlan.date, due: day), const [], day);
    expect((s.overdueCents, s.nextDue?.date, s.nextDue?.leftCents), (0, day, 10000));
  });

  test('no_date_interest_grows_by_the_day_until_paid', () {
    final l = loan(interest: LoanInterest.month, bp: 1000);
    expect(loanStatus(l, const [], DateTime(2026, 1, 25)).totalCents, 10500, reason: 'half a month at 10%');
    final paid = loanStatus(l, [pay(11000, DateTime(2026, 2, 10))], DateTime(2026, 12, 1));
    expect((paid.closed, paid.totalCents, paid.leftCents, paid.closedOn), (true, 11000, 0, DateTime(2026, 2, 10)));
  });

  test('flat_instalments_add_up_and_last_takes_the_rounding', () {
    final l = loan(plan: LoanPlan.monthly, due: DateTime(2026, 2, 10), n: 3);
    final s = loanSchedule(l);
    expect(s.map((i) => i.amountCents), [3333, 3333, 3334]);
    expect(s.map((i) => i.date), [DateTime(2026, 2, 10), DateTime(2026, 3, 10), DateTime(2026, 4, 10)]);
    final withInterest = loanSchedule(loan(plan: LoanPlan.monthly, due: DateTime(2026, 2, 10), n: 3, interest: LoanInterest.month, bp: 500));
    expect(withInterest.fold<int>(0, (a, i) => a + i.amountCents), 11500);
  });

  test('bank_style_instalments', () {
    // 1,000.00 at 12% a year over 12 months: the textbook instalment is 88.85.
    final l = loan(principal: 100000, plan: LoanPlan.monthly, due: DateTime(2026, 2, 10), n: 12,
        interest: LoanInterest.year, bp: 1200, reducing: true);
    final s = loanSchedule(l);
    expect(s.length, 12);
    expect(s.first.amountCents, 8885);
    expect((s.first.interestCents, s.first.principalCents), (1000, 7885));
    expect(s.fold<int>(0, (a, i) => a + i.principalCents), 100000, reason: 'the last one clears what is left');
    expect((s.last.amountCents - 8885).abs(), lessThan(12));
    final monthly = loanSchedule(loan(principal: 100000, plan: LoanPlan.monthly, due: DateTime(2026, 2, 10), n: 12,
        interest: LoanInterest.month, bp: 100, reducing: true));
    expect(monthly.first.amountCents, 8885, reason: '1% a month is 12% a year');
    final free = loanSchedule(loan(plan: LoanPlan.monthly, due: DateTime(2026, 2, 10), n: 4, interest: LoanInterest.year, reducing: true));
    expect(free.map((i) => i.amountCents), everyElement(2500));
  });

  test('typed_instalment_wins', () {
    final s = loanSchedule(loan(principal: 100000, plan: LoanPlan.monthly, due: DateTime(2026, 2, 10), n: 12,
        interest: LoanInterest.year, bp: 1200, reducing: true, instalment: 9500));
    expect(s.map((i) => i.amountCents), everyElement(9500));
    expect(s.fold<int>(0, (a, i) => a + i.interestCents), 14000);
  });

  test('month_ends', () {
    final l = loan(start: DateTime(2026, 1, 31), plan: LoanPlan.monthly, due: addMonths(DateTime(2026, 1, 31), 1), n: 4,
        interest: LoanInterest.month, bp: 1000);
    expect(loanSchedule(l).map((i) => i.date),
        [DateTime(2026, 2, 28), DateTime(2026, 3, 31), DateTime(2026, 4, 30), DateTime(2026, 5, 31)]);
    expect(loanStatus(l, const [], day).totalCents, 14000, reason: 'exactly 4 months');
    expect(days360(DateTime(2026, 1, 31), DateTime(2026, 2, 28)), 30);
    expect(days360(DateTime(2026, 1, 10), DateTime(2026, 1, 10)), 0);
  });

  test('payments_cover_the_oldest_instalment_first', () {
    final l = loan(principal: 30000, plan: LoanPlan.monthly, due: DateTime(2026, 2, 10), n: 3);
    final s = loanStatus(l, [pay(12000, DateTime(2026, 2, 10))], DateTime(2026, 3, 15));
    expect(s.schedule.map((i) => i.paidCents), [10000, 2000, 0]);
    expect((s.overdueCents, s.overdueSince), (8000, DateTime(2026, 3, 10)));
    expect(s.nextDue!.date, DateTime(2026, 3, 10));
  });

  test('overpaying_closes_and_shows_the_extra', () {
    final s = loanStatus(loan(), [pay(6000, DateTime(2026, 2, 1), 'a'), pay(5000, DateTime(2026, 3, 1), 'b')], day);
    expect((s.closed, s.leftCents, s.excessCents, s.closedOn), (true, 0, 1000, DateTime(2026, 3, 1)));
    expect(s.overdueCents, 0);
  });

  test('written_off_keeps_what_was_left', () {
    final s = loanStatus(loan(plan: LoanPlan.date, due: DateTime(2026, 2, 1), closedOn: DateTime(2026, 3, 1)),
        [pay(4000, DateTime(2026, 2, 1))], day);
    expect((s.closed, s.writtenOff, s.leftCents, s.overdueCents), (true, true, 6000, 0));
    expect(s.nextDue, isNull);
    final growing = loanStatus(loan(interest: LoanInterest.month, bp: 1000, closedOn: DateTime(2026, 2, 10)), const [], day);
    expect(growing.leftCents, 11000, reason: 'interest stops the day it is closed');
  });

  test('a_loan_dated_in_the_future_has_no_interest_yet', () {
    expect(loanStatus(loan(start: DateTime(2026, 6, 1), interest: LoanInterest.month, bp: 1000), const [], day).totalCents, 10000);
  });

  test('round_trip', () {
    final l = loan(plan: LoanPlan.monthly, due: DateTime(2026, 2, 10), n: 3, interest: LoanInterest.year, bp: 1250,
        reducing: true, instalment: 3600, closedOn: DateTime(2026, 5, 1));
    expect(Loan.fromMap(l.toMap()).toMap(), l.toMap());
    final p = LoanPayment(id: 'p', loanId: 'l', amountCents: 5, date: DateTime(2026, 2, 3), txnId: 't');
    expect(LoanPayment.fromMap(p.toMap()).toMap(), p.toMap());
  });

  test('a_month_is_a_month_around_the_end_of_february', () {
    for (final start in [DateTime(2027, 1, 28), DateTime(2027, 1, 29), DateTime(2027, 1, 31), DateTime(2027, 2, 28)]) {
      final l = loan(start: start, plan: LoanPlan.date, due: addMonths(start, 1), interest: LoanInterest.month, bp: 1000);
      expect(loanStatus(l, const [], start).totalCents, 11000, reason: 'one month from $start');
    }
    expect(days360(DateTime(2027, 2, 28), DateTime(2027, 5, 28)), 90);
    expect(days360(DateTime(2027, 1, 10), DateTime(2027, 2, 28)), 48);
    var last = 0;
    for (var d = DateTime(2027, 1, 30); d.isBefore(DateTime(2028, 4, 1)); d = DateTime(d.year, d.month, d.day + 1)) {
      final n = days360(DateTime(2027, 1, 30), d);
      expect(n - last, inInclusiveRange(0, 3), reason: 'interest never falls or leaps, $d');
      last = n;
    }
  });

}
