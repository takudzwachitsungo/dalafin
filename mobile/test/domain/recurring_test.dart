import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/recurring.dart';

RecurringRule rule(Repeat repeat, {int weekday = 1, int monthDay = 1, DateTime? start, DateTime? lastRun, bool paused = false}) =>
    RecurringRule(
      id: 'r',
      amountCents: 200,
      category: 'Transport',
      accountId: 'cash',
      repeat: repeat,
      weekday: weekday,
      monthDay: monthDay,
      startDay: start ?? DateTime(2026, 11, 1),
      lastRunDay: lastRun,
      paused: paused,
    );

void main() {
  final today = DateTime(2026, 11, 10); // a Tuesday

  test('daily_catches_up_from_the_day_after_last_run', () {
    expect(dueDays(rule(Repeat.daily, lastRun: DateTime(2026, 11, 7)), today),
        [DateTime(2026, 11, 8), DateTime(2026, 11, 9), DateTime(2026, 11, 10)]);
  });

  test('nothing_due_when_already_run_today_or_paused', () {
    expect(dueDays(rule(Repeat.daily, lastRun: today), today), isEmpty);
    expect(dueDays(rule(Repeat.daily, lastRun: DateTime(2026, 11, 7), paused: true), today), isEmpty);
  });

  test('first_run_starts_on_start_day', () {
    expect(dueDays(rule(Repeat.daily, start: DateTime(2026, 11, 9)), today), [DateTime(2026, 11, 9), today]);
  });

  test('weekdays_skip_the_weekend', () {
    // Nov 6 Fri, 7 Sat, 8 Sun, 9 Mon, 10 Tue
    expect(dueDays(rule(Repeat.weekdays, lastRun: DateTime(2026, 11, 5)), today),
        [DateTime(2026, 11, 6), DateTime(2026, 11, 9), DateTime(2026, 11, 10)]);
  });

  test('weekly_on_its_weekday', () {
    expect(dueDays(rule(Repeat.weekly, weekday: DateTime.monday, lastRun: DateTime(2026, 10, 25)), today),
        [DateTime(2026, 10, 26), DateTime(2026, 11, 2), DateTime(2026, 11, 9)]);
  });

  test('monthly_31st_lands_on_the_last_day_of_short_months', () {
    expect(dueDays(rule(Repeat.monthly, monthDay: 31, lastRun: DateTime(2026, 9, 1)), today),
        [DateTime(2026, 9, 30), DateTime(2026, 10, 31)]);
  });

  test('catch_up_is_capped_at_62_days', () {
    final days = dueDays(rule(Repeat.daily, lastRun: DateTime(2026, 1, 1)), today);
    expect(days.length, 62);
    expect(days.last, today);
  });

  test('describes_the_repeat', () {
    expect(describeRepeat(rule(Repeat.daily)), 'Every day');
    expect(describeRepeat(rule(Repeat.weekdays)), 'Weekdays');
    expect(describeRepeat(rule(Repeat.weekly, weekday: DateTime.tuesday)), 'Every Tuesday');
    expect(describeRepeat(rule(Repeat.monthly, monthDay: 26)), 'Every month on the 26th');
  });

  test('map_round_trip', () {
    final r = rule(Repeat.weekly, weekday: 3, lastRun: DateTime(2026, 11, 4));
    final back = RecurringRule.fromMap(r.toMap());
    expect(back.repeat, Repeat.weekly);
    expect(back.weekday, 3);
    expect(back.lastRunDay, DateTime(2026, 11, 4));
    expect(back.category, 'Transport');
  });

  test('monthly_equivalent_factors', () {
    expect(monthlyEquivalentCents(10000, Repeat.weekly), 43333);
    expect(monthlyEquivalentCents(100, Repeat.daily), 3042);
    expect(monthlyEquivalentCents(100, Repeat.weekdays), 2175);
    expect(monthlyEquivalentCents(500, Repeat.monthly), 500);
  });
}
