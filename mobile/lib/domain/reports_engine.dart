import 'dart:math' as math;
import 'budget_engine.dart';
import 'models.dart';

class WeeklyWins {
  final int spentThisWeekCents;
  final int spentLastWeekCents;

  /// Change in spend vs last week, in whole percent; null without last-week spend.
  final int? percentChange;
  final int impulsesResisted;
  final int safeDays;
  final int streak;

  /// Unspent daily limit this week (overspent days count as 0).
  final int savedCents;

  const WeeklyWins({
    required this.spentThisWeekCents,
    required this.spentLastWeekCents,
    required this.percentChange,
    required this.impulsesResisted,
    required this.safeDays,
    required this.streak,
    required this.savedCents,
  });
}

WeeklyWins weeklyWins({
  required List<DayClose> last14NewestFirst,
  required List<WishlistItem> items,
  required DateTime now,
}) {
  final thisWeek = last14NewestFirst.take(7).toList();
  final lastWeek = last14NewestFirst.skip(7).take(7).toList();
  int spent(List<DayClose> days) => days.fold(0, (s, d) => s + d.spentCents);
  final spentThis = spent(thisWeek);
  final spentLast = spent(lastWeek);
  final since = now.subtract(const Duration(days: 7));
  return WeeklyWins(
    spentThisWeekCents: spentThis,
    spentLastWeekCents: spentLast,
    percentChange: spentLast == 0 ? null : ((spentThis - spentLast) * 100 / spentLast).round(),
    impulsesResisted:
        items.where((i) => i.status == 'let_go' && i.resolvedAt != null && i.resolvedAt!.isAfter(since)).length,
    safeDays: thisWeek.where((d) => d.wasSafe).length,
    streak: currentStreak(last14NewestFirst),
    savedCents: thisWeek.fold(0, (s, d) => s + math.max(0, d.limitCents - d.spentCents)),
  );
}

enum HeatStatus { safe, close, over }

/// Per-day status against what was available (limit + rollover):
/// under 80% safe, 80–100% close, above 100% over.
List<(String, HeatStatus)> heatMap(List<DayClose> days) => [
      for (final d in days) (d.date, _heat(d.spentCents, d.availableCents)),
    ];

HeatStatus _heat(int spent, int available) {
  if (available <= 0) return spent > 0 ? HeatStatus.over : HeatStatus.safe;
  if (spent * 100 < available * 80) return HeatStatus.safe;
  if (spent <= available) return HeatStatus.close;
  return HeatStatus.over;
}

class CategoryProgress {
  final String category;
  final int spentCents;
  final int? limitCents;
  const CategoryProgress(this.category, this.spentCents, this.limitCents);
  bool get isOver => limitCents != null && spentCents > limitCents!;
}

/// Month-to-date spend per category with optional limits; most spent first.
List<CategoryProgress> categoryProgress(Map<String, int> spent, Map<String, int> limits) {
  final categories = {...spent.keys, ...limits.keys};
  final list = [for (final c in categories) CategoryProgress(c, spent[c] ?? 0, limits[c])];
  list.sort((a, b) => b.spentCents.compareTo(a.spentCents));
  return list;
}
