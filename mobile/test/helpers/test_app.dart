import 'package:dalafin/features/portfolio/prices.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/core/providers.dart';
import 'package:dalafin/core/storage/app_database.dart';
import 'package:dalafin/core/ui/tokens.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/main.dart';
import 'package:dalafin/core/auth/auth.dart';
import 'package:dalafin/core/sync/sync.dart';
import 'package:dalafin/core/media/photo_picker.dart';
import 'package:dalafin/core/money/rates.dart';
import 'dart:convert';
import 'dart:io';
import 'package:dalafin/core/bills/bill_catalog.dart';
import 'package:dalafin/core/fees/fee_engine.dart';
import 'package:dalafin/core/fees/fee_rules_provider.dart';
import 'package:dalafin/core/ui/blob_avatar.dart';
import 'package:dalafin/core/notifications/reminders.dart';
import 'package:dalafin/core/security/app_lock.dart';
import 'fake_auth.dart';
import 'test_db.dart';

/// Everything a widget test needs: an in-memory DB, mock prefs and a clock.
class TestHarness {
  TestHarness(this.db, this.prefs, this.now);
  final AppDatabase db;
  final SharedPreferences prefs;
  DateTime now;

  /// Answers sign in / sign up; set `auth.error` to make them fail.
  final FakeAuthApi auth = FakeAuthApi();

  /// The account's copy of the data, for sync.
  final FakeSnapshotApi remote = FakeSnapshotApi();

  /// The secure store; holds a session when the harness starts signed in.
  late final MemoryTokenStore tokens = MemoryTokenStore(signedIn ? const AuthTokens('test-token', 'test-refresh') : null);
  bool signedIn = true;

  /// Returns [FakePhotoPicker.nextPath] instead of opening the camera or gallery.
  final FakePhotoPicker photos = FakePhotoPicker();

  /// Exchange rates the app "fetches"; empty unless a test fills it.
  final FakeRatesApi rates = FakeRatesApi();

  /// The server's fee table never changes in tests unless set.
  final FakeTariffsApi tariffs = FakeTariffsApi();

  /// The server's bill catalog never changes in tests unless set.
  final FakeBillsApi bills = FakeBillsApi();

  /// Share prices the server would give; empty board by default.
  final FakePricesApi prices = FakePricesApi();

  /// Records reminders instead of scheduling notifications.
  final FakeReminders reminders = FakeReminders();

  /// Fingerprint check that always passes unless told otherwise.
  final FakeBiometrics biometrics = FakeBiometrics();

  List<Override> get overrides => [
        authApiProvider.overrideWithValue(auth),
        tokenStoreProvider.overrideWithValue(tokens),
        initialTokensProvider.overrideWithValue(tokens.tokens),
        snapshotApiProvider.overrideWithValue(remote),
        autoSyncProvider.overrideWithValue(false),
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        clockProvider.overrideWithValue(() => now),
        appThemeProvider.overrideWithValue(ThemeData.dark()),
        photoPickerProvider.overrideWithValue(photos),
        ratesApiProvider.overrideWithValue(rates),
        tariffsApiProvider.overrideWithValue(tariffs),
        pricesApiProvider.overrideWithValue(prices),
        bundledFeeRulesProvider.overrideWithValue(testFeeRules),
        billsApiProvider.overrideWithValue(bills),
        bundledBillCatalogProvider.overrideWithValue(testBillCatalog),
        reminderSchedulerProvider.overrideWithValue(reminders),
        biometricsProvider.overrideWithValue(biometrics),
      ];

  /// sqflite keeps one shared in-memory database per path, and closing it
  /// inside a widget test never completes, so each harness wipes it instead.
  /// Starts signed in (as most screens assume) unless [signedIn] is false.
  static Future<TestHarness> create(WidgetTester tester,
      {DateTime? now, BudgetSettings? settings, bool signedIn = true}) async {
    SharedPreferences.setMockInitialValues(signedIn ? {'auth_email': 'tk@example.com'} : <String, Object>{});
    DT.palette = DTPalette.light; // each test starts on the default theme
    BlobAvatar.animate = false; // idle motion never settles
    final prefs = await SharedPreferences.getInstance();
    final db = await openTestDb();
    final raw = await db.db;
    for (final t in ['share_lots', 'share_sales', 'dividends', 'typed_prices', 'rounds', 'round_events', 'recurring', 'quick_spends', 'loans', 'loan_payments', 'transactions', 'day_closes', 'wishlist_items', 'category_limits', 'reflections', 'accounts']) {
      await raw.delete(t);
    }
    final h = TestHarness(db, prefs, now ?? DateTime(2026, 11, 10, 12))..signedIn = signedIn;
    if (settings != null) {
      await ProviderContainer(overrides: h.overrides).read(settingsProvider.notifier).save(settings);
    }
    return h;
  }

