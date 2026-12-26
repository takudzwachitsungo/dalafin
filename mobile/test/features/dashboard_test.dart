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
    expect(find.byKey(const Key('home_avatar')), findsOneWidget, reason: 'your own blob avatar');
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
    final number = tester.widget<Text>(find.descendant(of: find.byKey(const Key('hero_spent')), matching: find.byType(Text)));
    expect(number.style?.fontSize, 46);
  });

  testWidgets('recent_scrolls_under_fixed_top', (tester) async {
    final h = await setup(tester);
    final repo = TransactionRepository(h.db);
    for (var i = 0; i < 15; i++) {
      await repo.add(testTxn('t$i', TxnType.expense, 'cash', amount: 100 + i, at: DateTime(2026, 11, 10, 11, 59 - i)));
    }
    await h.prefs.setBool('get_started_dismissed', true); // the checklist makes the whole page scroll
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
    expect(tester.widget<Text>(find.descendant(of: find.byKey(const Key('hero_spent')), matching: find.byType(Text))).data,
        r'$5.00');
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

  String textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)).first).data!;

  testWidgets('hero_shows_spent_this_month_with_fees', (tester) async {
    final h = await setup(tester);
    await h.prefs.setString('hero_view', 'month');
    final repo = TransactionRepository(h.db);
    await repo.add(testTxn('a', TxnType.expense, 'cash', amount: 1000, fee: 25, at: DateTime(2026, 11, 10, 9)));
    await repo.add(testTxn('b', TxnType.expense, 'cash', amount: 500, at: DateTime(2026, 11, 2, 9)));
    await repo.add(testTxn('old', TxnType.expense, 'cash', amount: 9900, at: DateTime(2026, 10, 30, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.text('Spent this month'), findsOneWidget);
    expect(textOf(tester, 'hero_spent'), r'$15.25');
    expect(textOf(tester, 'month_budget'), r'of $450.00 budget');
  });

  testWidgets('trend_chip_up_vs_last_month', (tester) async {
    final h = await setup(tester);
    await h.prefs.setString('hero_view', 'month');
    final repo = TransactionRepository(h.db);
    await repo.add(testTxn('l', TxnType.expense, 'cash', amount: 1000, at: DateTime(2026, 10, 5, 9)));
    await repo.add(testTxn('late', TxnType.expense, 'cash', amount: 5000, at: DateTime(2026, 10, 20, 9)));
    await repo.add(testTxn('n', TxnType.expense, 'cash', amount: 1120, at: DateTime(2026, 11, 3, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(textOf(tester, 'trend_chip'), '12% vs last month');
    expect(find.descendant(of: find.byKey(const Key('trend_chip')), matching: find.byIcon(Iconsax.arrow_up_copy)),
        findsOneWidget);
  });

  testWidgets('trend_chip_down_vs_last_month', (tester) async {
    final h = await setup(tester);
    await h.prefs.setString('hero_view', 'month');
    final repo = TransactionRepository(h.db);
    await repo.add(testTxn('l', TxnType.expense, 'cash', amount: 1000, at: DateTime(2026, 10, 5, 9)));
    await repo.add(testTxn('n', TxnType.expense, 'cash', amount: 800, at: DateTime(2026, 11, 3, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(textOf(tester, 'trend_chip'), '20% vs last month');
    expect(find.descendant(of: find.byKey(const Key('trend_chip')), matching: find.byIcon(Iconsax.arrow_down_copy)),
        findsOneWidget);
  });

  testWidgets('no_trend_chip_without_last_month', (tester) async {
    final h = await setup(tester);
    await h.prefs.setString('hero_view', 'month');
    await TransactionRepository(h.db).add(testTxn('n', TxnType.expense, 'cash', amount: 800, at: DateTime(2026, 11, 3, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.byKey(const Key('trend_chip')), findsNothing);
  });

  testWidgets('left_today_chip_counts_carry_over', (tester) async {
    final h = await setup(tester);
    await h.prefs.setString('hero_view', 'month');
    final repo = TransactionRepository(h.db);
    await repo.add(testTxn('y', TxnType.expense, 'cash', amount: 1000, at: DateTime(2026, 11, 9, 9)));
    await repo.add(testTxn('t', TxnType.expense, 'cash', amount: 400, at: DateTime(2026, 11, 10, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(textOf(tester, 'left_today'), r'$16.00 left today', reason: r'$15 + $5 carried over − $4');
  });

  testWidgets('left_today_chip_when_over', (tester) async {
    final h = await setup(tester);
    await h.prefs.setString('hero_view', 'month');
    final repo = TransactionRepository(h.db);
    await repo.add(testTxn('y', TxnType.expense, 'cash', amount: 1500, at: DateTime(2026, 11, 9, 9)));
    await repo.add(testTxn('t', TxnType.expense, 'cash', amount: 2000, at: DateTime(2026, 11, 10, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(textOf(tester, 'left_today'), r'Over by $5.00 today');
  });

  testWidgets('rand_spending_counts_at_todays_rate', (tester) async {
    final h = await setup(tester);
    await h.prefs.setString('hero_view', 'month');
    await h.prefs.setString('rates_json', '{"ZAR":20.0}');
    await h.prefs.setString('rates_at', DateTime(2026, 11, 10, 8).toIso8601String());
    await AccountRepository(h.db).create(Account(
        id: 'rand', name: 'rand', accountType: 'cash', currency: 'ZAR', openingBalanceCents: 0, createdAt: DateTime(2026, 1, 3)));
    await TransactionRepository(h.db).add(testTxn('r', TxnType.expense, 'rand', amount: 10000, at: DateTime(2026, 11, 5, 9)));
    await TransactionRepository(h.db).add(testTxn('u', TxnType.expense, 'cash', amount: 500, at: DateTime(2026, 11, 5, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(textOf(tester, 'hero_spent'), r'$10.00', reason: r'R100 at 20 = $5, plus $5');
  });

  testWidgets('spending_without_a_rate_is_left_out', (tester) async {
    final h = await setup(tester);
    await h.prefs.setString('hero_view', 'month');
    await AccountRepository(h.db).create(Account(
        id: 'rand', name: 'rand', accountType: 'cash', currency: 'ZAR', openingBalanceCents: 0, createdAt: DateTime(2026, 1, 3)));
    await TransactionRepository(h.db).add(testTxn('r', TxnType.expense, 'rand', amount: 10000, at: DateTime(2026, 11, 5, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(textOf(tester, 'hero_spent'), r'$0.00');
  });

  testWidgets('hero_shows_spent_today_by_default', (tester) async {
    final h = await setup(tester);
    final repo = TransactionRepository(h.db);
    await repo.add(testTxn('t', TxnType.expense, 'cash', amount: 400, at: DateTime(2026, 11, 10, 9)));
    await repo.add(testTxn('e', TxnType.expense, 'cash', amount: 1000, at: DateTime(2026, 11, 2, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.text('Spent today'), findsOneWidget);
    expect(textOf(tester, 'hero_spent'), r'$4.00');
    expect(textOf(tester, 'today_limit'), startsWith('of '));
    expect(textOf(tester, 'today_limit'), endsWith(' today'));
    expect(textOf(tester, 'month_chip'), r'$14.00 this month');
  });

  testWidgets('today_trend_vs_usual_day', (tester) async {
    final h = await setup(tester);
    final repo = TransactionRepository(h.db);
    await repo.add(testTxn('w1', TxnType.expense, 'cash', amount: 700, at: DateTime(2026, 11, 3, 9)));
    await repo.add(testTxn('w2', TxnType.expense, 'cash', amount: 700, at: DateTime(2026, 11, 9, 9)));
    await repo.add(testTxn('old', TxnType.expense, 'cash', amount: 9000, at: DateTime(2026, 11, 2, 9)));
    await repo.add(testTxn('t', TxnType.expense, 'cash', amount: 300, at: DateTime(2026, 11, 10, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(textOf(tester, 'today_trend'), '50% vs your usual day', reason: r'$14 over Nov 3-9 = $2 a day');
    expect(find.descendant(of: find.byKey(const Key('today_trend')), matching: find.byIcon(Iconsax.arrow_up_copy)),
        findsOneWidget);
  });

  testWidgets('no_today_trend_without_history', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db).add(testTxn('t', TxnType.expense, 'cash', amount: 300, at: DateTime(2026, 11, 10, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.byKey(const Key('today_trend')), findsNothing);
  });

  testWidgets('tapping_card_flips_to_month_and_remembers', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    await tester.tap(find.byKey(const Key('budget_hero')));
    await tester.pumpAndSettle();
    expect(find.text('Spent this month'), findsOneWidget);
    expect(h.prefs.getString('hero_view'), 'month');
    await tester.tap(find.byKey(const Key('hero_view_today')));
    await tester.pumpAndSettle();
    expect(find.text('Spent today'), findsOneWidget);
    expect(h.prefs.getString('hero_view'), 'today');
  });
}
