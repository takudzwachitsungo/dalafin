import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/insights_engine.dart';
import 'package:dalafin/domain/models.dart';

final now = DateTime(2026, 12, 14, 12);

DayClose close(String date, {bool safe = true}) => DayClose(
    date: date, limitCents: 1500, spentCents: safe ? 1000 : 3000, rolloverInCents: 0, rolloverOutCents: 0, wasSafe: safe);

List<Insight> build({
  Map<String, int> thisWeek = const {},
  Map<String, int> lastWeek = const {},
  List<DayClose> closes = const [],
  int streak = 0,
  int rollover = 0,
  int limit = 1500,
  List<WishlistItem> wishlist = const [],
}) =>
    buildInsights(
      thisWeekByCategory: thisWeek,
      lastWeekByCategory: lastWeek,
      recentClosesNewestFirst: closes,
      streak: streak,
      rolloverCents: rollover,
      dailyLimitCents: limit,
      wishlist: wishlist,
      now: now,
    );

String text(Insight i) => i.message.map((m) => m.$1).join();

void main() {
  test('empty_data_no_insights', () {
    expect(build(), isEmpty);
  });

  test('category_up_detected', () {
    final list = build(thisWeek: {'Food & Dining': 4100, 'Transport': 1000}, lastWeek: {'Food & Dining': 3100, 'Transport': 1000});
    final i = list.first;
    expect(i.kind, InsightKind.categoryUp);
    expect(text(i), contains('Food & Dining'));
    expect(i.message.where((m) => m.$2).map((m) => m.$1), contains('32% more'));
    expect(i.compare, ('Last week', 3100, 'This week', 4100));
    expect(i.actions.single.label, 'Set a limit');
    expect(i.actions.single.route, 'budget');
  });

  test('small_change_ignored', () {
    expect(build(thisWeek: {'Food & Dining': 3400}, lastWeek: {'Food & Dining': 3100}), isEmpty);
  });

  test('new_category_not_up', () {
    expect(build(thisWeek: {'Food & Dining': 5000}).where((i) => i.kind == InsightKind.categoryUp), isEmpty);
  });

  test('category_down_praised', () {
    final i = build(thisWeek: {'Transport': 1000}, lastWeek: {'Transport': 2000}).single;
    expect(i.kind, InsightKind.categoryDown);
    expect(text(i), contains('50% less'));
  });

  test('streak_and_rollover', () {
    final list = build(streak: 5, rollover: 3000, limit: 1500);
    expect(list.map((i) => i.kind), [InsightKind.streak, InsightKind.rollover]);
    expect(text(list.first), contains('5 days'));
    expect(build(streak: 2, rollover: 1000, limit: 1500), isEmpty);
    expect(build(rollover: 500, limit: 0), isEmpty, reason: 'no limit, no rollover insight');
  });

  test('icebox_ready_beats_saved', () {
    final list = build(wishlist: [
      WishlistItem(id: 'r', name: 'Jacket', priceCents: 6000, cooldownDays: 14, addedAt: DateTime(2026, 11, 1)),
      WishlistItem(id: 'g', name: 'Watch', priceCents: 9000, cooldownDays: 30, addedAt: DateTime(2026, 11, 1), status: 'let_go'),
    ]);
    expect(list.single.kind, InsightKind.iceboxReady);
    expect(list.single.actions.single.route, 'icebox');
  });

  test('icebox_saved_when_nothing_ready', () {
    final i = build(wishlist: [
      WishlistItem(id: 'g', name: 'Watch', priceCents: 9000, cooldownDays: 30, addedAt: DateTime(2026, 11, 1), status: 'let_go'),
    ]).single;
    expect(i.kind, InsightKind.iceboxSaved);
    expect(text(i), contains(r'$90.00'));
  });

  test('over_days_names_top_category', () {
    final i = build(
      closes: [close('2026-12-13', safe: false), close('2026-12-12'), close('2026-12-11', safe: false)],
      thisWeek: {'Shopping': 9000, 'Food & Dining': 2000},
    ).firstWhere((i) => i.kind == InsightKind.overDays);
    expect(text(i), contains('2 of the last 3 days'));
    expect(text(i), contains('Shopping'));
  });

  test('capped_at_five', () {
    final list = build(
      thisWeek: {'Food & Dining': 4100, 'Transport': 1000, 'Shopping': 9000},
      lastWeek: {'Food & Dining': 3100, 'Transport': 2000, 'Shopping': 9000},
      closes: [close('2026-12-13', safe: false), close('2026-12-12', safe: false)],
      streak: 4,
      rollover: 3000,
      wishlist: [WishlistItem(id: 'r', name: 'Jacket', priceCents: 6000, cooldownDays: 14, addedAt: DateTime(2026, 11, 1))],
    );
    expect(list.length, 5);
  });
}
