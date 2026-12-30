import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/dashboard/presentation/screens/today_dashboard_screen.dart';
import 'package:dalafin/features/log_spend/presentation/screens/log_spend_screen.dart';
import 'package:dalafin/features/recurring/recurring_screen.dart';
import 'package:dalafin/features/wallets/wallets_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

/// Real phones: 360dp wide, short, often with a larger system font.
const small = Size(360, 640);

void bigText(WidgetTester tester, double scale) {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  testWidgets('nav_fits_small_screen_big_text', (tester) async {
    final h = await TestHarness.create(tester);
    await h.prefsSave(tester);
    bigText(tester, 1.3);
    await h.pumpApp(tester, size: small);
    for (final tab in ['wishlist', 'wallets', 'profile', 'budget', 'home']) {
      await tester.tap(find.byKey(Key('nav_$tab')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
  });

  testWidgets('hero_over_budget_fits_small_screen', (tester) async {
    final h = await TestHarness.create(tester,
        settings: BudgetSettings(
            monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 11, 10)));
    await AccountRepository(h.db).create(testAccount('cash', opening: 500000));
    await TransactionRepository(h.db).add(testTxn('t', TxnType.expense, 'cash', amount: 123456, at: DateTime(2026, 11, 10, 9)));
    bigText(tester, 1.2);
    await h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}), size: small);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('today'), findsWidgets, reason: 'the over-today chip');
  });

  testWidgets('money_sheet_long_wallet_name', (tester) async {
    final h = await TestHarness.create(tester);
    await AccountRepository(h.db).create(testAccount('cash', opening: 1000));
    await AccountRepository(h.db).create(Account(
        id: 'long',
        name: 'My very long savings wallet name for school fees and rent',
        accountType: 'bank',
        openingBalanceCents: 1000,
        tariff: TariffType.none,
        createdAt: DateTime(2026, 1, 1)));
    await h.pumpScreen(tester, const WalletsScreen(), size: small);
    await tester.tap(find.byKey(const Key('transfer')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('log_spend_keyboard_open_hides_keypad', (tester) async {
    final h = await TestHarness.create(tester);
    await AccountRepository(h.db).create(testAccount('cash', opening: 1000));
    await h.pumpScreen(tester, const LogSpendScreen(), size: small);
    expect(find.byKey(const Key('key_1')), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280 * 1.5);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('key_1')), findsNothing, reason: 'system keyboard is up, so the keypad steps aside');
  });

  testWidgets('get_started_fits_small_screen_big_text', (tester) async {
    final h = await TestHarness.create(tester);
    bigText(tester, 1.3);
    await h.pumpApp(tester, size: small);
    expect(tester.takeException(), isNull, reason: 'money now');
    final page = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const Key('ob_bank_ZWG')), 120, scrollable: page);
    expect(tester.takeException(), isNull, reason: 'last wallet');
    await tester.tap(find.byKey(const Key('onboarding_next')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('ob_add_income')), 120, scrollable: page);
    await tester.tap(find.byKey(const Key('ob_add_income')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('ob_inc_wallet_0_bank')), 120, scrollable: page);
    expect(tester.takeException(), isNull, reason: 'income card');
    await tester.tap(find.byKey(const Key('onboarding_skip')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('ob_add_bill')), 120, scrollable: page);
    await tester.tap(find.byKey(const Key('ob_add_bill')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bill_svc_netflix')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bill_plan_premium')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bill_save')));
    await tester.pumpAndSettle();
    expect(find.text('Netflix Premium'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('ob_qs_0')), 120, scrollable: page);
    await tester.tap(find.byKey(const Key('ob_qs_0')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('ob_qs_3')), 120, scrollable: page);
    expect(tester.takeException(), isNull, reason: 'bills and everyday spends');
  });

  testWidgets('add_a_bill_fits_small_screen_big_text', (tester) async {
    final h = await TestHarness.create(tester);
    await AccountRepository(h.db).create(testAccount('cash', opening: 1000));
    bigText(tester, 1.3);
    await h.pumpScreen(tester, const RecurringScreen(), size: small);
    expect(tester.takeException(), isNull, reason: 'recurring');
    await tester.tap(find.byKey(const Key('rec_add_bill')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'services');
    await tester.scrollUntilVisible(find.byKey(const Key('bill_svc_dstv')), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.byKey(const Key('bill_svc_dstv')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'plans');
  });
}
