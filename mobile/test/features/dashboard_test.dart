import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/data/wishlist_repository.dart';
import 'package:dalafin/core/ui/kit.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/dashboard/presentation/screens/today_dashboard_screen.dart';
import 'package:dalafin/features/wishlist/presentation/screens/wishlist_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

/// Onboarded Nov 9 (limit $15/day in November); "now" is Nov 10 noon.
Future<TestHarness> setup(WidgetTester tester) async {
  final h = await TestHarness.create(tester,
      now: DateTime(2026, 11, 10, 12),
      settings: BudgetSettings(
          monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 11, 9)));
  await AccountRepository(h.db).create(testAccount('cash', opening: 5000));
  return h;
}

void main() {
  testWidgets('shows_available_with_rollover', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db).add(testTxn('y', TxnType.expense, 'cash', amount: 1000, at: DateTime(2026, 11, 9, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.textContaining(r'$20.00'), findsWidgets, reason: r'$15 limit + $5 rollover');
    expect(find.byKey(const Key('rollover_badge')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('rollover_badge'))).data,
        r'Includes $5.00 carried over from earlier days');
    expect(find.text('1 day streak'), findsOneWidget);
  });

  testWidgets('hero_has_no_unexplained_arrows', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db).add(testTxn('y', TxnType.expense, 'cash', amount: 1000, at: DateTime(2026, 11, 9, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    final hero = find.ancestor(of: find.byKey(const Key('hero_left')), matching: find.byType(HeroCard));
    final arrows = find.descendant(
        of: hero, matching: find.byWidgetPredicate((w) => w is Icon && w.icon == Iconsax.arrow_up_3_copy));
    expect(arrows, findsNothing);
  });

  testWidgets('no_rollover_badge_when_zero', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db).add(testTxn('y', TxnType.expense, 'cash', amount: 2000, at: DateTime(2026, 11, 9, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.byKey(const Key('rollover_badge')), findsNothing);
    expect(find.text('0 day streak'), findsOneWidget);
  });

  testWidgets('spent_includes_fees', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db)
        .add(testTxn('t', TxnType.expense, 'cash', amount: 1000, fee: 25, at: DateTime(2026, 11, 10, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.byKey(const Key('spent_today')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('spent_today'))).data, r'$10.25');
  });

  testWidgets('impulses_avoided_in_more_sheet', (tester) async {
    final h = await setup(tester);
    final wl = WishlistRepository(h.db);
    await wl.add(WishlistItem(id: 'a', name: 'Shoes', priceCents: 4000, cooldownDays: 14, addedAt: DateTime(2026, 11, 1)));
    await wl.setStatus('a', 'let_go', DateTime(2026, 11, 5));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    await tester.tap(find.byKey(const Key('qa_more')));
    await tester.pumpAndSettle();
    expect(find.text('1 impulse avoided this month'), findsOneWidget);
  });

  testWidgets('more_sheet_has_every_destination', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    await tester.tap(find.byKey(const Key('qa_more')));
    await tester.pumpAndSettle();
    for (final k in ['more_icebox', 'more_history', 'more_reflection', 'more_settings']) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
  });

  testWidgets('header_greets_by_name_with_date', (tester) async {
    final h = await setup(tester);
    await h.prefs.setString('user_name', 'Tendai');
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.text('Good afternoon · Tue 10 Nov'), findsOneWidget);
    expect(find.text('Tendai'), findsOneWidget);
    expect(find.byKey(const Key('open_settings')), findsNothing, reason: 'settings moved to Profile');
    expect(find.text('d'), findsNothing, reason: 'no logo avatar');
  });

  testWidgets('header_without_name_shows_date', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.text('Good afternoon'), findsOneWidget);
    expect(find.text('Tuesday, 10 November'), findsOneWidget);
  });

  testWidgets('bell_opens_insights_as_notifications', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db).add(testTxn('y', TxnType.expense, 'cash', amount: 1000, at: DateTime(2026, 11, 9, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    await tester.tap(find.byKey(const Key('open_notifications')));
    await tester.pumpAndSettle();
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.byKey(const Key('insight_list')), findsOneWidget);
  });

  testWidgets('hero_card_is_roomy', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}), size: const Size(412, 900));
    final card = tester.getRect(find.byType(HeroCard));
    expect(card.height, greaterThanOrEqualTo(200));
    expect(card.width, greaterThanOrEqualTo(412 - 2 * 12), reason: 'nearly edge to edge');
    final number = tester.widget<Text>(find.descendant(of: find.byKey(const Key('hero_left')), matching: find.byType(Text)));
    expect(number.style?.fontSize, 46);
  });

  testWidgets('recent_scrolls_under_fixed_top', (tester) async {
    final h = await setup(tester);
    final repo = TransactionRepository(h.db);
    for (var i = 0; i < 15; i++) {
      await repo.add(testTxn('t$i', TxnType.expense, 'cash', amount: 100 + i, at: DateTime(2026, 11, 10, 11, 59 - i)));
    }
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}), size: const Size(412, 900));
    final heroBefore = tester.getRect(find.byType(HeroCard));
    expect(find.byKey(const Key('recent_list')), findsOneWidget);
    await tester.drag(find.byKey(const Key('recent_list')), const Offset(0, -1500));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(HeroCard)), heroBefore, reason: 'the top stays put');
    expect(find.text(r'−$1.14'), findsOneWidget, reason: 'the 15th item scrolled into view');
  });

  testWidgets('home_has_no_noise_chips', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.textContaining('impulses avoided'), findsNothing);
    expect(find.byIcon(Iconsax.moon_copy), findsNothing);
  });

  testWidgets('updates_after_logging', (tester) async {
    final h = await setup(tester);
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('qa_log')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('key_5')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('spent_today'))).data, r'$5.00');
  });

  testWidgets('over_budget_shows_over_badge', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db).add(testTxn('y', TxnType.expense, 'cash', amount: 1500, at: DateTime(2026, 11, 9, 9)));
    await TransactionRepository(h.db).add(testTxn('t', TxnType.expense, 'cash', amount: 2000, at: DateTime(2026, 11, 10, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.descendant(of: find.byKey(const Key('over_badge')), matching: find.textContaining(r'Over by $5.00')),
        findsOneWidget);
  });

  testWidgets('hero_shows_left_today', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db).add(testTxn('y', TxnType.expense, 'cash', amount: 1500, at: DateTime(2026, 11, 9, 9)));
    await TransactionRepository(h.db).add(testTxn('t', TxnType.expense, 'cash', amount: 400, at: DateTime(2026, 11, 10, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(tester.widget<Text>(find.descendant(of: find.byKey(const Key('hero_left')), matching: find.byType(Text))).data,
        r'$11.00');
  });

  testWidgets('quick_action_icebox_opens_wishlist', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    await tester.tap(find.byKey(const Key('qa_more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('more_icebox')));
    await tester.pumpAndSettle();
    expect(find.byType(WishlistScreen), findsOneWidget);
  });

  testWidgets('large_available_fits', (tester) async {
    final h = await TestHarness.create(tester,
        now: DateTime(2026, 11, 10, 12),
        settings: BudgetSettings(monthlyIncomeCents: 9000000000, onboarded: true, startDate: DateTime(2026, 11, 10)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(tester.takeException(), isNull);
  });
}
