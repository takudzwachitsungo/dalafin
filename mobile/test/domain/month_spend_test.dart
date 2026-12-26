import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/month_spend.dart';

void main() {
  test('trend_percent_more_and_less', () {
    expect(trendPercent(1120, 1000), 12);
    expect(trendPercent(800, 1000), -20);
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
}
