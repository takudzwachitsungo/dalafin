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
      return Scaffold(backgroundColor: DT.bg, body: Center(child: CircularProgressIndicator(color: DT.limeInk)));
    }
    final now = ref.watch(clockProvider)();
    final week = ref.watch(weekSpendProvider).valueOrNull ?? const <int>[];
    final recent = ref.watch(recentTxnsProvider).valueOrNull ?? const <Txn>[];
    final wallets = ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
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
          color: DT.limeInk,
          backgroundColor: DT.surface,
          onRefresh: () async => ref.read(dataVersionProvider.notifier).state++,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 120),
            children: [
              _header(context, now),
              const SizedBox(height: 18),
              _BudgetHero(budget: budget),
              if (warning != null) ...[const SizedBox(height: 12), _PaceWarning(warning)],
              const SizedBox(height: 20),
              _quickActions(context, ref),
              const SizedBox(height: 20),
              _spendingCard(week, now),
              const SizedBox(height: 22),
              SectionHeader(
                'Recent',
                action: 'See all',
                actionKey: const Key('see_all_history'),
                onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen())),
              ),
              if (recent.isEmpty)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('Nothing logged yet. Tap Spend to log your first expense.', style: DT.caption),
                )
              else
                for (final t in recent) _row(context, t, wallets, now),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, DateTime now) {
    final greeting = now.hour < 12 ? 'Good morning' : (now.hour < 17 ? 'Good afternoon' : 'Good evening');
    return Row(children: [
      Container(
        width: 40,
        height: 40,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(shape: BoxShape.circle, color: DT.lime),
        child: Container(
          decoration: BoxDecoration(shape: BoxShape.circle, color: DT.bg),
          alignment: Alignment.center,
          child: Text('d', style: TextStyle(color: DT.limeInk, fontWeight: FontWeight.w800, fontSize: 18, height: 1)),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(greeting, style: DT.caption.copyWith(fontSize: 12)),
          const SizedBox(height: 1),
          Text(DateFormat('EEEE, d MMM').format(now),
              style: DT.label.copyWith(fontSize: 16), maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      ),
      RoundIconButton(
        key: const Key('open_settings'),
        icon: Icons.tune_rounded,
        tooltip: 'Settings',
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
      ),
    ]);
  }

  Widget _quickActions(BuildContext context, WidgetRef ref) => Row(children: [
        for (final b in [
          ActionButton(
            key: const Key('qa_log'),
            icon: Icons.north_east_rounded,
            label: 'Spend',
            color: DT.limeInk,
            onTap: onLogSpendPressed,
          ),
          ActionButton(
            key: const Key('qa_income'),
            icon: Icons.south_west_rounded,
            label: 'Income',
            color: DT.purple,
            onTap: () => MoneyMovementSheet.show(context, const MoneyMovementSheet.income()),
          ),
          ActionButton(
            key: const Key('qa_transfer'),
            icon: Icons.swap_horiz_rounded,
            label: 'Transfer',
            color: DT.coral,
            onTap: () => MoneyMovementSheet.show(context, const MoneyMovementSheet.transfer()),
          ),
          ActionButton(
            key: const Key('qa_more'),
            icon: Icons.grid_view_rounded,
            label: 'More',
            color: DT.text,
            onTap: () => showDSheet<void>(context, const _MoreSheet()),
          ),
        ])
          Expanded(child: b),
      ]);

  Widget _spendingCard(List<int> week, DateTime now) {
    final total = week.fold<int>(0, (a, b) => a + b);
    return DCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Spending · ${DateFormat('MMM').format(now)}', style: DT.caption)),
          DChip('Last 7 days', color: DT.purple),
        ]),
        const SizedBox(height: 4),
        MoneyText(total, style: DT.cardNumber),
        const SizedBox(height: 6),
        SpendLine(values: week, height: 84),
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
          color: DT.limeInk,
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
    final small = TextStyle(fontSize: 12, color: DT.onLime, fontWeight: FontWeight.w500);
    return HeroCard(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(over ? 'Over today\'s budget' : 'Safe to spend today',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: DT.onLime)),
          ),
          Text('Spent ', style: small),
          Flexible(
            child: Text(formatCents(budget.spentCents),
                key: const Key('spent_today'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: small.copyWith(fontWeight: FontWeight.w800)),
          ),
        ]),
        const SizedBox(height: 4),
        KeyedSubtree(
          key: const Key('hero_left'),
          child: MoneyText(over ? 0 : left, style: DT.hero.copyWith(color: DT.onLime, fontSize: 38)),
        ),
        const SizedBox(height: 14),
        Row(children: [
          if (over)
            Flexible(
              child: _DarkChip(
                key: const Key('over_badge'),
                icon: Icons.warning_amber_rounded,
                text: 'Over by ${formatCents(-left)}',
                color: DT.danger,
              ),
            )
          else if (budget.rolloverCents > 0)
            Flexible(
              child: _DarkChip(
                key: const Key('rollover_badge'),
                icon: Icons.arrow_drop_up_rounded,
                text: '+${formatCents(budget.rolloverCents)} rollover',
              ),
            )
          else
            Flexible(child: _DarkChip(icon: Icons.today_rounded, text: 'of ${formatCents(available)} today')),
          const SizedBox(width: 10),
          const Spacer(),
          Text('${budget.streak} day streak', style: small.copyWith(fontWeight: FontWeight.w700)),
        ]),
      ]),
    );
  }
}

