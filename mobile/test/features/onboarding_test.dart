import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/settings_repository.dart';
import '../helpers/test_app.dart';

Future<void> enterMoney(WidgetTester tester, String key, String value) async {
  await tester.enterText(find.byKey(Key(key)), value);
  await tester.pump();
}

void main() {
  testWidgets('fresh_install_shows_onboarding', (tester) async {
    final h = await TestHarness.create(tester);
    await h.pumpApp(tester);
    expect(find.byKey(const Key('onboarding')), findsOneWidget);
  });

  testWidgets('income_required', (tester) async {
    final h = await TestHarness.create(tester);
    await h.pumpApp(tester);
    final next = find.byKey(const Key('onboarding_next'));
    expect(tester.widget<ElevatedButton>(next).onPressed, isNull);
    await enterMoney(tester, 'income_field', '600');
    expect(tester.widget<ElevatedButton>(next).onPressed, isNotNull);
  });

  testWidgets('completing_onboarding_creates_wallets_and_limit', (tester) async {
    final h = await TestHarness.create(tester, now: DateTime(2026, 11, 10, 12));
    await h.pumpApp(tester);

    await enterMoney(tester, 'income_field', '600');
    await enterMoney(tester, 'fixed_field', '150');
    await enterMoney(tester, 'savings_field', '0');
    await tester.tap(find.byKey(const Key('onboarding_next')));
    await tester.pumpAndSettle();

    // Wallet page: defaults kept (Cash, EcoCash USD, Bank Card on; ZiG off).
    expect(find.text('EcoCash ZiG'), findsOneWidget);
    await tester.tap(find.byKey(const Key('onboarding_next')));
    await tester.pumpAndSettle();

    expect(find.text(r'$15.00'), findsOneWidget, reason: 'Nov has 30 days: 450/30');
    await tester.tap(find.byKey(const Key('onboarding_finish')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('onboarding')), findsNothing);
    expect(find.byKey(const Key('nav_home')), findsOneWidget);

    final settings = SettingsRepository(h.prefs).load();
    expect(settings.onboarded, isTrue);
    expect(settings.monthlyIncomeCents, 60000);
    expect(settings.fixedExpensesCents, 15000);
    expect(settings.startDate, DateTime(2026, 11, 10));
    final wallets = await AccountRepository(h.db).listWithBalances();
    expect(wallets.map((w) => w.account.name), ['USD Cash', 'EcoCash USD', 'Bank Card']);
  });

  testWidgets('wallet_opening_balance_saved', (tester) async {
    final h = await TestHarness.create(tester);
    await h.pumpApp(tester);
    await enterMoney(tester, 'income_field', '600');
    await tester.tap(find.byKey(const Key('onboarding_next')));
    await tester.pumpAndSettle();
    await enterMoney(tester, 'opening_EcoCash USD', '30.50');
    await tester.tap(find.byKey(const Key('onboarding_next')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('onboarding_finish')));
    await tester.pumpAndSettle();
    final wallets = await AccountRepository(h.db).listWithBalances();
    expect(wallets.firstWhere((w) => w.account.name == 'EcoCash USD').balanceCents, 3050);
  });
}
