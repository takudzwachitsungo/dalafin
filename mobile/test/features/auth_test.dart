import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/auth/auth.dart';
import 'package:dalafin/core/providers.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../helpers/test_app.dart';

void main() {
  testWidgets('signed_out_opens_on_welcome', (tester) async {
    final h = await TestHarness.create(tester, signedIn: false);
    await h.pumpApp(tester);
    expect(find.byKey(const Key('welcome')), findsOneWidget);
    expect(find.byKey(const Key('onboarding')), findsNothing);
  });

  testWidgets('app_is_called_dalafin', (tester) async {
    final h = await TestHarness.create(tester, signedIn: false);
    await h.pumpApp(tester);
    expect(find.text('Dalafin'), findsOneWidget, reason: 'the Welcome wordmark');
    expect(find.textContaining('Dura'), findsNothing);
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).title, 'Dalafin');
  });

  testWidgets('sign_in_then_onboarding', (tester) async {
    final h = await TestHarness.create(tester, signedIn: false);
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('welcome_sign_in')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('auth_email')), ' TK@example.com');
    await tester.enterText(find.byKey(const Key('auth_password')), 'secret123');
    await tester.tap(find.byKey(const Key('sign_in_submit')));
    await tester.pumpAndSettle();
    expect(h.auth.calls.first, 'login:tk@example.com');
    expect(h.tokens.tokens?.access, 'access');
    expect(find.byKey(const Key('onboarding')), findsOneWidget, reason: 'new phone: set up the budget next');
    expect(find.byKey(const Key('sign_in_submit')), findsNothing, reason: 'auth screens are gone from the stack');
  });

  testWidgets('sign_in_goes_home_when_onboarded', (tester) async {
    final h = await TestHarness.create(tester, signedIn: false);
    await h.prefsSave(tester);
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('welcome_sign_in')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('auth_email')), 'tk@example.com');
    await tester.enterText(find.byKey(const Key('auth_password')), 'secret123');
    await tester.tap(find.byKey(const Key('sign_in_submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open_notifications')), findsOneWidget);
  });

  testWidgets('sign_in_shows_server_error', (tester) async {
    final h = await TestHarness.create(tester, signedIn: false);
    h.auth.error = 'Incorrect email or password';
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('welcome_sign_in')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('auth_email')), 'tk@example.com');
    await tester.enterText(find.byKey(const Key('auth_password')), 'wrong-one');
    await tester.tap(find.byKey(const Key('sign_in_submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('auth_error')), findsOneWidget);
    expect(find.text('Incorrect email or password'), findsOneWidget);
    expect(h.tokens.tokens, isNull);
  });

  testWidgets('sign_in_checks_fields_before_sending', (tester) async {
    final h = await TestHarness.create(tester, signedIn: false);
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('welcome_sign_in')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('auth_email')), 'not-an-email');
    await tester.tap(find.byKey(const Key('sign_in_submit')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
    expect(h.auth.calls, isEmpty);
  });

  testWidgets('sign_up_creates_account', (tester) async {
    final h = await TestHarness.create(tester, signedIn: false);
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('welcome_sign_up')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('auth_name')), 'Takudzwa');
    await tester.enterText(find.byKey(const Key('auth_email')), 'tk@example.com');
    await tester.enterText(find.byKey(const Key('auth_password')), 'short');
    await tester.tap(find.byKey(const Key('sign_up_submit')));
    await tester.pumpAndSettle();
    expect(find.text('Use at least 8 characters'), findsOneWidget);
    expect(h.auth.calls, isEmpty);

    await tester.enterText(find.byKey(const Key('auth_password')), 'long-enough');
    await tester.tap(find.byKey(const Key('sign_up_submit')));
    await tester.pumpAndSettle();
    expect(h.auth.calls, ['register:tk@example.com', 'login:tk@example.com']);
    expect(h.prefs.getString('user_name'), 'Takudzwa');
    expect(find.byKey(const Key('onboarding')), findsOneWidget);
  });

  testWidgets('switch_between_sign_in_and_sign_up', (tester) async {
    final h = await TestHarness.create(tester, signedIn: false);
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('welcome_sign_in')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('go_sign_up')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sign_up_submit')), findsOneWidget);
    await tester.tap(find.byKey(const Key('go_sign_in')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sign_in_submit')), findsOneWidget);
  });

  testWidgets('server_address_can_be_changed', (tester) async {
    final h = await TestHarness.create(tester, signedIn: false);
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('server_settings')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('server_url')), '10.0.0.5:9000');
    await tester.tap(find.byKey(const Key('server_save')));
    await tester.pumpAndSettle();
    expect(h.prefs.getString('api_base_url'), 'http://10.0.0.5:9000');
    await tester.tap(find.byKey(const Key('server_settings')));
    await tester.pumpAndSettle();
    expect(find.text('http://10.0.0.5:9000'), findsOneWidget, reason: 'the sheet shows the saved address');
  });

  testWidgets('profile_shows_account_and_signs_out', (tester) async {
    final h = await TestHarness.create(tester);
    await h.prefsSave(tester);
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('nav_profile')));
    await tester.pumpAndSettle();
    expect(find.text('tk@example.com'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('sign_out')), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const Key('sign_out')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sign_out')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dialog_confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('welcome')), findsOneWidget);
    expect(h.tokens.tokens, isNull);
  });

  testWidgets('forgot_password_resets_and_signs_in', (tester) async {
    final h = await TestHarness.create(tester, signedIn: false);
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('welcome_sign_in')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('auth_email')), 'tk@example.com');
    await tester.tap(find.byKey(const Key('forgot_password')));
    await tester.pumpAndSettle();
    expect(find.text('tk@example.com'), findsOneWidget, reason: 'email carried over');
    await tester.tap(find.byKey(const Key('reset_send')));
    await tester.pumpAndSettle();
    expect(h.auth.calls, ['forgot:tk@example.com']);

    await tester.enterText(find.byKey(const Key('reset_code')), '123456');
    await tester.enterText(find.byKey(const Key('auth_password')), 'short');
    await tester.tap(find.byKey(const Key('reset_submit')));
    await tester.pumpAndSettle();
    expect(find.text('Use at least 8 characters'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('auth_password')), 'new-password');
    await tester.tap(find.byKey(const Key('reset_submit')));
    await tester.pumpAndSettle();
    expect(h.auth.calls.skip(1), ['reset:tk@example.com:123456', 'login:tk@example.com']);
    expect(find.byKey(const Key('onboarding')), findsOneWidget);
  });

  testWidgets('reset_shows_wrong_code', (tester) async {
    final h = await TestHarness.create(tester, signedIn: false);
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('welcome_sign_in')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('forgot_password')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('reset_email')), 'tk@example.com');
    await tester.tap(find.byKey(const Key('reset_send')));
    await tester.pumpAndSettle();
    h.auth.error = 'That code is wrong or has expired. Request a new one.';
    await tester.enterText(find.byKey(const Key('reset_code')), '000000');
    await tester.enterText(find.byKey(const Key('auth_password')), 'new-password');
    await tester.tap(find.byKey(const Key('reset_submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('auth_error')), findsOneWidget);
    expect(h.tokens.tokens, isNull);
  });

  testWidgets('sign_in_on_new_phone_restores_account_data', (tester) async {
    // The account's copy, made on "another phone".
    final other = await TestHarness.create(tester, signedIn: false);
    await other.prefsSave(tester);
    await AccountRepository(other.db).create(Account(
        id: 'w1', name: 'Old phone wallet', accountType: 'cash', openingBalanceCents: 2500, createdAt: DateTime(2026, 11, 1)));
    final json = await ProviderContainer(overrides: other.overrides).read(backupServiceProvider).exportJson();

    final h = await TestHarness.create(tester, signedIn: false);
    h.remote.data = json;
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('welcome_sign_in')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('auth_email')), 'tk@example.com');
    await tester.enterText(find.byKey(const Key('auth_password')), 'secret123');
    await tester.tap(find.byKey(const Key('sign_in_submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('onboarding')), findsNothing, reason: 'setup skipped');
    expect(find.byKey(const Key('open_notifications')), findsOneWidget);
    expect((await AccountRepository(h.db).listWithBalances()).single.account.name, 'Old phone wallet');
  });

  testWidgets('profile_sync_now', (tester) async {
    final h = await TestHarness.create(tester);
    await h.prefsSave(tester);
    await h.pumpApp(tester);
    await tester.tap(find.byKey(const Key('nav_profile')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('sync_row')), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Not synced yet'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sync_row')));
    await tester.pumpAndSettle();
    expect(h.remote.puts, 1);
    expect(find.text('Synced just now'), findsOneWidget);
  });

  test('default server is the production server over https', () {
    expect(defaultServerUrl, 'https://dura-api-bdf591.azurewebsites.net');
  });
}
