import 'package:dalafin/core/auth/auth.dart';
import '../get_started.dart';
import 'package:dalafin/domain/month_spend.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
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
import '../../../insights/insights_screen.dart';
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
  return txns.take(30).toList();
});

class TodayDashboardScreen extends ConsumerWidget {
  const TodayDashboardScreen({super.key, required this.onLogSpendPressed, this.onSwitchTab});
  final VoidCallback onLogSpendPressed;

  /// Lets a notification jump to another tab.
  final ValueChanged<int>? onSwitchTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budget = ref.watch(todayBudgetProvider).valueOrNull;
    if (budget == null) {
      return Scaffold(backgroundColor: DT.bg, body: Center(child: CircularProgressIndicator(color: DT.limeInk)));
    }
    final now = ref.watch(clockProvider)();
    final month = ref.watch(monthSpendProvider).valueOrNull ??
        const MonthSpend(spentCents: 0, lastMonthToDateCents: 0, budgetCents: 0);
    final week = ref.watch(weekSpendProvider).valueOrNull ?? const <int>[];
    final recent = ref.watch(recentTxnsProvider).valueOrNull ?? const <Txn>[];
    final wallets = ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    final getStarted = ref.watch(getStartedProvider).valueOrNull;
    final warning = SpendVelocityTracker.evaluateVelocity(
      todaySpent: centsToDouble(budget.spentCents),
      availableDailyCap: centsToDouble(budget.availableCents),
      nowTime: now,
    )['warningMessage'] as String?;

