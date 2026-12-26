import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/constants/app_theme.dart';
import 'package:dalafin/features/settings/settings_screen.dart';
import '../helpers/test_app.dart';

void main() {
  testWidgets('profile_shows_account_name_without_editing', (tester) async {
    final h = await TestHarness.create(tester);
    await h.prefs.setString('user_name', 'Tendai');
    await h.prefsSave(tester);
    await h.pumpScreen(tester, const SettingsScreen());
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Tendai'), findsOneWidget);
    expect(find.text('tk@example.com'), findsOneWidget);
    expect(find.byKey(const Key('profile_avatar')), findsOneWidget, reason: 'a blob avatar made from the email');
    expect(find.byKey(const Key('profile_name')), findsNothing, reason: 'the name comes from sign up');
  });

  test('theme_uses_bundled_inter', () {
    expect(AppTheme.current.textTheme.bodyMedium?.fontFamily, 'Inter');
    for (final f in ['Inter-Regular', 'Inter-Medium', 'Inter-SemiBold', 'Inter-Bold', 'InterDisplay-Bold']) {
      expect(File('assets/fonts/$f.ttf').existsSync(), isTrue, reason: f);
    }
    expect(File('pubspec.yaml').readAsStringSync(), contains('assets/fonts/Inter-Regular.ttf'));
  });
}
