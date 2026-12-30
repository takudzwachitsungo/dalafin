import '../plan_sheet.dart';
import '../../../../domain/month_spend.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/money/money.dart';
import '../../../../core/providers.dart';
import '../../../../core/ui/kit.dart';
import '../../../../domain/budget_engine.dart';
import '../../../../domain/reports_engine.dart';
import '../../../log_spend/presentation/screens/log_spend_screen.dart';

enum ReportPeriod { week, month, year }

class ReportData {
  const ReportData(this.wins, this.heat, this.categories,
      {required this.dailyByCategory, required this.budgetSoFarCents});
  final WeeklyWins wins;
  final List<(String, HeatStatus)> heat; // oldest first

  /// Everything spent, fixed bills included.
  final List<CategoryProgress> categories;

  /// The same without fixed bills: what the ring compares with the budget, which has them taken off.
  final List<(String, int)> dailyByCategory;

  /// Daily limit × days in the period so far (the ring's "of $X").
  final int budgetSoFarCents;

  int get spentCents => dailyByCategory.fold(0, (a, c) => a + c.$2);
  int get billsCents => categories.fold(0, (a, c) => a + c.spentCents) - spentCents;
}

final reportPeriodProvider = StateProvider<ReportPeriod>((ref) => ReportPeriod.month);

final reportProvider = FutureProvider.family<ReportData, ReportPeriod>((ref, period) async {
  ref.watch(dataVersionProvider);
  await ref.watch(todayBudgetProvider.future); // closes missed days first
  final now = ref.watch(clockProvider)();
  final today = DateTime(now.year, now.month, now.day);
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  final from = switch (period) {
    ReportPeriod.week => DateTime(now.year, now.month, now.day - 6),
    ReportPeriod.month => monthWindow(now, payday: ref.watch(paydayProvider)).from,
    ReportPeriod.year => DateTime(now.year),
  };
  // The budget only accrues from the day the user started, not from before onboarding.
  final start = ref.watch(settingsProvider).startDate;
  final budgetFrom = start != null && DateTime(start.year, start.month, start.day).isAfter(from)
      ? DateTime(start.year, start.month, start.day)
      : from;
  final days = tomorrow.difference(budgetFrom).inDays.clamp(0, 366);
  final closes = await ref.watch(dayCloseServiceProvider).recentCloses(30);
  final items = await ref.watch(wishlistRepositoryProvider).list();
  final txns = ref.watch(transactionRepositoryProvider);
  final spent = {
    for (final c in expenseCategories) c: 0,
    ...await txns.expenseByCategory(from, tomorrow),
  };
  final daily = await txns.expenseByCategory(from, tomorrow, bills: false);
  final limits = period == ReportPeriod.month ? await txns.getCategoryLimits() : const <String, int>{};
  return ReportData(
    weeklyWins(last14NewestFirst: closes.take(14).toList(), items: items, now: now),
    heatMap(closes.reversed.toList()),
    categoryProgress(spent, limits),
    dailyByCategory: [for (final e in daily.entries) (e.key, e.value)]..sort((a, b) => b.$2.compareTo(a.$2)),
    budgetSoFarCents: dailyLimitCents(ref.watch(settingsProvider), today) * days,
  );
});

class TrendsReportsScreen extends ConsumerWidget {
  const TrendsReportsScreen({super.key, this.onAdd});

