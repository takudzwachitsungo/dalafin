/// Money lent and borrowed: what is owed, when, and what has been paid.
///
/// Money is whole cents in the loan's own currency. Months are counted 30/360, so a loan from the
/// 10th to the 10th is exactly one month whatever the month's length.
library;

import 'dart:math' as math;

enum LoanDirection { lent, borrowed }

/// How it is paid back: whenever, on one date, or in monthly instalments.
enum LoanPlan { none, date, monthly }

/// What the rate means: nothing, one charge, per month, or per year.
enum LoanInterest { none, once, month, year }

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? _dateOrNull(Object? v) => v == null ? null : DateTime.parse(v as String);

int _lastDay(int year, int month) => DateTime(year, month + 1, 0).day;

/// [d] moved [months] on, on day [day] (default: the same day), or the month's last day when it is shorter.
DateTime addMonths(DateTime d, int months, {int? day}) {
  final first = DateTime(d.year, d.month + months, 1);
  return DateTime(first.year, first.month, math.min(day ?? d.day, _lastDay(first.year, first.month)));
}

/// Days between two dates counting every whole month as 30, whatever its length, plus the days left over.
/// The 28th, 29th or 31st of January to the end of February is one month.
int days360(DateTime from, DateTime to) {
  var months = (to.year - from.year) * 12 + to.month - from.month;
  if (addMonths(from, months).isAfter(to)) months--;
  final since = addMonths(from, months);
  final left = DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(since.year, since.month, since.day)).inDays;
  return months * 30 + math.min(left, 29);
}

class Loan {
  const Loan({
    required this.id,
    required this.direction,
    required this.person,
    required this.principalCents,
    required this.currency,
    required this.startDate,
    this.plan = LoanPlan.none,
    this.dueDate,
    this.instalments = 1,
    this.interest = LoanInterest.none,
    this.rateBp = 0,
    this.reducing = false,
    this.instalmentCents,
    this.note,
    this.txnId,
    this.closedOn,
  });

  final String id;
  final LoanDirection direction;
  final String person;
  final int principalCents;
  final String currency;
  final DateTime startDate;
  final LoanPlan plan;

  /// The one date, or the first instalment's date.
  final DateTime? dueDate;
  final int instalments;
  final LoanInterest interest;

  /// The rate in hundredths of a percent: 500 is 5%.
  final int rateBp;

  /// Bank style: interest on what is still owed, equal instalments.
  final bool reducing;

  /// The lender's own instalment, when typed; it wins over the worked-out one.
  final int? instalmentCents;
  final String? note;

  /// The wallet entry made when the money was handed over, if any.
  final String? txnId;

  /// The day it was written off or forgiven.
  final DateTime? closedOn;

  bool get lent => direction == LoanDirection.lent;

  Loan copyWith({String? person, String? txnId, DateTime? closedOn, bool reopen = false}) => Loan(
        id: id,
        direction: direction,
        person: person ?? this.person,
        principalCents: principalCents,
        currency: currency,
        startDate: startDate,
        plan: plan,
        dueDate: dueDate,
        instalments: instalments,
        interest: interest,
        rateBp: rateBp,
        reducing: reducing,
        instalmentCents: instalmentCents,
        note: note,
        txnId: txnId ?? this.txnId,
        closedOn: reopen ? null : (closedOn ?? this.closedOn),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'direction': direction.name,
        'person': person,
        'principal_cents': principalCents,
        'currency': currency,
        'start_date': _day(startDate),
        'plan': plan.name,
        'due_date': dueDate == null ? null : _day(dueDate!),
        'instalments': instalments,
        'interest': interest.name,
        'rate_bp': rateBp,
        'reducing': reducing ? 1 : 0,
        'instalment_cents': instalmentCents,
        'note': note,
        'txn_id': txnId,
        'closed_on': closedOn == null ? null : _day(closedOn!),
      };

  factory Loan.fromMap(Map<String, Object?> m) => Loan(
        id: m['id'] as String,
        direction: LoanDirection.values.byName(m['direction'] as String),
        person: m['person'] as String,
        principalCents: m['principal_cents'] as int,
        currency: m['currency'] as String,
        startDate: DateTime.parse(m['start_date'] as String),
        plan: LoanPlan.values.byName(m['plan'] as String),
        dueDate: _dateOrNull(m['due_date']),
        instalments: m['instalments'] as int,
        interest: LoanInterest.values.byName(m['interest'] as String),
        rateBp: m['rate_bp'] as int,
        reducing: m['reducing'] == 1,
        instalmentCents: m['instalment_cents'] as int?,
        note: m['note'] as String?,
        txnId: m['txn_id'] as String?,
        closedOn: _dateOrNull(m['closed_on']),
      );
}

class LoanPayment {
  const LoanPayment({required this.id, required this.loanId, required this.amountCents, required this.date, this.txnId});
  final String id;
  final String loanId;
  final int amountCents;
  final DateTime date;

  /// Its wallet entry, if a wallet changed.
  final String? txnId;

  Map<String, Object?> toMap() =>
      {'id': id, 'loan_id': loanId, 'amount_cents': amountCents, 'date': _day(date), 'txn_id': txnId};

  factory LoanPayment.fromMap(Map<String, Object?> m) => LoanPayment(
        id: m['id'] as String,
        loanId: m['loan_id'] as String,
        amountCents: m['amount_cents'] as int,
        date: DateTime.parse(m['date'] as String),
        txnId: m['txn_id'] as String?,
      );
}

/// One date something is due.
class Instalment {
  const Instalment({required this.date, required this.principalCents, required this.interestCents, this.paidCents = 0});
  final DateTime date;
  final int principalCents;
  final int interestCents;
  final int paidCents;

