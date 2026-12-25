import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/ui/kit.dart';
import 'package:dalafin/features/history/history_screen.dart';
import 'package:dalafin/features/insights/insights_screen.dart';
import 'package:dalafin/features/reflections/presentation/screens/nightly_reflection_dialog.dart';
import 'package:dalafin/features/reports/presentation/screens/trends_reports_screen.dart';
import 'package:dalafin/features/settings/settings_screen.dart';
import 'package:dalafin/features/wallets/wallets_screen.dart';
import 'package:dalafin/features/wishlist/presentation/screens/wishlist_screen.dart';
import '../helpers/test_app.dart';

/// Every page shares one header and the same side margin.
void main() {
  final screens = <String, Widget>{
    'Budget': const TrendsReportsScreen(),
    'Wishlist': const WishlistScreen(),
    'Wallets': const WalletsScreen(),
    'Profile': const SettingsScreen(),
    'History': const HistoryScreen(),
    'Notifications': const InsightsScreen(),
  };

  for (final entry in screens.entries) {
    testWidgets('${entry.key}_uses_page_header_and_gutter', (tester) async {
      final h = await TestHarness.create(tester);
      await h.prefsSave(tester);
      await h.pumpScreen(tester, entry.value, size: const Size(412, 900));
      final header = find.byType(PageHeader);
      expect(header, findsOneWidget);
      expect(tester.widget<PageHeader>(header).title, entry.key);
      expect(tester.getTopLeft(header).dx, DT.gutter);
      expect(tester.getTopRight(header).dx, 412 - DT.gutter);
    });
  }

  testWidgets('reflection_uses_dialog_shell', (tester) async {
    final h = await TestHarness.create(tester, now: DateTime(2026, 11, 20, 20));
    await h.pumpScreen(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog(context: context, builder: (_) => const NightlyReflectionDialog()),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(DDialog), findsOneWidget);
    expect(find.text('Nightly reflection'), findsOneWidget);
  });
}
