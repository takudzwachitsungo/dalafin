import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'core/constants/app_theme.dart';
import 'core/notifications/notification_service.dart';
import 'core/providers.dart';
import 'core/storage/app_database.dart';
import 'features/dashboard/presentation/screens/today_dashboard_screen.dart';
import 'features/log_spend/presentation/screens/log_spend_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/reports/presentation/screens/trends_reports_screen.dart';
import 'features/wallets/wallets_screen.dart';
import 'features/wishlist/presentation/screens/wishlist_screen.dart';

/// Overridable so widget tests don't fetch Google Fonts.
final appThemeProvider = Provider<ThemeData>((ref) => AppTheme.lightTheme);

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onboarded = ref.watch(settingsProvider.select((s) => s.onboarded));
    return MaterialApp(
      title: 'Dalafin',
      debugShowCheckedModeBanner: false,
      theme: ref.watch(appThemeProvider),
      home: onboarded ? const MainNavigationWrapper() : const OnboardingScreen(),
    );
  }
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

  @override
  Widget build(BuildContext context) {
    final screens = [
      TodayDashboardScreen(
        onLogSpendPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (ctx) => const LogSpendScreen()),
        ),
      ),
      const LogSpendScreen(),
      const WalletsScreen(),
      const WishlistScreen(),
      const TrendsReportsScreen(),
    ];

    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: screens),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        type: BottomNavigationBarType.fixed,
        onTap: (index) => setState(() => _currentIndex = index),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.today), label: 'Today'),
          BottomNavigationBarItem(icon: Icon(Icons.add_circle_outline), label: 'Log Spend'),
          BottomNavigationBarItem(icon: Icon(Icons.account_balance_wallet_outlined), label: 'Wallets'),
          BottomNavigationBarItem(icon: Icon(Icons.favorite_border), label: 'Wishlist'),
          BottomNavigationBarItem(icon: Icon(Icons.bar_chart), label: 'Reports'),
        ],
      ),
    );
  }
}