  int get amountCents => principalCents + interestCents;
  int get leftCents => amountCents - paidCents;

  Instalment withPaid(int cents) =>
      Instalment(date: date, principalCents: principalCents, interestCents: interestCents, paidCents: cents);
}

/// Simple interest on the original amount from the start to [until]; never negative.
int _simpleInterest(Loan l, DateTime until) {
  final days = math.max(0, days360(l.startDate, until));
  return switch (l.interest) {
    LoanInterest.none => 0,
    LoanInterest.once => (l.principalCents * l.rateBp / 10000).round(),
    LoanInterest.month => (l.principalCents * l.rateBp * days / (10000 * 30)).round(),
    LoanInterest.year => (l.principalCents * l.rateBp * days / (10000 * 360)).round(),
  };
}

/// The equal instalment that clears [principal] in [n] months at [monthly] interest.
int _bankInstalment(int principal, double monthly, int n) =>
    monthly == 0 ? (principal / n).round() : (principal * monthly / (1 - math.pow(1 + monthly, -n))).round();

/// Every date something is due, oldest first; empty when there is no date.
List<Instalment> loanSchedule(Loan l) {
  final due = l.dueDate;
  if (l.plan == LoanPlan.none || due == null) return const [];
  if (l.plan == LoanPlan.date) {
    return [Instalment(date: due, principalCents: l.principalCents, interestCents: _simpleInterest(l, due))];
  }
  final n = math.max(1, l.instalments);
  // A loan from the 31st pays on the 31st, and on the last day of shorter months.
  final day = due == addMonths(l.startDate, 1) ? l.startDate.day : due.day;
  final dates = [for (var i = 0; i < n; i++) addMonths(due, i, day: day)];

  final typed = l.instalmentCents;
  if (typed != null) {
    return _split(dates, l.principalCents, typed * n - l.principalCents, each: typed);
  }
  if (l.reducing && (l.interest == LoanInterest.month || l.interest == LoanInterest.year)) {
    final monthly = l.rateBp / 10000 / (l.interest == LoanInterest.year ? 12 : 1);
    final each = _bankInstalment(l.principalCents, monthly, n);
    var left = l.principalCents;
    return [
      for (var i = 0; i < n; i++)
        () {
          final interest = (left * monthly).round();
          final principal = i == n - 1 ? left : math.min(left, each - interest);
          left -= principal;
          return Instalment(date: dates[i], principalCents: principal, interestCents: interest);
        }(),
    ];
  }
  return _split(dates, l.principalCents, _simpleInterest(l, dates.last));
}

/// Equal instalments; the last one takes the rounding.
List<Instalment> _split(List<DateTime> dates, int principal, int interest, {int? each}) {
  final n = dates.length;
  final amount = each ?? (principal + interest) ~/ n;
  final principalEach = principal ~/ n;
  return [
    for (var i = 0; i < n; i++)
      () {
        final last = i == n - 1;
        final p = last ? principal - principalEach * (n - 1) : principalEach;
        final a = last ? principal + interest - amount * (n - 1) : amount;
        return Instalment(date: dates[i], principalCents: p, interestCents: a - p);
      }(),
  ];
}

class LoanStatus {
  const LoanStatus({
    required this.totalCents,
    required this.paidCents,
    required this.schedule,
    this.closedOn,
    this.writtenOff = false,
    this.nextDue,
    this.overdueCents = 0,
    this.overdueSince,
  });

  /// Everything to pay back: the amount and its interest (so far, when there is no date).
  final int totalCents;
  final int paidCents;
  final List<Instalment> schedule;
  final DateTime? closedOn;
  final bool writtenOff;

  /// The oldest date not fully paid.
  final Instalment? nextDue;
  final int overdueCents;
  final DateTime? overdueSince;

  bool get closed => closedOn != null;
  int get leftCents => math.max(0, totalCents - paidCents);
  int get excessCents => math.max(0, paidCents - totalCents);
}

/// Where [l] stands on [today], given its [payments] (any order).
LoanStatus loanStatus(Loan l, List<LoanPayment> payments, DateTime today) {
  final now = _dateOnly(today);
  final sorted = [...payments]..sort((a, b) => a.date.compareTo(b.date));
  final paid = sorted.fold(0, (s, p) => s + p.amountCents);
  final dated = loanSchedule(l);
  final fixedTotal = dated.isEmpty ? null : dated.fold<int>(0, (s, i) => s + i.amountCents);
  int owedBy(DateTime d) => fixedTotal ?? l.principalCents + _simpleInterest(l, d);

  // The first payment that covers everything owed that day closes it.
  DateTime? paidOff;
  var soFar = 0;
  for (final p in sorted) {
    soFar += p.amountCents;
    if (soFar >= owedBy(p.date)) {
      paidOff = _dateOnly(p.date);
      break;
    }
  }
  final writtenOff = paidOff == null && l.closedOn != null;
  final closedOn = paidOff ?? l.closedOn;
  final total = owedBy(closedOn ?? now);

  var pool = paid;
  final schedule = [
    for (final i in dated)
      () {
        final take = math.min(pool, i.amountCents);
        pool -= take;
        return i.withPaid(take);
      }(),
  ];
  final open = closedOn != null ? const <Instalment>[] : schedule.where((i) => i.leftCents > 0).toList();
  final late = open.where((i) => i.date.isBefore(now)).toList();
  return LoanStatus(
    totalCents: total,
    paidCents: paid,
    schedule: schedule,
    closedOn: closedOn,
    writtenOff: writtenOff,
    nextDue: open.firstOrNull,
    overdueCents: late.fold(0, (s, i) => s + i.leftCents),
    overdueSince: late.firstOrNull?.date,
  );
}
