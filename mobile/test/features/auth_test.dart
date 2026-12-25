import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/auth/auth.dart';
import '../helpers/test_app.dart';

void main() {
  testWidgets('signed_out_opens_on_welcome', (tester) async {
    final h = await TestHarness.create(tester, signedIn: false);
    await h.pumpApp(tester);
    expect(find.byKey(const Key('welcome')), findsOneWidget);
    expect(find.byKey(const Key('onboarding')), findsNothing);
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
    expect(h.prefs.getString('auth_token'), 'access');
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
    expect(h.prefs.getString('auth_token'), isNull);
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
    await tester.enterText(find.byKey(const Key('server_url')), '192.168.1.20:8000');
    await tester.tap(find.byKey(const Key('server_save')));
    await tester.pumpAndSettle();
    expect(h.prefs.getString('api_base_url'), 'http://192.168.1.20:8000');
    expect(find.textContaining('192.168.1.20:8000'), findsOneWidget);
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
    await tester.tap(find.byKey(const Key('sign_out')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dialog_confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('welcome')), findsOneWidget);
    expect(h.prefs.getString('auth_token'), isNull);
  });

  test('default server is the emulator host', () {
    expect(defaultServerUrl, 'http://10.0.2.2:8000');
  });
}
