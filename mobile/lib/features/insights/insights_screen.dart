import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/insights_engine.dart';
import '../wishlist/presentation/screens/wishlist_screen.dart';

/// Insights from the last two calendar weeks (today plus the 6 days before, vs the 7 before that).
final insightsProvider = FutureProvider<List<Insight>>((ref) async {
  ref.watch(dataVersionProvider);
  final now = ref.watch(clockProvider)();
  final today = DateTime(now.year, now.month, now.day);
  final weekStart = DateTime(today.year, today.month, today.day - 6);
  final lastWeekStart = DateTime(today.year, today.month, today.day - 13);
  final tomorrow = DateTime(today.year, today.month, today.day + 1);
  final txns = ref.watch(transactionRepositoryProvider);
  final budget = await ref.watch(todayBudgetProvider.future);
  return buildInsights(
    thisWeekByCategory: await txns.expenseByCategory(weekStart, tomorrow),
    lastWeekByCategory: await txns.expenseByCategory(lastWeekStart, weekStart),
    recentClosesNewestFirst: await ref.watch(dayCloseServiceProvider).recentCloses(7),
    streak: budget.streak,
    rolloverCents: budget.rolloverCents,
    dailyLimitCents: budget.limitCents,
    wishlist: await ref.watch(wishlistProvider.future),
    now: now,
  );
});

class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key, this.onSwitchTab});

  /// Lets an insight jump to another tab (Budget = 1).
  final ValueChanged<int>? onSwitchTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final insights = ref.watch(insightsProvider);
    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: DT.lime,
          backgroundColor: DT.surface,
          onRefresh: () async => ref.read(dataVersionProvider.notifier).state++,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
            children: [
              const _Header(),
              const SizedBox(height: 24),
              ...insights.when(
                loading: () => [const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: DT.lime)))],
                error: (e, _) => [Text('Couldn\'t load insights: $e', style: DT.caption)],
                data: (list) => list.isEmpty
                    ? [const _Empty()]
                    : [
                        for (final i in list) ...[
                          _InsightCard(insight: i, onAction: (a) => _act(context, a)),
                          const SizedBox(height: 12),
                        ],
                      ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _act(BuildContext context, InsightAction action) {
    switch (action.route) {
      case 'icebox':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WishlistScreen()));
      case 'budget':
        onSwitchTab?.call(1);
    }
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) => Row(children: [
        Container(
          width: 48,
          height: 48,
          padding: const EdgeInsets.all(2.5),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: SweepGradient(colors: [DT.lime, DT.purple, DT.sky, DT.coral, DT.lime]),
          ),
          child: Container(
            decoration: const BoxDecoration(color: DT.bg, shape: BoxShape.circle),
            child: const Icon(Icons.auto_awesome_rounded, color: DT.lime, size: 20),
          ),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Dalafin Insights', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: DT.text)),
            SizedBox(height: 2),
            Row(children: [
              Icon(Icons.circle, size: 7, color: DT.lime),
              SizedBox(width: 6),
              Flexible(child: Text('Based on your spending · on this phone', style: DT.caption, overflow: TextOverflow.ellipsis)),
            ]),
          ]),
        ),
      ]);
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => const DCard(
        padding: EdgeInsets.all(24),
        child: Column(children: [
          IconTile(icon: Icons.auto_awesome_rounded, color: DT.lime, size: 52),
          SizedBox(height: 16),
          Text('Log a few days of spending and your insights show up here.',
              textAlign: TextAlign.center, style: TextStyle(color: DT.text2, fontSize: 14, height: 1.4)),
        ]),
      );
}

class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.insight, required this.onAction});
  final Insight insight;
  final ValueChanged<InsightAction> onAction;

  @override
  Widget build(BuildContext context) {
    final accent = insight.isWarning ? DT.coral : DT.lime;
    final compare = insight.compare;
    return DCard(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.auto_awesome_rounded, size: 15, color: accent),
          const SizedBox(width: 6),
          Text(insight.title, style: DT.label),
        ]),
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(children: [
            for (final (text, highlight) in insight.message)
              TextSpan(
                text: text,
                style: highlight ? TextStyle(color: accent, fontWeight: FontWeight.w700) : null,
              ),
          ]),
          style: const TextStyle(color: DT.text, fontSize: 14.5, height: 1.45),
        ),
        if (compare != null) ...[
          const SizedBox(height: 14),
          _CompareBar(label: compare.$1, cents: compare.$2, max: _max(compare), color: DT.text3),
          const SizedBox(height: 8),
          _CompareBar(label: compare.$3, cents: compare.$4, max: _max(compare), color: accent),
        ],
        if (insight.actions.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in insight.actions)
              GestureDetector(
                key: Key('insight_action_${a.route}'),
                onTap: () => onAction(a),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: DT.surfaceHigh,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: DT.stroke),
                  ),
                  child: Text(a.label, style: DT.caption.copyWith(color: DT.text, fontWeight: FontWeight.w600)),
                ),
              ),
          ]),
        ],
      ]),
    );
  }

  static int _max((String, int, String, int) c) => c.$2 > c.$4 ? c.$2 : c.$4;
}

class _CompareBar extends StatelessWidget {
  const _CompareBar({required this.label, required this.cents, required this.max, required this.color});
  final String label;
  final int cents;
  final int max;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, style: DT.caption)),
          Text(formatCents(cents), style: DT.caption.copyWith(color: color == DT.text3 ? DT.text2 : color, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: max == 0 ? 0 : cents / max,
            minHeight: 6,
            backgroundColor: DT.surfaceHigh,
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
      ]);
}
