import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/budget_engine.dart';
import 'package:dalafin/domain/models.dart';

const s = BudgetSettings(monthlyIncomeCents: 60000, fixedExpensesCents: 15000, savingsTargetCents: 0);

DayClose d(bool safe) =>
    DayClose(date: 'x', limitCents: 0, spentCents: 0, rolloverInCents: 0, rolloverOutCents: 0, wasSafe: safe);

void main() {
  test('limit_uses_days_in_month', () {
    expect(dailyLimitCents(s, DateTime(2026, 11, 10)), 1500);
    expect(dailyLimitCents(s, DateTime(2026, 12, 10)), 1451);
    expect(dailyLimitCents(s, DateTime(2027, 2, 10)), 1607);
  });

  test('limit_subtracts_savings', () {
    expect(dailyLimitCents(s.copyWith(savingsTargetCents: 15000), DateTime(2026, 11, 1)), 1000);
  });

  test('limit_never_negative', () {
    expect(dailyLimitCents(s.copyWith(fixedExpensesCents: 70000), DateTime(2026, 11, 1)), 0);
  });

  test('close_underspend', () {
    final c = closeDay(date: '2026-12-01', limitCents: 1500, spentCents: 1000, rolloverInCents: 0);
    expect(c.rolloverOutCents, 500);
    expect(c.wasSafe, isTrue);
    expect(c.date, '2026-12-01');
    expect(c.limitCents, 1500);
    expect(c.spentCents, 1000);
    expect(c.rolloverInCents, 0);
  });

  test('close_rollover_cap', () {
    final c = closeDay(date: 'x', limitCents: 1500, spentCents: 0, rolloverInCents: 4000);
    expect(c.rolloverOutCents, 4500);
  });

  test('close_exact_is_safe', () {
    final c = closeDay(date: 'x', limitCents: 1500, spentCents: 1500, rolloverInCents: 0);
    expect(c.wasSafe, isTrue);
    expect(c.rolloverOutCents, 0);
  });

  test('close_overspend', () {
    final c = closeDay(date: 'x', limitCents: 1500, spentCents: 1600, rolloverInCents: 0);
    expect(c.wasSafe, isFalse);
    expect(c.rolloverOutCents, 0);
  });

  test('rollover_counts_toward_safe', () {
    final c = closeDay(date: 'x', limitCents: 1500, spentCents: 1800, rolloverInCents: 500);
    expect(c.wasSafe, isTrue);
    expect(c.rolloverOutCents, 200);
  });

  test('streak_counts_consecutive_safe', () {
    expect(currentStreak([d(true), d(true), d(false), d(true)]), 2);
    expect(currentStreak([d(false), d(true)]), 0);
    expect(currentStreak([]), 0);
  });
}
