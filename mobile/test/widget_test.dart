import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/data/account_repository.dart';
import 'helpers/test_app.dart';
import 'helpers/test_db.dart';

void main() {
  testWidgets('onboarded_user_sees_main_tabs', (tester) async {
    final h = await TestHarness.create(tester,
        settings: BudgetSettings(
            monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 11, 10)));
    await h.pumpApp(tester);
    for (final k in ['nav_home', 'nav_budget', 'nav_insights', 'nav_wallets']) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
    expect(find.byKey(const Key('nav_add')), findsNothing, reason: 'four tabs, no separate button');
  });

  testWidgets('add_opens_log_spend_and_back_returns', (tester) async {
    final h = await TestHarness.create(tester,
        settings: BudgetSettings(
            monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 11, 10)));
    await AccountRepository(h.db).create(testAccount('eco', opening: 10000));
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('nav_budget')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('budget_add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('save_expense')), findsOneWidget);
    await tester.tap(find.byKey(const Key('key_5')));
    await tester.tap(find.byKey(const Key('close_log_spend')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('save_expense')), findsNothing);
    expect(find.text('Budget'), findsWidgets, reason: 'back on the tab we left');
    final db = await h.db.db;
    expect(await db.query('transactions'), isEmpty);
  });

  testWidgets('today_see_all_opens_history', (tester) async {
    final h = await TestHarness.create(tester,
        settings: BudgetSettings(
            monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 11, 10)));
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('see_all_history')));
    await tester.pumpAndSettle();
    expect(find.text('History'), findsOneWidget);
  });
}
