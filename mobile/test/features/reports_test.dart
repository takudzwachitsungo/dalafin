import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/ui/kit.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/reports/presentation/screens/trends_reports_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

Future<TestHarness> setup(WidgetTester tester) async {
  final h = await TestHarness.create(tester,
      now: DateTime(2026, 11, 20, 12),
      settings: BudgetSettings(
          monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 11, 12)));
  await AccountRepository(h.db).create(testAccount('cash', opening: 50000));
  final txns = TransactionRepository(h.db);
  await txns.add(testTxn('s', TxnType.expense, 'cash', amount: 7000, category: 'Shopping', at: DateTime(2026, 11, 15, 9)));
  await txns.add(testTxn('f', TxnType.expense, 'cash', amount: 700, at: DateTime(2026, 11, 16, 9)));
  return h;
}

void main() {
  testWidgets('screen_shows_real_numbers', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const TrendsReportsScreen());
    expect(find.text('6 / 7'), findsOneWidget, reason: r'Nov 15: $70 spent vs $60 available ($15 + $45 rollover)');
    expect(find.text('Shopping'), findsOneWidget);
    expect(find.byKey(const Key('heat_2026-11-15')), findsOneWidget);
    expect(find.text('Download Excel Report'), findsNothing);
  });

  testWidgets('edit_category_limit', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const TrendsReportsScreen());
    await tester.tap(find.text('Shopping'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('limit_field')), '20');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(await TransactionRepository(h.db).getCategoryLimits(), {'Shopping': 2000});
    expect(find.text(r'$70.00 / $20.00'), findsOneWidget);
  });

  testWidgets('only_spent_or_limited_categories_listed', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const TrendsReportsScreen());
    expect(find.byType(CategoryBar), findsNWidgets(2), reason: 'Shopping and Food & Dining, like the reference');
    expect(find.widgetWithText(CategoryBar, 'Transport'), findsNothing);
  });

  testWidgets('limit_for_unspent_category', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const TrendsReportsScreen());
    await tester.ensureVisible(find.byKey(const Key('add_category_limit')));
    await tester.tap(find.byKey(const Key('add_category_limit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('limitcat_Transport')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('limit_field')), '15');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(await TransactionRepository(h.db).getCategoryLimits(), {'Transport': 1500});
    expect(find.widgetWithText(CategoryBar, 'Transport'), findsOneWidget);
  });

  testWidgets('ring_is_reference_size', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const TrendsReportsScreen());
    expect(tester.getSize(find.byType(BudgetRing)), const Size(200, 200));
  });

  testWidgets('week_toggle_changes_totals', (tester) async {
    final h = await TestHarness.create(tester,
        now: DateTime(2026, 11, 25, 12),
        settings: BudgetSettings(monthlyIncomeCents: 60000, onboarded: true, startDate: DateTime(2026, 11, 1)));
    await AccountRepository(h.db).create(testAccount('cash', opening: 50000));
    final txns = TransactionRepository(h.db);
    await txns.add(testTxn('a', TxnType.expense, 'cash', amount: 1000, at: DateTime(2026, 11, 25, 9)));
    await txns.add(testTxn('b', TxnType.expense, 'cash', amount: 4000, at: DateTime(2026, 11, 5, 9)));
    await h.pumpScreen(tester, const TrendsReportsScreen());
    String total() => tester.widget<Text>(find.descendant(of: find.byKey(const Key('ring_total')), matching: find.byType(Text))).data!;
    expect(total(), r'$50.00');
    await tester.tap(find.byKey(const Key('period_week')));
    await tester.pumpAndSettle();
    expect(total(), r'$10.00');
  });

  testWidgets('empty_month_ring', (tester) async {
    final h = await TestHarness.create(tester,
        now: DateTime(2026, 11, 25, 12),
        settings: BudgetSettings(monthlyIncomeCents: 60000, onboarded: true, startDate: DateTime(2026, 11, 25)));
    await h.pumpScreen(tester, const TrendsReportsScreen());
    expect(find.text('No spending yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ring_leaves_out_fixed_bills_and_says_so', (tester) async {
    final h = await setup(tester); // $77.00 of daily spending
    await TransactionRepository(h.db).add(
        testTxn('n', TxnType.expense, 'cash', amount: 799, category: 'Entertainment', at: DateTime(2026, 11, 17, 9))
            .copyWith(fixed: true));
    await h.pumpScreen(tester, const TrendsReportsScreen());
    final total = find.descendant(of: find.byKey(const Key('ring_total')), matching: find.byType(Text));
    expect(tester.widget<Text>(total).data, r'$77.00', reason: 'its budget already has the bills taken off');
    expect(tester.widget<Text>(find.byKey(const Key('ring_bills'))).data, r'Plus $7.99 in fixed bills');
    expect(find.widgetWithText(CategoryBar, 'Entertainment'), findsOneWidget, reason: 'the list still shows it');
  });

  testWidgets('no_bills_line_without_fixed_bills', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const TrendsReportsScreen());
    expect(find.byKey(const Key('ring_bills')), findsNothing);
  });

  testWidgets('ring_budget_starts_at_onboarding', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const TrendsReportsScreen());
    expect(find.text(r'Spent of $135.00'), findsOneWidget, reason: r'onboarded Nov 12: 9 days x $15, not 20 days');
  });

  testWidgets('year_view_counts_whole_year', (tester) async {
    final h = await TestHarness.create(tester,
        now: DateTime(2026, 11, 25, 12),
        settings: BudgetSettings(monthlyIncomeCents: 60000, onboarded: true, startDate: DateTime(2026, 1, 1)));
    await AccountRepository(h.db).create(testAccount('cash', opening: 50000));
    final txns = TransactionRepository(h.db);
    await txns.add(testTxn('a', TxnType.expense, 'cash', amount: 1000, at: DateTime(2026, 11, 25, 9)));
    await txns.add(testTxn('b', TxnType.expense, 'cash', amount: 4000, at: DateTime(2026, 3, 5, 9)));
    await h.pumpScreen(tester, const TrendsReportsScreen());
    await tester.tap(find.byKey(const Key('period_year')));
    await tester.pumpAndSettle();
    String total() => tester.widget<Text>(find.descendant(of: find.byKey(const Key('ring_total')), matching: find.byType(Text))).data!;
    expect(total(), r'$50.00');
  });
}