  /// Opens Log Spend; the "+" in the header.
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(reportPeriodProvider);
    final data = ref.watch(reportProvider(period)).valueOrNull;
    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        bottom: false,
        child: data == null
            ? Center(child: CircularProgressIndicator(color: DT.limeInk))
            : ListView(
                padding: pagePadding(bottom: 28),
                children: [
                  PageHeader(
                    title: 'Budget',
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      RoundIconButton(
                        key: const Key('edit_plan'),
                        icon: Iconsax.setting_4_copy,
                        tooltip: 'Edit monthly plan',
                        onPressed: () => showPlanSheet(context),
                      ),
                      const SizedBox(width: 8),
                      RoundIconButton(
                      key: const Key('budget_add'),
                      icon: Iconsax.add_copy,
                      tooltip: 'Log an expense',
                      onPressed: onAdd ??
                          () => Navigator.of(context).push(
                              MaterialPageRoute(fullscreenDialog: true, builder: (_) => const LogSpendScreen())),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  SegmentedPills(
                    keyPrefix: 'period',
                    options: const ['Week', 'Month', 'Year'],
                    selected: period.index,
                    onChanged: (i) => ref.read(reportPeriodProvider.notifier).state = ReportPeriod.values[i],
                  ),
                  const SizedBox(height: 28),
                  Center(child: _ring(data)),
                  if (data.billsCents > 0) ...[
                    const SizedBox(height: 12),
                    Text('Plus ${formatCents(data.billsCents)} in fixed bills',
                        key: const Key('ring_bills'), style: DT.caption, textAlign: TextAlign.center),
                  ],
                  const SizedBox(height: 28),
                  // Like the reference: only categories with spending (or a limit to watch).
                  for (final c in data.categories.where((c) => c.spentCents > 0 || c.limitCents != null))
                    CategoryBar(
                      category: c.category,
                      spentCents: c.spentCents,
                      limitCents: c.limitCents,
                      maxCents: data.categories.first.spentCents,
                      onTap: period == ReportPeriod.month ? () => _editLimit(context, ref, c) : null,
                    ),
                  if (period == ReportPeriod.month) _setLimitRow(context, ref, data),
                  const SizedBox(height: 24),
                  const SectionHeader('Last 7 days'),
                  _winsCard(data.wins),
                  const SizedBox(height: 24),
                  const SectionHeader('30-day pattern'),
                  DCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      HeatGrid(days: data.heat),
                      const SizedBox(height: 14),
                      Wrap(spacing: 14, runSpacing: 6, children: [
                        _Legend(color: DT.limeInk, label: 'Under'),
                        _Legend(color: DT.amber, label: 'Close'),
                        _Legend(color: DT.danger, label: 'Over'),
                      ]),
                    ]),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _ring(ReportData data) {
    final spent = data.spentCents;
    final budget = data.budgetSoFarCents;
    final percent = budget <= 0 ? 0 : (spent * 100 / budget).round();
    final onTrack = spent <= budget;
    return BudgetRing(
      size: 200,
      stroke: 18,
      budgetCents: data.budgetSoFarCents,
      segments: [for (final (category, cents) in data.dailyByCategory) (DT.categoryColor(category), cents)],
      center: spent == 0
          ? Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Iconsax.chart_2_copy, color: DT.text3, size: 28),
              SizedBox(height: 6),
              Text('No spending yet', style: DT.caption, textAlign: TextAlign.center),
            ])
          : Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Spent of ${formatCents(budget)}', style: DT.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              KeyedSubtree(key: const Key('ring_total'), child: MoneyText(spent, style: DT.hero.copyWith(fontSize: 30))),
              const SizedBox(height: 8),
              DChip('$percent% · ${onTrack ? 'on track' : 'over'}', color: onTrack ? DT.limeInk : DT.danger),
            ]),
    );
  }

  Widget _winsCard(WeeklyWins w) {
    final change = w.percentChange;
    return DCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Spent this week', style: DT.caption)),
          if (change != null)
            DChip(
              change <= 0 ? '▼ ${change.abs()}% vs last week' : '▲ $change% vs last week',
              color: change <= 0 ? DT.limeInk : DT.coral,
            ),
        ]),
        const SizedBox(height: 4),
        MoneyText(w.spentThisWeekCents, style: DT.cardNumber),
        const SizedBox(height: 18),
        Row(children: [
          _Stat(label: 'Safe days', value: '${w.safeDays} / 7'),
          _Stat(label: 'Impulses blocked', value: '${w.impulsesResisted}'),
          _Stat(label: 'Saved', value: formatCents(w.savedCents)),
        ]),
      ]),
    );
  }

  /// "Set a limit" for a category that has no spending yet; tapping a listed category edits its limit.
  Widget _setLimitRow(BuildContext context, WidgetRef ref, ReportData data) {
    final free = [for (final c in data.categories) if (c.limitCents == null) c];
    if (free.isEmpty) return const SizedBox.shrink();
    return InkWell(
      key: const Key('add_category_limit'),
      borderRadius: BorderRadius.circular(DT.rSmall),
      onTap: () async {
        final picked = await showFormSheet<String>(
          context,
          FormSheet(
            title: 'Set a monthly limit',
            icon: Iconsax.chart_21_copy,
            submitLabel: 'Cancel',
            onSubmit: () => Navigator.pop(context),
            children: [
              Text('Pick a category. Tap any listed category later to change its limit.', style: DT.caption),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final c in free)
                  Builder(
                    builder: (sheet) => SelectPill(
                      key: Key('limitcat_${c.category}'),
                      label: c.category,
                      icon: DT.categoryIcon(c.category),
                      color: DT.categoryColor(c.category),
                      selected: false,
                      onTap: () => Navigator.pop(sheet, c.category),
                    ),
                  ),
              ]),
            ],
          ),
        );
        if (picked == null || !context.mounted) return;
        await _editLimit(context, ref, free.firstWhere((c) => c.category == picked));
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: DT.surfaceHigh, borderRadius: BorderRadius.circular(10)),
            child: Icon(Iconsax.add_copy, size: 18, color: DT.text2),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text('Set a limit for a category', style: DT.label.copyWith(color: DT.text2))),
          Icon(Iconsax.arrow_right_3_copy, size: 16, color: DT.text3),
        ]),
      ),
    );
  }

  Future<void> _editLimit(BuildContext context, WidgetRef ref, CategoryProgress progress) async {
    final cents = await showFormSheet<int>(context, _LimitDialog(category: progress.category, current: progress.limitCents));
    if (cents == null) return;
    await ref.read(transactionRepositoryProvider).setCategoryLimit(progress.category, cents);
    ref.read(dataVersionProvider.notifier).state++;
  }
}

class _LimitDialog extends StatefulWidget {
  const _LimitDialog({required this.category, this.current});
  final String category;
  final int? current;

  @override
  State<_LimitDialog> createState() => _LimitDialogState();
}

class _LimitDialogState extends State<_LimitDialog> {
  late final _field = TextEditingController(
      text: widget.current == null ? '' : '${widget.current! ~/ 100}.${(widget.current! % 100).toString().padLeft(2, '0')}');

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _field.text.trim();
    final cents = text.isEmpty ? 0 : parseToCents(text);
    return FormSheet(
      title: '${widget.category} limit',
      icon: DT.categoryIcon(widget.category),
      iconColor: DT.categoryColor(widget.category),
      submitLabel: 'Save',
      onSubmit: cents == null ? null : () => Navigator.pop(context, cents),
      children: [
        DTextField(
          key: const Key('limit_field'),
          controller: _field,
          autofocus: true,
          label: 'Monthly limit · leave empty to remove',
          hint: '0.00',
          prefix: r'$ ',
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: DT.bodyStrong.copyWith(fontSize: 18))),
          const SizedBox(height: 2),
          Text(label, style: DT.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      );
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(label, style: DT.caption),
      ]);
}
