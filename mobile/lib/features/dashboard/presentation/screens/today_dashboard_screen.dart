import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/money/money.dart';
import '../../../../core/providers.dart';
import '../../../../core/ui/kit.dart';
import '../../../../core/utils/spend_velocity_tracker.dart';
import '../../../../data/day_close_service.dart';
import '../../../../domain/models.dart';
import '../../../history/history_screen.dart';
import '../../../reflections/presentation/screens/nightly_reflection_dialog.dart';
import '../../../settings/settings_screen.dart';
import '../../../wallets/money_movement_sheet.dart';
import '../../../wishlist/presentation/screens/wishlist_screen.dart';

/// Today's expenses, newest first.
final todayExpensesProvider = FutureProvider<List<Txn>>((ref) async {
  ref.watch(dataVersionProvider);
  final now = ref.watch(clockProvider)();
  final start = DateTime(now.year, now.month, now.day);
  final txns =
      await ref.watch(transactionRepositoryProvider).inRange(start, DateTime(now.year, now.month, now.day + 1));
  return txns.where((t) => t.type == TxnType.expense).toList();
});

/// Wishlist items the user let go of in the last 30 days.
final impulsesAvoidedProvider = Provider<int>((ref) {
  final now = ref.watch(clockProvider)();
  final since = now.subtract(const Duration(days: 30));
  final items = ref.watch(wishlistProvider).valueOrNull ?? const <WishlistItem>[];
  return items.where((i) => i.status == 'let_go' && i.resolvedAt != null && i.resolvedAt!.isAfter(since)).length;
});

/// Spend for each of the last 7 days, oldest first; today last.
final weekSpendProvider = FutureProvider<List<int>>((ref) async {
  final now = ref.watch(clockProvider)();
  final budget = await ref.watch(todayBudgetProvider.future);
  final closes = await ref.watch(dayCloseServiceProvider).recentCloses(7);
  final byDate = {for (final c in closes) c.date: c.spentCents};
  return [
    for (var i = 6; i >= 1; i--) byDate[dayKey(DateTime(now.year, now.month, now.day - i))] ?? 0,
    budget.spentCents,
  ];
});

/// The five most recent transactions of any kind (last 30 days).
final recentTxnsProvider = FutureProvider<List<Txn>>((ref) async {
  ref.watch(dataVersionProvider);
  final now = ref.watch(clockProvider)();
  final txns = await ref
      .watch(transactionRepositoryProvider)
      .inRange(DateTime(now.year, now.month, now.day - 30), DateTime(now.year, now.month, now.day + 1));
  return txns.take(5).toList();
});

