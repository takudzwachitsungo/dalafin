import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/ui/tokens.dart';
import 'package:dalafin/features/settings/settings_screen.dart';
import '../helpers/test_app.dart';

void main() {
  testWidgets('app_starts_light', (tester) async {
    final h = await TestHarness.create(tester);
    await h.prefsSave(tester);
    await h.pumpApp(tester);
    expect(DT.isDark, isFalse);
    final regions = tester.widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
        find.byWidgetPredicate((w) => w is AnnotatedRegion<SystemUiOverlayStyle>));
    expect(regions.any((r) => r.value.statusBarIconBrightness == Brightness.dark), isTrue,
        reason: 'dark icons on the light background');
  });

  testWidgets('settings_switches_to_dark_and_remembers', (tester) async {
    final h = await TestHarness.create(tester);
    await h.prefsSave(tester);
    await h.pumpScreen(tester, const SettingsScreen());
    await tester.ensureVisible(find.byKey(const Key('appearance_dark')));
    await tester.tap(find.byKey(const Key('appearance_dark')));
    await tester.pumpAndSettle();
    expect(h.prefs.getString('theme_mode'), 'dark');
    expect(DT.isDark, isTrue);
  });

  testWidgets('dark_choice_survives_restart', (tester) async {
    final h = await TestHarness.create(tester);
    await h.prefsSave(tester);
    await h.prefs.setString('theme_mode', 'dark');
    await h.pumpApp(tester);
    expect(DT.isDark, isTrue);
  });
}
