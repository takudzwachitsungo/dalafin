import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/auth/auth_screens.dart';
import 'package:dalafin/features/settings/settings_screen.dart';
import '../helpers/test_app.dart';

Future<TestHarness> setup(WidgetTester tester) async => TestHarness.create(tester,
    settings: BudgetSettings(monthlyIncomeCents: 60000, onboarded: true, startDate: DateTime(2026, 11, 1)));

Future<void> openProfile(WidgetTester tester, TestHarness h) async {
  await h.pumpApp(tester);
  await tester.tap(find.byKey(const Key('nav_profile')));
  await tester.pumpAndSettle();
}

Future<void> tapRow(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('reminder_on_picks_time_and_schedules', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const SettingsScreen());
    await tapRow(tester, 'set_reminder');
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(h.prefs.getString('reminder_time'), '19:30');
    expect(h.reminders.log, ['daily 19:30']);
    expect(find.text('Every day at 19:30'), findsOneWidget);

    await tapRow(tester, 'set_reminder_off');
    expect(h.prefs.getString('reminder_time'), isNull);
    expect(h.reminders.log.last, 'cancel');
  });

  testWidgets('reflection_can_be_turned_off', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const SettingsScreen());
    await tapRow(tester, 'set_reflection');
    expect(h.prefs.getBool('reflection_on'), isFalse);
  });

  testWidgets('payday_sets_month_start', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const SettingsScreen());
    await tapRow(tester, 'set_payday');
    await tester.scrollUntilVisible(find.byKey(const Key('payday_25')), 200,
        scrollable: find.descendant(of: find.byKey(const Key('payday_list')), matching: find.byType(Scrollable)));
    await tester.tap(find.byKey(const Key('payday_25')));
    await tester.pumpAndSettle();
    expect(h.prefs.getInt('payday'), 25);
    expect(find.text('Starts on the 25th'), findsOneWidget);
  });

  testWidgets('rates_screen_saves_own_rate', (tester) async {
    final h = await setup(tester);
    await h.prefs.setString('rates_json', '{"ZAR":18.5,"ZWG":26.0}');
    await h.prefs.setString('rates_at', DateTime(2026, 11, 10, 8).toIso8601String());
    await h.pumpScreen(tester, const SettingsScreen());
    await tapRow(tester, 'set_rates');
    expect(find.text('1 USD = 18.50 ZAR'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('rate_ZAR')), '20');
    await tester.tap(find.byKey(const Key('rates_save')));
    await tester.pumpAndSettle();
    expect(h.prefs.getDouble('rate_override_ZAR'), 20);
  });

  testWidgets('lock_unavailable_is_explained', (tester) async {
    final h = await setup(tester);
    h.biometrics.isAvailable = false;
    await h.pumpScreen(tester, const SettingsScreen());
    await tester.ensureVisible(find.byKey(const Key('set_lock')));
    await tester.pumpAndSettle();
    expect(find.text('Not available on this phone'), findsOneWidget);
    await tester.tap(find.byKey(const Key('set_lock')));
    await tester.pumpAndSettle();
    expect(h.prefs.getBool('app_lock'), isNot(true));
  });

  testWidgets('lock_turns_on_after_fingerprint', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const SettingsScreen());
    await tapRow(tester, 'set_lock');
    expect(h.biometrics.asked, 1);
    expect(h.prefs.getBool('app_lock'), isTrue);
  });

  testWidgets('app_opens_locked_and_unlocks', (tester) async {
    final h = await setup(tester);
    await h.prefs.setBool('app_lock', true);
    await h.pumpApp(tester);
    expect(find.byKey(const Key('lock_screen')), findsOneWidget);
    expect(find.byKey(const Key('nav_home')), findsNothing);
    await tester.tap(find.byKey(const Key('unlock')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lock_screen')), findsNothing);
    expect(find.byKey(const Key('nav_home')), findsOneWidget);
  });

  testWidgets('change_password', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const SettingsScreen());
    await tapRow(tester, 'change_password');
    await tester.enterText(find.byKey(const Key('cp_current')), 'secret123');
    await tester.enterText(find.byKey(const Key('cp_new')), 'newsecret9');
    await tester.pump();
    await tester.tap(find.byKey(const Key('cp_save')));
    await tester.pumpAndSettle();
    expect(h.auth.calls, contains('change'));
    expect(find.text('Password changed'), findsOneWidget);
  });

  testWidgets('delete_account_signs_out', (tester) async {
    final h = await setup(tester);
    await openProfile(tester, h);
    await tapRow(tester, 'delete_account');
    await tester.enterText(find.byKey(const Key('del_password')), 'secret123');
    await tester.pump();
    await tester.tap(find.byKey(const Key('del_confirm')));
    await tester.pumpAndSettle();
    expect(h.auth.calls, contains('delete'));
    expect(find.byType(WelcomeScreen), findsOneWidget);
  });

  testWidgets('addon_switches_show_and_hide_cards', (tester) async {
    final h = await setup(tester);
    await openProfile(tester, h);
    expect(find.text('Add-ons'), findsOneWidget);
    await tapRow(tester, 'addon_investments');
    await tapRow(tester, 'addon_rounds');
    expect(h.prefs.getBool('addon_investments'), isTrue);
    expect(h.prefs.getBool('addon_rounds'), isTrue);
    await tester.tap(find.byKey(const Key('nav_wallets')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('shares_card')), findsOneWidget);
    expect(find.byKey(const Key('rounds_card')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav_profile')));
    await tester.pumpAndSettle();
    await tapRow(tester, 'addon_rounds');
    await tester.tap(find.byKey(const Key('nav_wallets')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rounds_card')), findsNothing);
    expect(find.byKey(const Key('shares_card')), findsOneWidget);
  });
}
