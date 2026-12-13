import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/money/money.dart';
import '../../../../core/providers.dart';
import '../../../../core/utils/spend_velocity_tracker.dart';
import '../../../../data/day_close_service.dart';
import '../../../../domain/models.dart';
import '../../../history/history_screen.dart';
import '../../../reflections/presentation/screens/nightly_reflection_dialog.dart';
import '../../../settings/settings_screen.dart';
import '../../../wallets/money_movement_sheet.dart';

/// Today's expenses, newest first.
final todayExpensesProvider = FutureProvider<List<Txn>>((ref) async {
  ref.watch(dataVersionProvider);
  final now = ref.watch(clockProvider)();
  final start = DateTime(now.year, now.month, now.day);
  final txns = await ref.watch(transactionRepositoryProvider).inRange(start, DateTime(now.year, now.month, now.day + 1));
  return txns.where((t) => t.type == TxnType.expense).toList();
});

/// Wishlist items the user let go of in the last 30 days.
final impulsesAvoidedProvider = Provider<int>((ref) {
  final now = ref.watch(clockProvider)();
  final since = now.subtract(const Duration(days: 30));
  final items = ref.watch(wishlistProvider).valueOrNull ?? const <WishlistItem>[];
  return items.where((i) => i.status == 'let_go' && i.resolvedAt != null && i.resolvedAt!.isAfter(since)).length;
});

class TodayDashboardScreen extends ConsumerWidget {
  final VoidCallback onLogSpendPressed;

  const TodayDashboardScreen({super.key, required this.onLogSpendPressed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budget = ref.watch(todayBudgetProvider).valueOrNull;
    if (budget == null) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(child: CircularProgressIndicator(color: AppColors.primaryEmerald)),
      );
    }
    final wallets = ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    final today = ref.watch(todayExpensesProvider).valueOrNull ?? const <Txn>[];
    final impulsesAvoided = ref.watch(impulsesAvoidedProvider);
    final status = _Status.of(budget);

