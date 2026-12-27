/// Percent change of this month's spending so far against last month's spending
/// up to the same point. Null when there is nothing to compare with.
int? trendPercent(int thisMonthToDate, int lastMonthToSameDay) {
  if (lastMonthToSameDay <= 0) return null;
  return ((thisMonthToDate - lastMonthToSameDay) * 100 / lastMonthToSameDay).round();
}

/// The budget month holding [now]: from the last [payday] (1–28) up to the next.
({DateTime from, DateTime to}) monthWindow(DateTime now, {int payday = 1}) {
  final d = payday.clamp(1, 28);
  final from = now.day >= d ? DateTime(now.year, now.month, d) : DateTime(now.year, now.month - 1, d);
  return (from: from, to: DateTime(from.year, from.month + 1, d));
}

/// The previous budget month from its start up to the same number of days in as
/// today, today included (never past its end).
({DateTime from, DateTime to}) lastMonthToDate(DateTime now, {int payday = 1}) {
  final current = monthWindow(now, payday: payday);
  final from = DateTime(current.from.year, current.from.month - 1, current.from.day);
  final daysIn = DateTime(now.year, now.month, now.day).difference(current.from).inDays;
  final to = DateTime(from.year, from.month, from.day + daysIn + 1);
  return (from: from, to: to.isAfter(current.from) ? current.from : to);
}

/// What the Home card shows: this month's spending against the plan and last month.
class MonthSpend {
  const MonthSpend({
    required this.spentCents,
    required this.lastMonthToDateCents,
    required this.budgetCents,
    this.todayCents = 0,
    this.lastWeekCents = 0,
  });
  final int spentCents;
  final int lastMonthToDateCents;

  /// Spent today, and over the 7 days before today.
  final int todayCents;
  final int lastWeekCents;

  /// An ordinary day lately: the last 7 days' spending over 7 (quiet days count).
  int get usualDayCents => lastWeekCents ~/ 7;

  /// Today against the usual day, in %, or null with no recent spending.
  int? get todayTrend => trendPercent(todayCents, usualDayCents);

  /// Income − fixed bills − savings for the month, never negative.
  final int budgetCents;

  int? get trend => trendPercent(spentCents, lastMonthToDateCents);
}
