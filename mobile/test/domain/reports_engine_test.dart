import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/reports_engine.dart';

DayClose c(String date, {int limit = 1500, int spent = 0, int rolloverIn = 0, bool? safe}) => DayClose(
    date: date,
    limitCents: limit,
    spentCents: spent,
    rolloverInCents: rolloverIn,
    rolloverOutCents: 0,
    wasSafe: safe ?? spent <= limit + rolloverIn);

List<DayClose> weeks({required int thisWeekPerDay, required int lastWeekPerDay}) => [
      for (var i = 0; i < 7; i++) c('2026-11-${(19 - i).toString().padLeft(2, '0')}', spent: thisWeekPerDay),
      for (var i = 0; i < 7; i++) c('2026-11-${(12 - i).toString().padLeft(2, '0')}', spent: lastWeekPerDay),
    ];

void main() {
  final now = DateTime(2026, 11, 20, 12);

  test('weekly_change_percent', () {
    // 8000 vs 10000 in total over each week.
    final list = weeks(thisWeekPerDay: 0, lastWeekPerDay: 0).toList();
    list[0] = c('2026-11-19', spent: 8000, safe: false);
    list[7] = c('2026-11-12', spent: 10000, safe: false);
    final w = weeklyWins(last14NewestFirst: list, items: const [], now: now);
    expect(w.spentThisWeekCents, 8000);
    expect(w.spentLastWeekCents, 10000);
    expect(w.percentChange, -20);
  });

  test('weekly_change_null_when_no_history', () {
    final w = weeklyWins(last14NewestFirst: weeks(thisWeekPerDay: 500, lastWeekPerDay: 0).sublist(0, 7), items: const [], now: now);
    expect(w.percentChange, isNull);
    expect(w.spentLastWeekCents, 0);
  });

  test('safe_days_saved_streak', () {
    final list = weeks(thisWeekPerDay: 1000, lastWeekPerDay: 1000);
    list[2] = c('2026-11-17', spent: 3000);
    final w = weeklyWins(last14NewestFirst: list, items: const [], now: now);
    expect(w.safeDays, 6);
    expect(w.streak, 2);
    expect(w.savedCents, 6 * 500 + 0, reason: 'unspent limit on each day, overspend counts as 0');
  });

  test('impulses_resisted_last_7_days', () {
    WishlistItem i(String status, DateTime? at) => WishlistItem(
        id: '$status$at', name: 'x', priceCents: 1, cooldownDays: 1, addedAt: DateTime(2026, 11, 1), status: status, resolvedAt: at);
    final w = weeklyWins(last14NewestFirst: const [], items: [
      i('let_go', DateTime(2026, 11, 19)),
      i('let_go', DateTime(2026, 11, 10)),
      i('purchased', DateTime(2026, 11, 19)),
    ], now: now);
    expect(w.impulsesResisted, 1);
  });

  test('heat_thresholds', () {
    final m = heatMap([
      c('a', limit: 1000, spent: 799),
      c('b', limit: 1000, spent: 800),
      c('c', limit: 1000, spent: 1000),
      c('d', limit: 1000, spent: 1001),
      c('e', limit: 500, rolloverIn: 500, spent: 900),
      c('f', limit: 0, spent: 0),
      c('g', limit: 0, spent: 1),
    ]);
    expect(m.map((e) => e.$2).toList(), [
      HeatStatus.safe,
      HeatStatus.close,
      HeatStatus.close,
      HeatStatus.over,
      HeatStatus.close,
      HeatStatus.safe,
      HeatStatus.over,
    ]);
    expect(m.first.$1, 'a');
  });

  test('category_progress_over_limit_flagged', () {
    final p = categoryProgress({'Food & Dining': 12000, 'Shopping': 9000, 'Transport': 500}, {'Shopping': 8000, 'Health & Fitness': 3000});
    expect(p.map((e) => e.category).toList(), ['Food & Dining', 'Shopping', 'Transport', 'Health & Fitness']);
    final shopping = p.firstWhere((e) => e.category == 'Shopping');
    expect(shopping.isOver, isTrue);
    expect(shopping.limitCents, 8000);
    expect(p.firstWhere((e) => e.category == 'Food & Dining').limitCents, isNull);
    expect(p.firstWhere((e) => e.category == 'Health & Fitness').spentCents, 0);
  });
}
