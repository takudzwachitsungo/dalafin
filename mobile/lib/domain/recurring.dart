/// How often money that logs itself (transport, rent, salary) comes round.
enum Repeat { daily, weekdays, weekly, monthly }

/// Money going out (a spend or bill) or coming in (salary).
enum RecurringType { expense, income }

class RecurringRule {
  const RecurringRule({
    required this.id,
    required this.amountCents,
    required this.category,
    required this.accountId,
    required this.repeat,
    required this.startDay,
    this.note,
    this.weekday = DateTime.monday,
    this.monthDay = 1,
    this.lastRunDay,
    this.paused = false,
    this.type = RecurringType.expense,
    this.fixed = false,
    this.planCents = 0,
  });

  final RecurringType type;

  /// A bill the plan already counts: what it logs isn't daily spending.
  final bool fixed;

  /// USD cents a month this rule added to the plan's fixed bills (taken back off when it stops).
  final int planCents;

  final String id;
  final int amountCents;
  final String category;
  final String? note;
  final String accountId;
  final Repeat repeat;

  /// For [Repeat.weekly]: DateTime.monday … DateTime.sunday.
  final int weekday;

  /// For [Repeat.monthly]: 1–31; past a month's end it lands on the last day.
  final int monthDay;

  /// The first day it can be logged, and the last day it was logged.
  final DateTime startDay;
  final DateTime? lastRunDay;
  final bool paused;

  /// What shows in lists: the note, else the category.
  String get title => (note == null || note!.isEmpty) ? category : note!;

  RecurringRule copyWith({bool? paused, DateTime? lastRunDay, int? amountCents, int? planCents}) => RecurringRule(
        id: id,
        amountCents: amountCents ?? this.amountCents,
        category: category,
        note: note,
        accountId: accountId,
        repeat: repeat,
        weekday: weekday,
        monthDay: monthDay,
        startDay: startDay,
        lastRunDay: lastRunDay ?? this.lastRunDay,
        paused: paused ?? this.paused,
        type: type,
        fixed: fixed,
        planCents: planCents ?? this.planCents,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'amount_cents': amountCents,
        'category': category,
        'note': note,
        'account_id': accountId,
        'repeat': repeat.name,
        'weekday': weekday,
        'month_day': monthDay,
        'start_day': _day(startDay).toIso8601String(),
        'last_run_day': lastRunDay == null ? null : _day(lastRunDay!).toIso8601String(),
        'paused': paused ? 1 : 0,
        'type': type.name,
        'fixed': fixed ? 1 : 0,
        'plan_cents': planCents,
      };

  factory RecurringRule.fromMap(Map<String, Object?> m) => RecurringRule(
        id: m['id'] as String,
        amountCents: m['amount_cents'] as int,
        category: m['category'] as String,
        note: m['note'] as String?,
        accountId: m['account_id'] as String,
        repeat: Repeat.values.byName(m['repeat'] as String),
        weekday: m['weekday'] as int,
        monthDay: m['month_day'] as int,
        startDay: DateTime.parse(m['start_day'] as String),
        lastRunDay: m['last_run_day'] == null ? null : DateTime.parse(m['last_run_day'] as String),
        paused: (m['paused'] as int) == 1,
        type: m['type'] == null ? RecurringType.expense : RecurringType.values.byName(m['type'] as String),
        fixed: (m['fixed'] as int? ?? 0) == 1,
        planCents: m['plan_cents'] as int? ?? 0,
      );
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// How far back a phone that wasn't opened catches up.
const maxCatchUpDays = 62;

bool _isDue(RecurringRule r, DateTime d) => switch (r.repeat) {
      Repeat.daily => true,
      Repeat.weekdays => d.weekday <= DateTime.friday,
      Repeat.weekly => d.weekday == r.weekday,
      Repeat.monthly => d.day == _clampDay(r.monthDay, d),
    };

int _clampDay(int day, DateTime inMonth) {
  final last = DateTime(inMonth.year, inMonth.month + 1, 0).day;
  return day > last ? last : day;
}

/// The days [r] should have been logged, from the day after it last ran (or
/// its start day) through [today], at most [maxCatchUpDays] back.
List<DateTime> dueDays(RecurringRule r, DateTime today) {
  if (r.paused) return const [];
  final end = _day(today);
  var from = r.lastRunDay == null ? _day(r.startDay) : _day(r.lastRunDay!).add(const Duration(days: 1));
  final earliest = DateTime(end.year, end.month, end.day - (maxCatchUpDays - 1));
  if (from.isBefore(earliest)) from = earliest;
  final out = <DateTime>[];
  for (var d = from; !d.isAfter(end); d = DateTime(d.year, d.month, d.day + 1)) {
    if (_isDue(r, d)) out.add(d);
  }
  return out;
}

/// What a rule comes to in an average month, in its own currency.
int monthlyEquivalentCents(int amountCents, Repeat repeat) => switch (repeat) {
      Repeat.daily => (amountCents * 365 / 12).round(),
      Repeat.weekdays => (amountCents * 261 / 12).round(),
      Repeat.weekly => (amountCents * 52 / 12).round(),
      Repeat.monthly => amountCents,
    };

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

String ordinal(int d) {
  if (d >= 11 && d <= 13) return '${d}th';
  return switch (d % 10) { 1 => '${d}st', 2 => '${d}nd', 3 => '${d}rd', _ => '${d}th' };
}

String describeRepeat(RecurringRule r) => switch (r.repeat) {
      Repeat.daily => 'Every day',
      Repeat.weekdays => 'Weekdays',
      Repeat.weekly => 'Every ${_weekdays[r.weekday - 1]}',
      Repeat.monthly => 'Every month on the ${ordinal(r.monthDay)}',
    };
