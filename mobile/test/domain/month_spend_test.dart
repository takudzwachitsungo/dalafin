import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/month_spend.dart';

void main() {
  test('trend_percent_more_and_less', () {
    expect(trendPercent(1120, 1000), 12);
    expect(trendPercent(800, 1000), -20);
  });

  test('usual_day_is_last_seven_days_average', () {
    const m = MonthSpend(spentCents: 0, lastMonthToDateCents: 0, budgetCents: 0, todayCents: 300, lastWeekCents: 1400);
    expect(m.usualDayCents, 200);
    expect(m.todayTrend, 50);
    const none = MonthSpend(spentCents: 0, lastMonthToDateCents: 0, budgetCents: 0, todayCents: 300);
    expect(none.todayTrend, isNull);
  });

  test('trend_percent_null_without_last_month', () {
    expect(trendPercent(500, 0), isNull);
  });

  test('last_month_window_matches_day_of_month', () {
    final w = lastMonthToDate(DateTime(2026, 11, 10, 12));
    expect(w.from, DateTime(2026, 10, 1));
    expect(w.to, DateTime(2026, 10, 11));
  });

  test('last_month_window_clamps_short_months', () {
    final w = lastMonthToDate(DateTime(2026, 3, 31, 9));
    expect(w.from, DateTime(2026, 2, 1));
    expect(w.to, DateTime(2026, 3, 1), reason: 'all of February');
  });

  test('payday_moves_the_month_window', () {
    final w = monthWindow(DateTime(2026, 11, 10, 12), payday: 25);
    expect(w.from, DateTime(2026, 10, 25));
    expect(w.to, DateTime(2026, 11, 25));
    final onPayday = monthWindow(DateTime(2026, 11, 25, 8), payday: 25);
    expect(onPayday.from, DateTime(2026, 11, 25));
  });

  test('last_period_to_date_with_payday', () {
    final w = lastMonthToDate(DateTime(2026, 11, 10, 12), payday: 25);
    expect(w.from, DateTime(2026, 9, 25));
    expect(w.to, DateTime(2026, 10, 12), reason: '16 days in, plus today');
  });
}
