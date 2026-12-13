import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/money/money.dart';
import '../../../../core/providers.dart';
import '../../../../domain/models.dart';
import '../../../../domain/reports_engine.dart';
import '../../../log_spend/presentation/screens/log_spend_screen.dart';

class ReportData {
  const ReportData(this.wins, this.heat, this.categories);
  final WeeklyWins wins;
  final List<(String, HeatStatus)> heat; // oldest first
  final List<CategoryProgress> categories;
}

final reportProvider = FutureProvider<ReportData>((ref) async {
  ref.watch(dataVersionProvider);
  await ref.watch(todayBudgetProvider.future); // closes missed days first
  final now = ref.watch(clockProvider)();
  final closes = await ref.watch(dayCloseServiceProvider).recentCloses(30);
  final items = await ref.watch(wishlistRepositoryProvider).list();
  final txns = ref.watch(transactionRepositoryProvider);
  final monthStart = DateTime(now.year, now.month);
  final spent = {
    for (final c in expenseCategories) c: 0,
    ...await txns.expenseByCategory(monthStart, DateTime(now.year, now.month, now.day + 1)),
  };
  return ReportData(
    weeklyWins(last14NewestFirst: closes.take(14).toList(), items: items, now: now),
    heatMap(closes.reversed.toList()),
    categoryProgress(spent, await txns.getCategoryLimits()),
  );
});

class TrendsReportsScreen extends ConsumerWidget {
  const TrendsReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(reportProvider).valueOrNull;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Weekly Report', style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold)),
      ),
      body: data == null
          ? const Center(child: CircularProgressIndicator(color: AppColors.primaryEmerald))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Last 7 days', style: TextStyle(color: AppColors.textSecondary, fontSize: 14)),
                  const SizedBox(height: 16),
                  _winsCard(data.wins),
                  const SizedBox(height: 24),
                  const Text('30-Day Spending Pattern',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                  const SizedBox(height: 12),
                  _heatMap(data.heat),
                  const SizedBox(height: 24),
                  const Text('Category Limits (this month)',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                  const SizedBox(height: 4),
                  const Text('Tap a category to set its monthly limit.',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                  const SizedBox(height: 12),
                  for (final c in data.categories) _CategoryRow(progress: c),
                ],
              ),
            ),
    );
  }

  static String _headline(WeeklyWins w) {
    final change = w.percentChange;
    if (change == null) return 'Keep logging: next week you will see how you compare.';
    if (change < 0) return 'You spent ${-change}% less than last week!';
    if (change == 0) return 'Same spending as last week. Steady!';
    return 'You spent $change% more than last week. A fresh week starts tomorrow.';
  }

  Widget _winsCard(WeeklyWins w) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF059669), Color(0xFF2563EB)]),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.emoji_events, color: Colors.amber, size: 24),
                SizedBox(width: 8),
                Text('Weekly Wins 🎉', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
              ],
            ),
            const SizedBox(height: 12),
            Text(_headline(w), style: const TextStyle(color: Colors.white70, fontSize: 14)),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _WinStatItem(label: 'Safe Days', value: '${w.safeDays} / 7'),
                _WinStatItem(label: 'Impulses Blocked', value: '${w.impulsesResisted}'),
                _WinStatItem(label: 'Saved', value: formatCents(w.savedCents)),
              ],
            ),
          ],
        ),
      );

  Widget _heatMap(List<(String, HeatStatus)> heat) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.glassBorder),
        ),
        child: Column(
          children: [
            if (heat.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('Your pattern appears after your first full day.',
                    style: TextStyle(color: AppColors.textSecondary)),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                ),
                itemCount: heat.length,
                itemBuilder: (ctx, i) {
                  final (date, status) = heat[i];
                  final color = switch (status) {
                    HeatStatus.safe => AppColors.safeGreen.withValues(alpha: 0.3),
                    HeatStatus.close => AppColors.warningOrange.withValues(alpha: 0.7),
                    HeatStatus.over => AppColors.dangerRed.withValues(alpha: 0.8),
                  };
                  return Container(
                    key: Key('heat_$date'),
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
                    alignment: Alignment.center,
                    child: Text('${DateTime.parse(date).day}',
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                  );
                },
              ),
            const SizedBox(height: 12),
            const Wrap(
              alignment: WrapAlignment.spaceEvenly,
              spacing: 12,
              runSpacing: 6,
              children: [
                _LegendItem(color: AppColors.safeGreen, label: 'Under Cap'),
                _LegendItem(color: AppColors.warningOrange, label: '80-100% Cap'),
                _LegendItem(color: AppColors.dangerRed, label: 'Over Cap'),
              ],
            ),
          ],
        ),
      );
}

class _CategoryRow extends ConsumerWidget {
  const _CategoryRow({required this.progress});
  final CategoryProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final limit = progress.limitCents;
    final ratio = limit == null || limit == 0 ? 0.0 : progress.spentCents / limit;
    final color = limit == null
        ? AppColors.textSecondary
        : ratio > 1
            ? AppColors.dangerRed
            : ratio >= 0.8
                ? AppColors.warningOrange
                : AppColors.safeGreen;
    return GestureDetector(
      onTap: () => _editLimit(context, ref),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.glassBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(progress.category,
                      style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                ),
                Text(
                  limit == null
                      ? '${formatCents(progress.spentCents)} · no limit'
                      : '${formatCents(progress.spentCents)} / ${formatCents(limit)}',
                  style: TextStyle(color: color, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            if (limit != null) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: ratio.clamp(0.0, 1.0),
                  minHeight: 8,
                  backgroundColor: AppColors.surfaceLight,
                  valueColor: AlwaysStoppedAnimation<Color>(color),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _editLimit(BuildContext context, WidgetRef ref) async {
    final cents = await showDialog<int>(
      context: context,
      builder: (_) => _LimitDialog(category: progress.category, current: progress.limitCents),
    );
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
    return AlertDialog(
      title: Text('${widget.category} limit'),
      content: TextField(
        key: const Key('limit_field'),
        controller: _field,
        autofocus: true,
        onChanged: (_) => setState(() {}),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Monthly limit', prefixText: r'$ ', helperText: 'Leave empty to remove'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: cents == null ? null : () => Navigator.pop(context, cents), child: const Text('Save')),
      ],
    );
  }
}

class _WinStatItem extends StatelessWidget {
  final String label;
  final String value;

  const _WinStatItem({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ],
      );
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendItem({required this.color, required this.label});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(color: AppColors.textSecondary, fontSize: 11)),
        ],
      );
}