class TodayDashboardScreen extends ConsumerWidget {
  const TodayDashboardScreen({super.key, required this.onLogSpendPressed});
  final VoidCallback onLogSpendPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budget = ref.watch(todayBudgetProvider).valueOrNull;
    if (budget == null) {
      return const Scaffold(backgroundColor: DT.bg, body: Center(child: CircularProgressIndicator(color: DT.lime)));
    }
    final now = ref.watch(clockProvider)();
    final week = ref.watch(weekSpendProvider).valueOrNull ?? const <int>[];
    final recent = ref.watch(recentTxnsProvider).valueOrNull ?? const <Txn>[];
    final wallets = ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    final impulsesAvoided = ref.watch(impulsesAvoidedProvider);
    final warning = SpendVelocityTracker.evaluateVelocity(
      todaySpent: centsToDouble(budget.spentCents),
      availableDailyCap: centsToDouble(budget.availableCents),
      nowTime: now,
    )['warningMessage'] as String?;

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: DT.lime,
          backgroundColor: DT.surface,
          onRefresh: () async => ref.read(dataVersionProvider.notifier).state++,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
            children: [
              _header(context, now),
              const SizedBox(height: 20),
              _BudgetHero(budget: budget),
              if (warning != null) ...[const SizedBox(height: 12), _PaceWarning(warning)],
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                DChip('${budget.streak} day streak', icon: Icons.local_fire_department_rounded, color: DT.amber),
                DChip('$impulsesAvoided impulses avoided', icon: Icons.ac_unit_rounded, color: DT.sky),
              ]),
              const SizedBox(height: 24),
              _quickActions(context),
              const SizedBox(height: 24),
              _spendingCard(week),
              const SizedBox(height: 24),
              SectionHeader(
                'Recent',
                action: 'See all',
                actionKey: const Key('see_all_history'),
                onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen())),
              ),
              if (recent.isEmpty)
                const DCard(child: Text('Nothing logged yet. Tap + to log your first expense.', style: DT.caption))
              else
                DCard(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Column(children: [for (final t in recent) _row(context, t, wallets, now)]),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, DateTime now) {
    final greeting = now.hour < 12 ? 'Good morning' : (now.hour < 17 ? 'Good afternoon' : 'Good evening');
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(DateFormat('EEEE, d MMMM').format(now), style: DT.caption),
          const SizedBox(height: 2),
          Text(greeting, style: DT.title.copyWith(fontSize: 22)),
        ]),
      ),
      RoundIconButton(
        icon: Icons.nightlight_round,
        tooltip: 'Nightly reflection',
        onPressed: () => showDialog(context: context, builder: (_) => const NightlyReflectionDialog()),
      ),
      const SizedBox(width: 8),
      RoundIconButton(
        key: const Key('open_settings'),
        icon: Icons.tune_rounded,
        tooltip: 'Settings',
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
      ),
    ]);
  }

  Widget _quickActions(BuildContext context) => Row(
        children: [
          for (final b in _actionButtons(context)) Expanded(child: b),
        ],
      );

  List<Widget> _actionButtons(BuildContext context) => [
        ActionButton(
          key: const Key('qa_transfer'),
          icon: Icons.swap_horiz_rounded,
          label: 'Transfer',
          color: DT.sky,
          onTap: () => MoneyMovementSheet.show(context, const MoneyMovementSheet.transfer()),
        ),
        ActionButton(
          key: const Key('qa_income'),
          icon: Icons.south_west_rounded,
          label: 'Income',
          color: DT.lime,
          onTap: () => MoneyMovementSheet.show(context, const MoneyMovementSheet.income()),
        ),
        ActionButton(
          key: const Key('qa_log'),
          icon: Icons.north_east_rounded,
          label: 'Spend',
          color: DT.coral,
          onTap: onLogSpendPressed,
        ),
        ActionButton(
          key: const Key('qa_icebox'),
          icon: Icons.ac_unit_rounded,
          label: 'Icebox',
          color: DT.purple,
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WishlistScreen())),
        ),
      ];

  Widget _spendingCard(List<int> week) {
    final total = week.fold<int>(0, (a, b) => a + b);
    return DCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Spending · last 7 days', style: DT.caption)),
          DChip('${week.where((v) => v > 0).length} active days', color: DT.purple),
        ]),
        const SizedBox(height: 6),
        MoneyText(total, style: DT.cardNumber),
        const SizedBox(height: 12),
        SpendLine(values: week, height: 110),
      ]),
    );
  }

  Widget _row(BuildContext context, Txn t, List<AccountWithBalance> wallets, DateTime now) {
    String name(String? id) => wallets.where((w) => w.account.id == id).firstOrNull?.account.name ?? 'Wallet';
    final currency = wallets.where((w) => w.account.id == t.accountId).firstOrNull?.account.currency ?? 'USD';
    final when = _when(t.occurredAt, now);
    void open() => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen()));
    return switch (t.type) {
      TxnType.expense => TxnRow(
          title: (t.note?.trim().isNotEmpty ?? false) ? t.note!.trim() : (t.category ?? 'Expense'),
          caption: '${t.category ?? 'Expense'} · $when',
          cents: t.totalCents,
          currency: currency,
          isIncome: false,
          color: DT.categoryColor(t.category ?? ''),
          icon: DT.categoryIcon(t.category ?? ''),
          onTap: open,
        ),
      TxnType.income => TxnRow(
          title: (t.note?.trim().isNotEmpty ?? false) ? t.note!.trim() : 'Income',
          caption: 'Into ${name(t.accountId)} · $when',
          cents: t.amountCents,
          currency: currency,
          isIncome: true,
          color: DT.lime,
          icon: Icons.south_west_rounded,
          onTap: open,
        ),
      TxnType.transfer => TxnRow(
          title: '${name(t.accountId)} → ${name(t.toAccountId)}',
          caption: 'Transfer · $when',
          cents: t.totalCents,
          currency: currency,
          isIncome: false,
          color: DT.sky,
          icon: Icons.swap_horiz_rounded,
          onTap: open,
        ),
    };
  }

  static String _when(DateTime at, DateTime now) {
    final d = DateTime(at.year, at.month, at.day);
    final today = DateTime(now.year, now.month, now.day);
    final days = today.difference(d).inDays;
    final time = DateFormat('HH:mm').format(at);
    if (days == 0) return 'Today $time';
    if (days == 1) return 'Yesterday';
    return DateFormat('d MMM').format(at);
  }
}

