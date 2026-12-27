import 'dart:math' as math;
import 'models.dart';

/// Max rollover carried into a day, in multiples of the daily limit.
const int rolloverCapDays = 3;

/// Safe daily spend: (income − fixed − savings) / days in [day]'s month,
/// floored to the cent, never negative (Design Decision 6).
int dailyLimitCents(BudgetSettings s, DateTime day) {
  final disposable = s.monthlyIncomeCents - s.fixedExpensesCents - s.savingsTargetCents;
  if (disposable <= 0) return 0;
  final daysInMonth = DateTime(day.year, day.month + 1, 0).day;
  return disposable ~/ daysInMonth;
}

/// Closes one day (Design Decision 7).
DayClose closeDay({
  required String date,
  required int limitCents,
  required int spentCents,
  required int rolloverInCents,
}) {
  final available = limitCents + rolloverInCents;
  final unspent = math.max(0, available - spentCents);
  return DayClose(
    date: date,
    limitCents: limitCents,
    spentCents: spentCents,
    rolloverInCents: rolloverInCents,
    rolloverOutCents: math.min(unspent, rolloverCapDays * limitCents),
    wasSafe: spentCents <= available,
  );
}

/// Consecutive safe days counting back from the newest close (Design Decision 8).
int currentStreak(List<DayClose> newestFirst) {
  var streak = 0;
  for (final c in newestFirst) {
    if (!c.wasSafe) break;
    streak++;
  }
  return streak;
}
