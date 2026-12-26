import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/data/wishlist_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/dashboard/presentation/screens/today_dashboard_screen.dart';
import 'package:dalafin/features/history/history_screen.dart';
import 'package:dalafin/features/wallets/wallets_screen.dart';
import 'package:dalafin/features/wishlist/presentation/screens/wishlist_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

Future<TestHarness> setup(WidgetTester tester) async {
  final h = await TestHarness.create(tester,
      now: DateTime(2026, 11, 10, 12),
      settings: BudgetSettings(monthlyIncomeCents: 60000, onboarded: true, startDate: DateTime(2026, 11, 9)));
  await AccountRepository(h.db).create(testAccount('cash', opening: 5000));
  return h;
}

bool ticked(WidgetTester tester, String key) => tester
    .widgetList<Icon>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Icon)))
    .any((i) => i.semanticLabel == 'done');

void main() {
  testWidgets('new_user_sees_get_started', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.byKey(const Key('get_started')), findsOneWidget);
    expect(find.text('Log your first spend'), findsOneWidget);
    expect(find.text('Put something on your wishlist'), findsOneWidget);
    expect(find.text('Set a category limit'), findsOneWidget);
    expect(find.text('Turn on a daily reminder'), findsOneWidget);
    for (final k in ['gs_spend', 'gs_wish', 'gs_limit', 'gs_reminder']) {
      expect(ticked(tester, k), isFalse, reason: k);
    }
  });

  testWidgets('rows_tick_when_done', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db).add(testTxn('t', TxnType.expense, 'cash', amount: 300, at: DateTime(2026, 11, 10, 9)));
    await WishlistRepository(h.db)
        .add(WishlistItem(id: 'w', name: 'Shoes', priceCents: 5000, cooldownDays: 14, addedAt: DateTime(2026, 11, 9)));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(ticked(tester, 'gs_spend'), isTrue);
    expect(ticked(tester, 'gs_wish'), isTrue);
    expect(ticked(tester, 'gs_limit'), isFalse);
  });

  testWidgets('hidden_when_everything_done', (tester) async {
    final h = await setup(tester);
    await TransactionRepository(h.db).add(testTxn('t', TxnType.expense, 'cash', amount: 300, at: DateTime(2026, 11, 10, 9)));
    await WishlistRepository(h.db)
        .add(WishlistItem(id: 'w', name: 'Shoes', priceCents: 5000, cooldownDays: 14, addedAt: DateTime(2026, 11, 9)));
    await TransactionRepository(h.db).setCategoryLimit('Food & Dining', 10000);
    await h.prefs.setString('reminder_time', '19:30');
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.byKey(const Key('get_started')), findsNothing);
  });

  testWidgets('dismiss_hides_for_good', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    await tester.tap(find.byKey(const Key('gs_dismiss')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('get_started')), findsNothing);
    expect(h.prefs.getBool('get_started_dismissed'), isTrue);
  });

  testWidgets('spend_row_opens_log_spend', (tester) async {
    final h = await setup(tester);
    var opened = false;
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () => opened = true));
    await tester.tap(find.byKey(const Key('gs_spend')));
    await tester.pumpAndSettle();
    expect(opened, isTrue);
  });

  testWidgets('empty_screens_offer_one_action', (tester) async {
    final h = await TestHarness.create(tester);
    await h.prefsSave(tester);
    await h.pumpScreen(tester, const WishlistScreen());
    expect(find.byKey(const Key('empty_add_wishlist')), findsOneWidget);
    await h.pumpScreen(tester, const WalletsScreen());
    expect(find.byKey(const Key('empty_add_wallet')), findsOneWidget);
    await h.pumpScreen(tester, const HistoryScreen());
    expect(find.byKey(const Key('empty_log_spend')), findsOneWidget);
  });
}
