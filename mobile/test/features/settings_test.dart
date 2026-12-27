import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/settings_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/reports/presentation/screens/trends_reports_screen.dart';
import 'package:dalafin/features/settings/settings_screen.dart';
import '../helpers/test_app.dart';

void main() {
  testWidgets('profile_has_no_budget_form', (tester) async {
    await (await TestHarness.create(tester,
            settings: BudgetSettings(monthlyIncomeCents: 60000, onboarded: true, startDate: DateTime(2026, 11, 1))))
        .pumpScreen(tester, const SettingsScreen());
    expect(find.byKey(const Key('settings_income')), findsNothing);
  });

  testWidgets('edit_plan_on_budget_tab_updates_limit', (tester) async {
    final h = await TestHarness.create(tester,
        now: DateTime(2026, 11, 20, 12),
        settings: BudgetSettings(
            monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 11, 1)));
    await h.pumpScreen(tester, const TrendsReportsScreen());
    await tester.tap(find.byKey(const Key('edit_plan')));
    await tester.pumpAndSettle();
    expect(find.text('600.00'), findsOneWidget);
    expect(find.textContaining(r'$15.00'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('settings_income')), '900');
    await tester.pump();
    expect(find.textContaining(r'$25.00'), findsOneWidget, reason: 'preview: (900-150)/30');
    await tester.tap(find.byKey(const Key('settings_save')));
    await tester.pumpAndSettle();

    final s = SettingsRepository(h.prefs).load();
    expect(s.monthlyIncomeCents, 90000);
    expect(s.fixedExpensesCents, 15000);
    expect(s.startDate, DateTime(2026, 11, 1), reason: 'start date unchanged');
    expect(s.onboarded, isTrue);
    expect(find.byKey(const Key('settings_income')), findsNothing, reason: 'sheet closes after saving');
  });

  testWidgets('backup_actions_present', (tester) async {
    final h = await TestHarness.create(tester,
        settings: BudgetSettings(monthlyIncomeCents: 60000, onboarded: true, startDate: DateTime(2026, 11, 1)));
    await h.pumpScreen(tester, const SettingsScreen());
    expect(find.byKey(const Key('backup_export')), findsOneWidget);
    expect(find.byKey(const Key('backup_restore')), findsOneWidget);
    expect(find.byKey(const Key('csv_export')), findsOneWidget);
  });
}