/// The lime card: what's left to spend today.
class _BudgetHero extends StatelessWidget {
  const _BudgetHero({required this.budget});
  final TodayBudget budget;

  @override
  Widget build(BuildContext context) {
    final available = budget.availableCents;
    final left = available - budget.spentCents;
    final over = left < 0;
    final progress =
        available <= 0 ? (budget.spentCents > 0 ? 1.0 : 0.0) : (budget.spentCents / available).clamp(0.0, 1.0);
    return HeroCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(over ? 'Over today\'s budget' : 'Safe to spend today',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: DT.onLime)),
          ),
          if (budget.rolloverCents > 0)
            _DarkChip(
                key: const Key('rollover_badge'),
                icon: Icons.trending_up_rounded,
                text: '+${formatCents(budget.rolloverCents)} rollover'),
        ]),
        const SizedBox(height: 6),
        KeyedSubtree(
          key: const Key('hero_left'),
          child: MoneyText(over ? 0 : left, style: DT.hero.copyWith(color: DT.onLime, fontSize: 42)),
        ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            backgroundColor: DT.onLime.withValues(alpha: 0.12),
            valueColor: AlwaysStoppedAnimation(over ? DT.danger : DT.onLime),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Row(children: [
              const Text('Spent ', style: TextStyle(fontSize: 12, color: DT.onLime, fontWeight: FontWeight.w500)),
              Flexible(
                child: Text(formatCents(budget.spentCents),
                    key: const Key('spent_today'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: DT.onLime, fontWeight: FontWeight.w800)),
              ),
              Flexible(
                child: Text(' of ${formatCents(available)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: DT.onLime, fontWeight: FontWeight.w500)),
              ),
            ]),
          ),
          if (over) ...[
            const SizedBox(width: 8),
            Flexible(
              child: _DarkChip(
                key: const Key('over_badge'),
                icon: Icons.warning_amber_rounded,
                text: 'Over by ${formatCents(-left)}',
                color: DT.danger,
              ),
            ),
          ],
        ]),
      ]),
    );
  }
}

class _DarkChip extends StatelessWidget {
  const _DarkChip({super.key, required this.icon, required this.text, this.color = DT.lime});
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: DT.onLime, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700)),
          ),
        ]),
      );
}

class _PaceWarning extends StatelessWidget {
  const _PaceWarning(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: DT.amber.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(DT.rSmall),
          border: Border.all(color: DT.amber.withValues(alpha: 0.3)),
        ),
        child: Row(children: [
          const Icon(Icons.speed_rounded, color: DT.amber, size: 20),
          const SizedBox(width: 10),
          Expanded(
              child: Text(message, style: const TextStyle(color: DT.amber, fontSize: 13, fontWeight: FontWeight.w600))),
        ]),
      );
}
