import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'core/auth/auth.dart';
import 'core/bills/bill_catalog.dart';
import 'core/constants/app_theme.dart';
import 'core/notifications/notification_service.dart';
import 'core/money/rates.dart';
import 'core/fees/fee_rules_provider.dart';
import 'core/security/app_lock.dart';
import 'core/money/money.dart';
import 'features/addons/addons.dart';
import 'features/loans/loans.dart';
import 'features/recurring/recurring.dart';
import 'features/rounds/rounds.dart';
import 'features/settings/preferences.dart';
import 'core/providers.dart';
import 'core/storage/app_database.dart';
import 'core/sync/sync.dart';
import 'core/ui/kit.dart';
import 'domain/recurring.dart';
import 'features/auth/auth_screens.dart';
import 'features/dashboard/presentation/screens/today_dashboard_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/wishlist/presentation/screens/wishlist_screen.dart';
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
  final feeRules = await loadBundledFeeRules();
  final billCatalog = await loadBundledBillCatalog();
  final tokenStore = SecureTokenStore();
  AuthTokens? tokens;
  try {
    tokens = await loadTokens(tokenStore, prefs);
  } catch (_) {
    tokens = null; // keystore unreadable (e.g. after a restore to a new phone): sign in again
  }
  runApp(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      bundledFeeRulesProvider.overrideWithValue(feeRules),
      bundledBillCatalogProvider.overrideWithValue(billCatalog),
      tokenStoreProvider.overrideWithValue(tokenStore),
      initialTokensProvider.overrideWithValue(tokens),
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
    final signedIn = ref.watch(authProvider.select((a) => a.signedIn));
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
      home: !signedIn
          ? const WelcomeScreen()
          : (onboarded ? const AppLockGate(child: MainNavigationWrapper()) : const OnboardingScreen()),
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
    // Start syncing: pushes this phone's data after changes while signed in.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(autoSyncProvider)) ref.read(syncProvider.notifier).push();
      if (mounted) ref.read(ratesProvider.notifier).refreshIfStale();
      if (mounted) ref.read(feeRulesProvider.notifier).refreshIfStale();
      if (mounted) ref.read(billCatalogProvider.notifier).refreshIfStale();
      if (mounted) ref.read(reflectionReminderProvider.notifier).apply();
      if (mounted && ref.read(addonsProvider).rounds) ref.read(roundActionsProvider).syncReminders();
      if (mounted) ref.read(loanActionsProvider).syncReminders();
      _logRecurring();
    });
  }

  /// Logs recurring spends, bills and income that came due, and says so with an Undo.
  Future<void> _logRecurring() async {
    if (!mounted) return;
    final run = await ref.read(recurringRunnerProvider).run();
    if (!mounted || run.isEmpty) return;
    final String message;
    if (run.logged.length == 1) {
      final l = run.logged.single;
      final times = l.ids.length > 1 ? ' ×${l.ids.length}' : '';
      final verb = l.rule.type == RecurringType.income ? 'Added' : 'Logged';
      message = '$verb ${l.rule.title} ${formatMoney(l.rule.amountCents, l.currency)}$times';
    } else {
      final spends = run.logged.every((l) => l.rule.type == RecurringType.expense);
      message = 'Logged ${run.allIds.length} recurring ${spends ? 'spends' : 'items'}';
    }
    showToast(context, message,
        kind: ToastKind.success,
        actionLabel: 'Undo',
        duration: const Duration(seconds: 6),
        onAction: () => ref.read(transactionActionsProvider).deleteAll(run.allIds));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-read everything on resume so missed days get closed (Task 5).
    if (state == AppLifecycleState.resumed) {
      ref.read(dataVersionProvider.notifier).state++;
      _logRecurring();
    }
  }

  void _openLogSpend() => Navigator.of(context).push(
        MaterialPageRoute(fullscreenDialog: true, builder: (_) => const LogSpendScreen()),
      );

  static const _items = [
    PillNavItem(Iconsax.home_2_copy, 'Home'),
    PillNavItem(Iconsax.chart_21_copy, 'Budget'),
    PillNavItem(Iconsax.heart_copy, 'Wishlist'),
    PillNavItem(Iconsax.wallet_2_copy, 'Wallets'),
    PillNavItem(Iconsax.user_copy, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    final screens = [
      TodayDashboardScreen(
        onLogSpendPressed: _openLogSpend,
        onSwitchTab: (i) => setState(() => _currentIndex = i),
      ),
      TrendsReportsScreen(onAdd: _openLogSpend),
      const WishlistScreen(),
      const WalletsScreen(),
      const SettingsScreen(),
    ];
    return Scaffold(
      backgroundColor: DT.bg,
      body: IndexedStack(index: _currentIndex, children: screens),
      bottomNavigationBar: PillNav(
        index: _currentIndex,
        items: _items,
        onTap: (i) => setState(() => _currentIndex = i),
      ),
    );
  }
}
