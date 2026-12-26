import 'dart:math' as math;

/// Percent change of this month's spending so far against last month's spending
/// up to the same day. Null when there is nothing to compare with.
int? trendPercent(int thisMonthToDate, int lastMonthToSameDay) {
  if (lastMonthToSameDay <= 0) return null;
  return ((thisMonthToDate - lastMonthToSameDay) * 100 / lastMonthToSameDay).round();
}

/// Last month from its 1st up to and including today's day-of-month
/// (all of it when last month is shorter).
({DateTime from, DateTime to}) lastMonthToDate(DateTime now) {
  final from = DateTime(now.year, now.month - 1, 1);
  final lastDay = DateTime(now.year, now.month, 0).day;
  return (from: from, to: DateTime(from.year, from.month, math.min(now.day, lastDay) + 1));
}

/// What the Home card shows: this month's spending against the plan and last month.
class MonthSpend {
  const MonthSpend({required this.spentCents, required this.lastMonthToDateCents, required this.budgetCents});
  final int spentCents;
  final int lastMonthToDateCents;

  /// Income − fixed bills − savings for the month, never negative.
  final int budgetCents;

  int? get trend => trendPercent(spentCents, lastMonthToDateCents);
}