    final top = <Widget>[
      _header(context, now, ref.watch(userNameProvider), ref.watch(insightsProvider).valueOrNull?.length ?? 0,
          ref.watch(authProvider.select((a) => a.email))),
      const SizedBox(height: 22),
      _BudgetHero(
        budget: budget,
        month: month,
        view: ref.watch(heroViewProvider),
        onView: (v) => ref.read(heroViewProvider.notifier).set(v),
      ),
      if (warning != null) ...[const SizedBox(height: 12), _PaceWarning(warning)],
      const SizedBox(height: 24),
      _quickActions(context, ref),
      const SizedBox(height: 24),
      if (getStarted != null && getStarted.visible)
        GetStartedCard(state: getStarted, onLogSpend: onLogSpendPressed)
      else
        _spendingCard(week, now),
      const SizedBox(height: 24),
      SectionHeader(
        'Recent',
        action: 'See all',
        actionKey: const Key('see_all_history'),
        onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen())),
      ),
    ];
    final rows = recent.isEmpty
        ? <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Nothing logged yet. Tap Spend to log your first expense.', style: DT.caption),
            ),
          ]
        : [for (final t in recent) _row(context, t, wallets, now)];
    Future<void> refresh() async => ref.read(dataVersionProvider.notifier).state++;
    const side = 12.0;

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(builder: (context, box) {
          // Tall enough: the top stays put and only Recent scrolls, like the reference.
          // Short screens or big text: the whole page scrolls so nothing gets squeezed.
          // The getting-started checklist is taller than the graph it replaces: scroll the page then.
          final roomy = box.maxHeight >= 720 &&
              MediaQuery.textScalerOf(context).scale(10) <= 11.5 &&
              !(getStarted?.visible ?? false);
          if (!roomy) {
            return RefreshIndicator(
              color: DT.limeInk,
              backgroundColor: DT.surface,
              onRefresh: refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(side, 10, side, 28),
                children: [...top, ...rows],
              ),
            );
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(side, 10, side, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: top),
            ),
            Expanded(
              child: RefreshIndicator(
                color: DT.limeInk,
                backgroundColor: DT.surface,
                onRefresh: refresh,
                child: ListView(
                  key: const Key('recent_list'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(side, 0, side, 20),
                  children: rows,
                ),
              ),
            ),
          ]);
        }),
      ),
    );
  }

  /// Greeting and name on the left, the notifications bell on the right, as in the reference.
  /// Without a name, the date takes the bold line.
  Widget _header(BuildContext context, DateTime now, String name, int unread, String email) {
    final greeting = now.hour < 12 ? 'Good morning' : (now.hour < 17 ? 'Good afternoon' : 'Good evening');
    final hasName = name.isNotEmpty;
    return Row(children: [
      BlobAvatar(key: const Key('home_avatar'), seed: email.isNotEmpty ? email : (hasName ? name : 'dura'), size: 44),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(hasName ? '$greeting · ${DateFormat('EEE d MMM').format(now)}' : greeting,
              style: DT.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          Text(hasName ? name : DateFormat('EEEE, d MMMM').format(now),
              style: DT.label.copyWith(fontSize: 17, letterSpacing: -0.2), maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      ),
      Stack(clipBehavior: Clip.none, children: [
        RoundIconButton(
          key: const Key('open_notifications'),
          icon: Iconsax.notification_copy,
          tooltip: 'Notifications',
          onPressed: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => InsightsScreen(onSwitchTab: onSwitchTab))),
        ),
        if (unread > 0)
          Positioned(
            right: 10,
            top: 9,
            child: IgnorePointer(
              child: Container(
                key: const Key('notifications_dot'),
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: DT.coral, shape: BoxShape.circle, border: Border.all(color: DT.surface, width: 1.5)),
              ),
            ),
          ),
      ]),
    ]);
  }

  Widget _quickActions(BuildContext context, WidgetRef ref) => Row(children: [
        for (final b in [
          ActionButton(
            key: const Key('qa_log'),
            icon: Iconsax.money_send_copy,
            label: 'Spend',
            color: DT.limeInk,
            onTap: onLogSpendPressed,
          ),
          ActionButton(
            key: const Key('qa_income'),
            icon: Iconsax.money_recive_copy,
            label: 'Income',
            color: DT.purple,
            onTap: () => MoneyMovementSheet.show(context, const MoneyMovementSheet.income()),
          ),
          ActionButton(
            key: const Key('qa_transfer'),
            icon: Iconsax.arrow_swap_horizontal_copy,
            label: 'Transfer',
            color: DT.coral,
            onTap: () => MoneyMovementSheet.show(context, const MoneyMovementSheet.transfer()),
          ),
          ActionButton(
            key: const Key('qa_more'),
            icon: Iconsax.element_4_copy,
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
          icon: Iconsax.money_recive_copy,
          onTap: open,
        ),
      TxnType.transfer => TxnRow(
          title: '${name(t.accountId)} → ${name(t.toAccountId)}',
          caption: 'Transfer · $when',
          cents: t.totalCents,
          currency: currency,
          isIncome: false,
          color: DT.sky,
          icon: Iconsax.arrow_swap_horizontal_copy,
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

/// The lime card, laid out like the reference's "Total balance": label, big number,
/// a see-through chip bottom-left and a small detail bottom-right.
class _BudgetHero extends StatelessWidget {
  const _BudgetHero({required this.budget, required this.month, required this.view, required this.onView});
  final TodayBudget budget;
  final MonthSpend month;

  /// 'today' or 'month'.
  final String view;
  final ValueChanged<String> onView;

  @override
  Widget build(BuildContext context) {
    final isToday = view == 'today';
    final left = budget.availableCents - budget.spentCents;
    final over = left < 0;
    final trend = isToday ? month.todayTrend : month.trend;
    final ink = TextStyle(fontSize: 11.5, color: DT.onLime, fontWeight: FontWeight.w600);
    final spent = isToday ? month.todayCents : month.spentCents;
    final of = isToday ? budget.availableCents : month.budgetCents;
    final ratio = of <= 0 ? (spent > 0 ? 1.0 : 0.0) : spent / of;
    // Today's bar warns: amber from 80% of the limit, red once over it.
    final barColor = !isToday
        ? DT.onLime
        : (ratio > 1 ? DT.danger : (ratio >= 0.8 ? DT.amber : DT.onLime));
    return GestureDetector(
      key: const Key('budget_hero'),
      behavior: HitTestBehavior.opaque,
      onTap: () => onView(isToday ? 'month' : 'today'),
      child: HeroCard(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(isToday ? 'Spent today' : 'Spent this month',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: DT.onLime)),
            ),
            _ViewToggle(view: view, onView: onView),
          ]),
          const SizedBox(height: 12),
          KeyedSubtree(
            key: const Key('hero_spent'),
            child: MoneyText(spent, style: DT.hero.copyWith(color: DT.onLime, fontSize: 46, letterSpacing: -1.4)),
          ),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(
              child: KeyedSubtree(
                key: Key(isToday ? 'today_limit' : 'month_budget'),
                child: Text(isToday ? 'of ${formatCents(of)} today' : 'of ${formatCents(of)} budget',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w500, color: DT.onLime.withValues(alpha: 0.7))),
              ),
            ),
            if (trend != null)
              Flexible(
                child: _DarkChip(
                  key: Key(isToday ? 'today_trend' : 'trend_chip'),
                  icon: trend > 0 ? Iconsax.arrow_up_copy : Iconsax.arrow_down_copy,
                  text: isToday ? '${trend.abs()}% vs your usual day' : '${trend.abs()}% vs last month',
                ),
              ),
          ]),
          const SizedBox(height: 18),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: ratio.clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: DT.onLime.withValues(alpha: 0.12),
              valueColor: AlwaysStoppedAnimation(barColor),
            ),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Flexible(
              child: isToday
                  ? _DarkChip(
                      key: const Key('month_chip'),
                      icon: Iconsax.calendar_1_copy,
                      text: '${formatCents(month.spentCents)} this month',
                    )
                  : _DarkChip(
                      key: const Key('left_today'),
                      icon: over ? Iconsax.warning_2_copy : Iconsax.calendar_tick_copy,
                      text: over ? 'Over by ${formatCents(-left)} today' : '${formatCents(left)} left today',
                      color: over ? DT.danger : null,
                    ),
            ),
            const SizedBox(width: 10),
            const Spacer(),
            Text('${budget.streak} day streak', style: ink),
          ]),
        ]),
      ),
    );
  }
}