  /// Saves [onboardedSettings] for screens that need an onboarded user.
  Future<void> prefsSave(WidgetTester tester) =>
      ProviderContainer(overrides: overrides).read(settingsProvider.notifier).save(onboardedSettings());

  /// Settings of an onboarded user starting on the harness's date.
  BudgetSettings onboardedSettings({int income = 60000, int fixed = 15000}) => BudgetSettings(
      monthlyIncomeCents: income,
      fixedExpensesCents: fixed,
      onboarded: true,
      startDate: DateTime(now.year, now.month, now.day));

  Future<void> pumpApp(WidgetTester tester, {Size size = const Size(720, 1600)}) async {
    tester.view.physicalSize = size * 1.5;
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(overrides: overrides, child: const DalafinApp()));
    await tester.pumpAndSettle();
  }

  /// Pumps a single screen (not the whole app) with the harness overrides.
  Future<void> pumpScreen(WidgetTester tester, Widget screen, {Size size = const Size(720, 1600)}) async {
    tester.view.physicalSize = size * 1.5;
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: overrides,
      child: MaterialApp(theme: ThemeData.dark(), home: screen),
    ));
    await tester.pumpAndSettle();
  }
}

/// Photo picker for tests: records the source asked for and returns [nextPath].
class FakePhotoPicker implements PhotoPicker {
  String? nextPath;
  final asked = <PhotoSource>[];

  @override
  Future<String?> pick(PhotoSource source) async {
    asked.add(source);
    return nextPath;
  }
}

/// Rates service for tests: answers [perUsd], or throws when [offline].
class FakeRatesApi implements RatesApi {
  Map<String, double> perUsd = {};
  bool offline = false;
  int calls = 0;

  @override
  Future<Map<String, double>> latestPerUsd() async {
    calls++;
    if (offline) throw Exception('offline');
    return perUsd;
  }
}

/// Reminder scheduler for tests: keeps a log like `daily 19:30` / `cancel`.
/// Only the daily spend reminder (id 1) is logged; the reflection (id 2) goes to [reflection].
class FakeReminders implements ReminderScheduler {
  final log = <String>[];
  final reflection = <String>[];

  /// One-off reminders that are still scheduled: (id, when, text).
  final once = <(int, DateTime, String)>[];

  @override
  Future<void> scheduleOnce(int id, DateTime at, {required String title, required String body}) async {
    once.removeWhere((o) => o.$1 == id);
    once.add((id, at, '$title $body'));
  }

  @override
  Future<void> scheduleDaily(int id, int hour, int minute, {required String title, required String body}) async {
    final entry = 'daily ${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
    (id == dailyReminderId ? log : reflection).add(entry);
  }

  @override
  Future<void> cancel(int id) async {
    if (id == dailyReminderId || id == reflectionReminderId) {
      (id == dailyReminderId ? log : reflection).add('cancel');
    } else {
      once.removeWhere((o) => o.$1 == id);
    }
  }
}

class FakeBiometrics implements Biometrics {
  bool isAvailable = true;
  bool succeed = true;
  int asked = 0;

  @override
  Future<bool> available() async => isAvailable;

  @override
  Future<bool> authenticate(String reason) async {
    asked++;
    return succeed;
  }
}

/// The bundled fee table, read from disk (tests run from the package root).
final FeeRules testFeeRules =
    FeeRules.fromJson(jsonDecode(File('assets/fees/tariffs.json').readAsStringSync()) as Map<String, dynamic>);

/// The bundled bill catalog, read from disk.
final BillCatalog testBillCatalog =
    BillCatalog.fromJson(jsonDecode(File('assets/bills/catalog.json').readAsStringSync()) as Map<String, dynamic>);

class FakeBillsApi implements BillsApi {
  int calls = 0;

  @override
  Future<BillsResponse> fetch(String? etag) async {
    calls++;
    return const BillsResponse(304, null, null);
  }
}

class FakePricesApi implements PricesApi {
  Map<String, dynamic> board = {'fetched_at': null, 'boards': <String, dynamic>{}, 'prices': <dynamic>[]};
  List<(DateTime, int)> historyRows = const [];
  int calls = 0;

  @override
  Future<Map<String, dynamic>> latest(String accessToken) async {
    calls++;
    return board;
  }

  @override
  Future<List<(DateTime, int)>> history(String accessToken, String exchange, String symbol, {int days = 365}) async =>
      historyRows;
}

class FakeTariffsApi implements TariffsApi {
  int calls = 0;

  @override
  Future<TariffsResponse> fetch(String? etag) async {
    calls++;
    return const TariffsResponse(304, null, null);
  }
}
