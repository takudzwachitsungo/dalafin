import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/data/wishlist_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/dashboard/presentation/screens/today_dashboard_screen.dart';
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
    expect(find.textContaining(r'+$5.00'), findsOneWidget);
    expect(find.text('1 day streak'), findsOneWidget);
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

  testWidgets('wallet_balances_and_impulses_avoided', (tester) async {
    final h = await setup(tester);
    final wl = WishlistRepository(h.db);
    await wl.add(WishlistItem(id: 'a', name: 'Shoes', priceCents: 4000, cooldownDays: 14, addedAt: DateTime(2026, 11, 1)));
    await wl.setStatus('a', 'let_go', DateTime(2026, 11, 5));
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}));
    expect(find.text(r'$50.00'), findsOneWidget);
    expect(find.text('1 impulses avoided'), findsOneWidget);
  });

  testWidgets('updates_after_logging', (tester) async {
    final h = await setup(tester);
    await h.pumpApp(tester);
    await tester.tap(find.text('Log Spend').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('key_5')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today').last);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('spent_today'))).data, r'$5.00');
  });
}