/// Chip on the lime card: see-through dark with dark text, like the reference's "12.4% this month".
/// With [color] (warnings) it turns solid dark so the colour stays readable.
class _DarkChip extends StatelessWidget {
  const _DarkChip({super.key, required this.icon, required this.text, this.color});
  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? DT.onLime;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color == null ? DT.onLime.withValues(alpha: 0.10) : DT.onLime,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: fg),
        const SizedBox(width: 4),
        Flexible(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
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
          Icon(Icons.speed_rounded, color: DT.amber, size: 20),
          const SizedBox(width: 10),
          Expanded(
              child: Text(message, style: TextStyle(color: DT.amber, fontSize: 13, fontWeight: FontWeight.w600))),
        ]),
      );
}

/// Everything that is not a daily action, kept off the Home screen.
class _MoreSheet extends ConsumerWidget {
  const _MoreSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final impulsesAvoided = ref.watch(impulsesAvoidedProvider);
    void go(Widget screen) {
      Navigator.pop(context);
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('More', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: DT.text)),
        SizedBox(height: 12),
        _MoreRow(
          key: Key('more_icebox'),
          icon: Icons.ac_unit_rounded,
          color: DT.sky,
          title: 'Icebox',
          subtitle: '$impulsesAvoided ${impulsesAvoided == 1 ? 'impulse' : 'impulses'} avoided this month',
          onTap: () => go(WishlistScreen()),
        ),
        _MoreRow(
          key: Key('more_history'),
          icon: Icons.receipt_long_rounded,
          color: DT.purple,
          title: 'History',
          subtitle: 'Every entry from the last 90 days',
          onTap: () => go(HistoryScreen()),
        ),
        _MoreRow(
          key: Key('more_reflection'),
          icon: Icons.nightlight_round,
          color: DT.amber,
          title: 'Nightly reflection',
          subtitle: 'How did today go?',
          onTap: () {
            Navigator.pop(context);
            showDialog<void>(context: context, builder: (_) => const NightlyReflectionDialog());
          },
        ),
        _MoreRow(
          key: const Key('more_settings'),
          icon: Icons.tune_rounded,
          color: DT.text2,
          title: 'Settings',
          subtitle: 'Budget, backup and export',
          onTap: () => go(const SettingsScreen()),
        ),
      ]),
    );
  }
}

class _MoreRow extends StatelessWidget {
  const _MoreRow(
      {super.key, required this.icon, required this.color, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DT.rSmall),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            IconTile(icon: icon, color: color, size: 42),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: DT.label.copyWith(fontSize: 15)),
                const SizedBox(height: 2),
                Text(subtitle, style: DT.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: DT.text3),
          ]),
        ),
      );
}
