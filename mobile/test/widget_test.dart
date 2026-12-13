import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/models.dart';
import 'helpers/test_app.dart';

void main() {
  testWidgets('onboarded_user_sees_main_tabs', (tester) async {
    final h = await TestHarness.create(tester,
        settings: BudgetSettings(
            monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 11, 10)));
    await h.pumpApp(tester);
    expect(find.text('Today'), findsWidgets);
    expect(find.text('Wishlist'), findsWidgets);
    expect(find.text('Reports'), findsWidgets);
    expect(find.text('Wallets'), findsWidgets);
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
