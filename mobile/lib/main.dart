import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'core/constants/app_theme.dart';
import 'core/notifications/notification_service.dart';
import 'core/providers.dart';
import 'core/storage/app_database.dart';
import 'core/ui/kit.dart';
import 'features/dashboard/presentation/screens/today_dashboard_screen.dart';
import 'features/insights/insights_screen.dart';
import 'features/log_spend/presentation/screens/log_spend_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/reports/presentation/screens/trends_reports_screen.dart';
import 'features/wallets/wallets_screen.dart';

/// Overridable so widget tests don't fetch Google Fonts.
final appThemeProvider = Provider<ThemeData>((ref) {
  ref.watch(darkThemeProvider); // rebuild the theme when the palette changes
  return AppTheme.current;
});

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.instance.initialize();
  final prefs = await SharedPreferences.getInstance();
  final dbPath = p.join(await getDatabasesPath(), 'dalafin.db');
  runApp(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      databaseProvider.overrideWithValue(AppDatabase(factory: databaseFactory, path: dbPath)),
    ],
    child: const DalafinApp(),
  ));
}

class DalafinApp extends ConsumerWidget {
  const DalafinApp({super.key});

  static bool? _shownDark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onboarded = ref.watch(settingsProvider.select((s) => s.onboarded));
    final dark = ref.watch(darkThemeProvider); // the notifier also switches DT.palette
    if (_shownDark != null && _shownDark != dark) {
      // Colours are read while building, so every widget must rebuild; state is kept.
      WidgetsBinding.instance.addPostFrameCallback((_) => _rebuildAll(context));
    }
    _shownDark = dark;
    return MaterialApp(
      title: 'Dalafin',
      debugShowCheckedModeBanner: false,
      theme: ref.watch(appThemeProvider),
      // Screens have no AppBar, so the status/nav bar icons follow the theme here.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: (DT.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: DT.bg,
          systemNavigationBarIconBrightness: DT.isDark ? Brightness.light : Brightness.dark,
        ),
        child: child!,
      ),
      home: onboarded ? const MainNavigationWrapper() : const OnboardingScreen(),
    );
  }
}

void _rebuildAll(BuildContext context) {
  void mark(Element e) {
    e.markNeedsBuild();
    e.visitChildren(mark);
  }

  if (context.mounted) (context as Element).visitChildren(mark);
}

class MainNavigationWrapper extends ConsumerStatefulWidget {
  const MainNavigationWrapper({super.key});

  @override
  ConsumerState<MainNavigationWrapper> createState() => _MainNavigationWrapperState();
}

class _MainNavigationWrapperState extends ConsumerState<MainNavigationWrapper> with WidgetsBindingObserver {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-read everything on resume so missed days get closed (Task 5).
    if (state == AppLifecycleState.resumed) ref.read(dataVersionProvider.notifier).state++;
  }

  void _openLogSpend() => Navigator.of(context).push(
        MaterialPageRoute(fullscreenDialog: true, builder: (_) => const LogSpendScreen()),
      );

  static const _items = [
    PillNavItem(Icons.home_outlined, 'Home'),
    PillNavItem(Icons.bar_chart_rounded, 'Budget'),
    PillNavItem(Icons.auto_awesome_outlined, 'Insights'),
    PillNavItem(Icons.account_balance_wallet_outlined, 'Wallets'),
  ];

  @override
  Widget build(BuildContext context) {
    final screens = [
      TodayDashboardScreen(onLogSpendPressed: _openLogSpend),
      TrendsReportsScreen(onAdd: _openLogSpend),
      InsightsScreen(onSwitchTab: (i) => setState(() => _currentIndex = i)),
      const WalletsScreen(),
    ];
    return Scaffold(
      backgroundColor: DT.bg,
      extendBody: true,
      body: IndexedStack(index: _currentIndex, children: screens),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: PillNav(
          index: _currentIndex,
          items: _items,
          onTap: (i) => setState(() => _currentIndex = i),
        ),
      ),
    );
  }
}