    final velocity = SpendVelocityTracker.evaluateVelocity(
      todaySpent: centsToDouble(budget.spentCents),
      availableDailyCap: centsToDouble(budget.availableCents),
      nowTime: ref.watch(clockProvider)(),
    );
    final warningMessage = velocity['warningMessage'] as String?;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Dalafin',
            style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 24)),
        actions: [
          IconButton(
            icon: const Icon(Icons.nightlight_round, color: AppColors.infoIndigo),
            onPressed: () => showDialog(context: context, builder: (ctx) => const NightlyReflectionDialog()),
          ),
          IconButton(
            key: const Key('open_settings'),
            icon: const Icon(Icons.settings_outlined, color: AppColors.textPrimary),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.read(dataVersionProvider.notifier).state++,
        color: AppColors.primaryEmerald,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
          child: Column(
            children: [
              if (warningMessage != null) ...[
                _velocityWarningBanner(warningMessage),
                const SizedBox(height: 20),
              ],
              _moneyDisplay(budget, status),
              const SizedBox(height: 16),
              _spendingProgressBar(budget, status),
              if (budget.rolloverCents > 0) ...[
                const SizedBox(height: 12),
                _rolloverBadge(budget.rolloverCents),
              ],
              const SizedBox(height: 20),
              _streakPillsRow(budget.streak, impulsesAvoided),
              const SizedBox(height: 24),
              _primaryActionGrid(context),
              const SizedBox(height: 28),
              _walletsSection(wallets),
              const SizedBox(height: 28),
              _todayActivitySection(context, budget, status, today),
            ],
          ),
        ),
      ),
    );
  }

  Widget _velocityWarningBanner(String message) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.dangerBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.dangerRed.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.speed, color: AppColors.dangerRed, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Text(message,
                  style: const TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.bold, fontSize: 13)),
            ),
          ],
        ),
      );

  /// Mirror of the original React MoneyDisplay component.
  Widget _moneyDisplay(TodayBudget budget, _Status status) => Column(
        children: [
          const Text('SPENT TODAY',
              style: TextStyle(
                  color: AppColors.textSecondary, fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            decoration: BoxDecoration(color: status.background, borderRadius: BorderRadius.circular(20)),
            child: Text(
              formatCents(budget.spentCents),
              key: const Key('spent_today'),
              style: TextStyle(color: status.text, fontSize: 52, fontWeight: FontWeight.bold, letterSpacing: -1.0),
            ),
          ),
          const SizedBox(height: 6),
          const Text('Resets at midnight', style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
        ],
      );

  Widget _spendingProgressBar(TodayBudget budget, _Status status) {
    final available = budget.availableCents;
    if (available <= 0) return const SizedBox.shrink();
    final progress = (budget.spentCents / available).clamp(0.0, 1.0);
    final isOver = budget.spentCents > available;
    return SizedBox(
      width: 280,
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: AppColors.surfaceLight,
              valueColor: AlwaysStoppedAnimation<Color>(status.text),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  isOver ? 'Over budget' : '${(progress * 100).toInt()}% of daily budget',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isOver ? AppColors.dangerRed : AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: isOver ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
              Text(formatCents(available),
                  style: const TextStyle(color: AppColors.textPrimary, fontSize: 12, fontWeight: FontWeight.bold)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _rolloverBadge(int rolloverCents) => Container(
        key: const Key('rollover_badge'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.infoIndigo.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(30),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.card_giftcard, color: AppColors.infoIndigo, size: 16),
            const SizedBox(width: 6),
            Text('+${formatCents(rolloverCents)} rollover',
                style: const TextStyle(color: AppColors.infoIndigo, fontWeight: FontWeight.bold, fontSize: 12)),
          ],
        ),
      );

  /// Wraps onto two lines on narrow screens or large system text.
  Widget _streakPillsRow(int streak, int impulsesAvoided) => Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          _pill(
            icon: Icons.local_fire_department,
            iconColor: const Color(0xFFEA580C),
            text: '$streak day streak',
            textColor: const Color(0xFF9A3412),
            background: const Color(0xFFFFF7ED),
            border: const Color(0xFFFFEDD5),
          ),
          _pill(
            icon: Icons.trending_up,
            iconColor: AppColors.safeGreen,
            text: '$impulsesAvoided impulses avoided',
            textColor: const Color(0xFF065F46),
            background: AppColors.safeBg,
            border: const Color(0xFFD1FAE5),
          ),
        ],
      );

  Widget _pill({
    required IconData icon,
    required Color iconColor,
    required String text,
    required Color textColor,
    required Color background,
    required Color border,
  }) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: iconColor, size: 18),
            const SizedBox(width: 6),
            Text(text, style: TextStyle(color: textColor, fontWeight: FontWeight.bold, fontSize: 13)),
          ],
        ),
      );

  /// Mirror of the original React primary 2-button grid.
  Widget _primaryActionGrid(BuildContext context) => Row(
        children: [
          Expanded(
            child: _actionTile(
              onTap: onLogSpendPressed,
              icon: Icons.add_circle,
              label: 'Log Spend',
              dark: true,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: _actionTile(
              onTap: () => MoneyMovementSheet.show(context, const MoneyMovementSheet.income()),
              icon: Icons.account_balance_wallet,
              label: 'Log Income',
              dark: false,
            ),
          ),
        ],
      );

  Widget _actionTile({required VoidCallback onTap, required IconData icon, required String label, required bool dark}) =>
      InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          height: 110,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: dark ? AppColors.textPrimary : AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: dark ? null : Border.all(color: AppColors.glassBorder, width: 1.5),
            boxShadow: dark
                ? [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(0, 4))]
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: dark ? Colors.white : AppColors.textPrimary, size: 32),
              const SizedBox(height: 8),
              Text(label,
                  style: TextStyle(
                      color: dark ? Colors.white : AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 16)),
            ],
          ),
        ),
      );

  Widget _walletsSection(List<AccountWithBalance> wallets) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Pocket Wallets',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
          const SizedBox(height: 12),
          for (final w in wallets) _walletTile(w),
        ],
      );

  Widget _walletTile(AccountWithBalance w) {
    final (icon, color) = switch (w.account.accountType) {
      'mobile_money' => (Icons.phone_android, AppColors.warningOrange),
      'bank' => (Icons.account_balance, AppColors.infoIndigo),
      _ => (Icons.payments, AppColors.safeGreen),
    };
    final negative = w.balanceCents < 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(w.account.name,
                style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 15)),
          ),
          Text(formatMoney(w.balanceCents, w.account.currency),
              style: TextStyle(
                  color: negative ? AppColors.dangerRed : AppColors.textPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 16)),
        ],
      ),
    );
  }

  Widget _todayActivitySection(BuildContext context, TodayBudget budget, _Status status, List<Txn> today) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text("Today's Activity",
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
              Text('-${formatCents(budget.spentCents)}',
                  style: TextStyle(color: status.text, fontWeight: FontWeight.bold, fontSize: 15)),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('see_all_history'),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen())),
              child: const Text('See all', style: TextStyle(color: AppColors.infoIndigo, fontWeight: FontWeight.bold)),
            ),
          ),
          if (today.isNotEmpty)
            for (final tx in today) _activityTile(tx)
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 32),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.glassBorder),
              ),
              child: const Column(
                children: [
                  Text('No transactions yet today',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 14, fontWeight: FontWeight.w500)),
                  SizedBox(height: 4),
                  Text('Great start! Keep it up 🎯', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                ],
              ),
            ),
        ],
      );

  Widget _activityTile(Txn tx) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.glassBorder),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.surfaceLight, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.shopping_bag, color: AppColors.textPrimary, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tx.note ?? 'Purchase',
                      style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 15)),
                  Text(tx.category ?? 'Other', style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                ],
              ),
            ),
            Text('-${formatCents(tx.totalCents)}',
                style: const TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.bold, fontSize: 15)),
          ],
        ),
      );
}

/// Spend status colours, matching the original React MoneyDisplay.
class _Status {
  const _Status(this.text, this.background);
  final Color text;
  final Color background;

  static _Status of(TodayBudget b) {
    final available = b.availableCents;
    if (available <= 0 || b.spentCents == 0) return const _Status(AppColors.textPrimary, AppColors.surfaceLight);
    if (b.spentCents < available * 0.7) return const _Status(AppColors.safeGreen, AppColors.safeBg);
    if (b.spentCents <= available) return const _Status(AppColors.warningOrange, AppColors.warningBg);
    return const _Status(AppColors.dangerRed, AppColors.dangerBg);
  }
}
