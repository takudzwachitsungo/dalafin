import '../core/money/money.dart';
import 'models.dart';
import 'wishlist_rules.dart';

enum InsightKind { categoryUp, categoryDown, streak, rollover, iceboxReady, iceboxSaved, overDays }

class InsightAction {
  const InsightAction(this.label, this.route);
  final String label;

  /// 'budget' or 'icebox'.
  final String route;
}

/// One chat-style card. [message] is a list of (text, highlight) spans.
class Insight {
  const Insight({required this.kind, required this.title, required this.message, this.compare, this.actions = const []});
  final InsightKind kind;
  final String title;
  final List<(String, bool)> message;
  final (String, int, String, int)? compare;
  final List<InsightAction> actions;

  bool get isWarning => kind == InsightKind.categoryUp || kind == InsightKind.overDays;
}

const _minChangePercent = 20;
const _minChangeCents = 500;
const _minStreak = 3;
const _maxInsights = 5;

/// Deterministic, on-device insights. Order and thresholds follow the design doc.
List<Insight> buildInsights({
  required Map<String, int> thisWeekByCategory,
  required Map<String, int> lastWeekByCategory,
  required List<DayClose> recentClosesNewestFirst,
  required int streak,
  required int rolloverCents,
  required int dailyLimitCents,
  required List<WishlistItem> wishlist,
  required DateTime now,
}) {
  final out = <Insight>[];

  // Week-on-week change per category that had spend last week.
  (String, int, int, int)? biggestUp, biggestDown; // category, last, this, percent
  for (final entry in lastWeekByCategory.entries) {
    final last = entry.value;
    if (last <= 0) continue;
    final current = thisWeekByCategory[entry.key] ?? 0;
    final diff = current - last;
    if (diff.abs() < _minChangeCents) continue;
    final percent = (diff * 100 / last).round();
    if (percent.abs() < _minChangePercent) continue;
    final candidate = (entry.key, last, current, percent);
    if (diff > 0 && (biggestUp == null || diff > biggestUp.$3 - biggestUp.$2)) biggestUp = candidate;
    if (diff < 0 && (biggestDown == null || diff < biggestDown.$3 - biggestDown.$2)) biggestDown = candidate;
  }
  if (biggestUp case (final cat, final last, final current, final percent)) {
    out.add(Insight(
      kind: InsightKind.categoryUp,
      title: 'Spending is up',
      message: [
        ('You spent ', false),
        ('$percent% more', true),
        (' on $cat than last week (${formatCents(current)} vs ${formatCents(last)}).', false),
      ],
      compare: ('Last week', last, 'This week', current),
      actions: const [InsightAction('Set a limit', 'budget')],
    ));
  }
  if (biggestDown case (final cat, final last, final current, final percent)) {
    out.add(Insight(
      kind: InsightKind.categoryDown,
      title: 'Nice cut',
      message: [
        ('You spent ', false),
        ('${percent.abs()}% less', true),
        (' on $cat than last week. That\'s ${formatCents(last - current)} kept.', false),
      ],
      compare: ('Last week', last, 'This week', current),
    ));
  }

  if (streak >= _minStreak) {
    out.add(Insight(
      kind: InsightKind.streak,
      title: 'On a streak',
      message: [('$streak days', true), (' under budget in a row. Keep it going tonight.', false)],
    ));
  }

  if (dailyLimitCents > 0 && rolloverCents >= dailyLimitCents) {
    out.add(Insight(
      kind: InsightKind.rollover,
      title: 'Rollover banked',
      message: [
        ('You\'ve banked ', false),
        (formatCents(rolloverCents), true),
        (' of rollover. Today can be a bigger day if you need it.', false),
      ],
    ));
  }

  final ready = wishlist.where((w) => effectiveStatus(w, now) == 'ready').toList();
  final savedCents = wishlist.where((w) => w.status == 'let_go').fold<int>(0, (a, w) => a + w.priceCents);
  if (ready.isNotEmpty) {
    out.add(Insight(
      kind: InsightKind.iceboxReady,
      title: 'Icebox',
      message: [
        (ready.length == 1 ? '1 item' : '${ready.length} items', true),
        (' finished cooling off. Still want ${ready.length == 1 ? 'it' : 'them'}?', false),
      ],
      actions: const [InsightAction('Open Icebox', 'icebox')],
    ));
  } else if (savedCents > 0) {
    out.add(Insight(
      kind: InsightKind.iceboxSaved,
      title: 'Icebox',
      message: [('Letting go has saved you ', false), (formatCents(savedCents), true), ('.', false)],
      actions: const [InsightAction('Open Icebox', 'icebox')],
    ));
  }

  final window = recentClosesNewestFirst.take(7).toList();
  final overCount = window.where((c) => !c.wasSafe).length;
  if (overCount >= 2) {
    final top = thisWeekByCategory.entries.where((e) => e.value > 0).fold<MapEntry<String, int>?>(
        null, (best, e) => best == null || e.value > best.value ? e : best);
    out.add(Insight(
      kind: InsightKind.overDays,
      title: 'Watch out',
      message: [
        ('$overCount of the last ${window.length} days', true),
        (' went over budget.', false),
        if (top != null) (' Most of this week\'s spending went on ${top.key}.', false),
      ],
      actions: const [InsightAction('See budget', 'budget')],
    ));
  }

  return out.take(_maxInsights).toList();
}