/// "Today · Month" pill on the Home card.
class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.view, required this.onView});
  final String view;
  final ValueChanged<String> onView;

  @override
  Widget build(BuildContext context) {
    Widget seg(String id, String label) {
      final on = view == id;
      return GestureDetector(
        key: Key('hero_view_$id'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onView(id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: on ? DT.onLime : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 11.5, fontWeight: FontWeight.w600, color: on ? DT.lime : DT.onLime.withValues(alpha: 0.7))),
        ),
      );
    }

    return Container(
      key: const Key('hero_toggle'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: DT.onLime.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [seg('today', 'Today'), seg('month', 'Month')]),
    );
  }
}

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
          Icon(Iconsax.status_up_copy, color: DT.amber, size: 20),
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
          icon: Iconsax.cloud_snow_copy,
          color: DT.sky,
          title: 'Icebox',
          subtitle: '$impulsesAvoided ${impulsesAvoided == 1 ? 'impulse' : 'impulses'} avoided this month',
          onTap: () => go(WishlistScreen()),
        ),
        _MoreRow(
          key: Key('more_history'),
          icon: Iconsax.receipt_item_copy,
          color: DT.purple,
          title: 'History',
          subtitle: 'Every entry from the last 90 days',
          onTap: () => go(HistoryScreen()),
        ),
        _MoreRow(
          key: Key('more_reflection'),
          icon: Iconsax.moon_copy,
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
          icon: Iconsax.setting_4_copy,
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
            Icon(Iconsax.arrow_right_3_copy, color: DT.text3),
          ]),
        ),
      );
}
