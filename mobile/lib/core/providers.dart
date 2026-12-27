import 'dart:math' as math;
import '../domain/month_spend.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/account_repository.dart';
import '../data/backup_service.dart';
import '../data/day_close_service.dart';
import '../data/settings_repository.dart';
import '../data/transaction_repository.dart';
import '../data/wishlist_repository.dart';
import '../domain/models.dart';
import 'money/rates.dart';
import 'storage/app_database.dart';
import 'ui/tokens.dart';

/// Overridden in main() (and in tests) with a real database.
final databaseProvider = Provider<AppDatabase>((ref) => throw UnimplementedError('databaseProvider not overridden'));

/// Overridden in main() after SharedPreferences.getInstance().
final sharedPrefsProvider =
    Provider<SharedPreferences>((ref) => throw UnimplementedError('sharedPrefsProvider not overridden'));

/// Injectable clock so day logic can be tested.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Bumped after every write; read providers watch it so all screens refresh.
final dataVersionProvider = StateProvider<int>((ref) => 0);

final accountRepositoryProvider = Provider((ref) => AccountRepository(ref.watch(databaseProvider)));
/// Rebuilt when exchange rates change, so every total re-converts.
final transactionRepositoryProvider =
    Provider((ref) => TransactionRepository(ref.watch(databaseProvider), rates: ref.watch(ratesProvider)));
final reflectionRepositoryProvider = Provider((ref) => ReflectionRepository(ref.watch(databaseProvider)));
final wishlistRepositoryProvider = Provider((ref) => WishlistRepository(ref.watch(databaseProvider)));
final settingsRepositoryProvider = Provider((ref) => SettingsRepository(ref.watch(sharedPrefsProvider)));

final accountsProvider = FutureProvider<List<AccountWithBalance>>((ref) {
  ref.watch(dataVersionProvider);
  return ref.watch(accountRepositoryProvider).listWithBalances();
});

final wishlistProvider = FutureProvider<List<WishlistItem>>((ref) {
  ref.watch(dataVersionProvider);
  return ref.watch(wishlistRepositoryProvider).list();
});

class SettingsNotifier extends StateNotifier<BudgetSettings> {
  SettingsNotifier(this._repo) : super(_repo.load());
  final SettingsRepository _repo;

  Future<void> save(BudgetSettings settings) async {
    await _repo.save(settings);
    state = settings;
  }

  /// Re-reads settings after something else wrote them (e.g. a restore).
  void reload() => state = _repo.load();
}

final settingsProvider = StateNotifierProvider<SettingsNotifier, BudgetSettings>(
    (ref) => SettingsNotifier(ref.watch(settingsRepositoryProvider)));

final dayCloseServiceProvider = Provider((ref) => DayCloseService(
      ref.watch(databaseProvider),
      ref.watch(transactionRepositoryProvider),
      ref.watch(settingsRepositoryProvider),
      clock: ref.watch(clockProvider),
    ));

/// Today's limit, rollover, spend and streak. Closes missed days first.
final todayBudgetProvider = FutureProvider<TodayBudget>((ref) async {
  ref.watch(dataVersionProvider);
  ref.watch(settingsProvider);
  final service = ref.watch(dayCloseServiceProvider);
  await service.catchUp();
  return service.today();
});

/// Day of the month the budget month starts (payday), 1–28. Prefs `payday`.
class PaydayNotifier extends StateNotifier<int> {
  PaydayNotifier(this._prefs) : super((_prefs.getInt('payday') ?? 1).clamp(1, 28));
  final SharedPreferences _prefs;

  Future<void> set(int day) async {
    state = day.clamp(1, 28);
    await _prefs.setInt('payday', state);
  }
}

final paydayProvider = StateNotifierProvider<PaydayNotifier, int>((ref) => PaydayNotifier(ref.watch(sharedPrefsProvider)));

/// This month's spending, last month's up to the same day, and the monthly plan.
final monthSpendProvider = FutureProvider<MonthSpend>((ref) async {
  ref.watch(dataVersionProvider);
  final s = ref.watch(settingsProvider);
  final now = ref.watch(clockProvider)();
  final repo = ref.watch(transactionRepositoryProvider);
  final payday = ref.watch(paydayProvider);
  final month = monthWindow(now, payday: payday);
  final last = lastMonthToDate(now, payday: payday);
  final today = DateTime(now.year, now.month, now.day);
  return MonthSpend(
    spentCents: await repo.expenseBetween(month.from, month.to),
    lastMonthToDateCents: await repo.expenseBetween(last.from, last.to),
    todayCents: await repo.expenseBetween(today, today.add(const Duration(days: 1))),
    lastWeekCents: await repo.expenseBetween(today.subtract(const Duration(days: 7)), today),
    budgetCents: math.max(0, s.monthlyIncomeCents - s.fixedExpensesCents - s.savingsTargetCents),
  );
});

/// Which side of the Home card shows: 'today' (default) or 'month'. Prefs `hero_view`.
class HeroViewNotifier extends StateNotifier<String> {
  HeroViewNotifier(this._prefs) : super(_prefs.getString('hero_view') == 'month' ? 'month' : 'today');
  final SharedPreferences _prefs;

  Future<void> set(String view) async {
    state = view;
    await _prefs.setString('hero_view', view);
  }

  Future<void> flip() => set(state == 'today' ? 'month' : 'today');
}

final heroViewProvider =
    StateNotifierProvider<HeroViewNotifier, String>((ref) => HeroViewNotifier(ref.watch(sharedPrefsProvider)));

/// Transaction writes that keep day closes correct and refresh every screen.
class TransactionActions {
  TransactionActions(this._ref);
  final Ref _ref;

  TransactionRepository get _repo => _ref.read(transactionRepositoryProvider);

  Future<void> add(Txn txn) async {
    await _repo.add(txn);
    await _afterWrite([txn.occurredAt]);
  }

  /// Several at once (recurring catch-up): one refresh at the end.
  Future<void> addAll(List<Txn> txns) async {
    if (txns.isEmpty) return;
    for (final t in txns) {
      await _repo.add(t);
    }
    await _afterWrite(txns.map((t) => t.occurredAt).toList());
  }

  Future<void> deleteAll(List<String> ids) async {
    final touched = <DateTime>[];
    for (final id in ids) {
      final old = await _repo.byId(id);
      if (old != null) touched.add(old.occurredAt);
      await _repo.delete(id);
    }
    await _afterWrite(touched);
  }

  Future<void> update(Txn txn) async {
    final old = await _repo.byId(txn.id);
    await _repo.update(txn);
    await _afterWrite([txn.occurredAt, if (old != null) old.occurredAt]);
  }

  Future<void> delete(String id) async {
    final old = await _repo.byId(id);
    await _repo.delete(id);
    await _afterWrite([if (old != null) old.occurredAt]);
  }

  Future<void> _afterWrite(List<DateTime> touched) async {
    final today = dayKey(_ref.read(clockProvider)());
    final past = touched.map(dayKey).where((d) => d.compareTo(today) < 0).toList()..sort();
    if (past.isNotEmpty) await _ref.read(dayCloseServiceProvider).recomputeFrom(past.first);
    _ref.read(dataVersionProvider.notifier).state++;
  }
}

final transactionActionsProvider = Provider((ref) => TransactionActions(ref));

final backupServiceProvider = Provider((ref) => BackupService(
      ref.watch(databaseProvider),
      ref.watch(settingsRepositoryProvider),
      ref.watch(dayCloseServiceProvider),
    ));

/// Light or dark look; light unless the user picked dark in Settings.
class ThemeChoiceNotifier extends StateNotifier<bool> {
  ThemeChoiceNotifier(this._prefs) : super(_prefs.getString(_key) == 'dark') {
    _apply(state);
  }
  final SharedPreferences _prefs;
  static const _key = 'theme_mode';

  Future<void> setDark(bool dark) async {
    _apply(dark);
    state = dark;
    await _prefs.setString(_key, dark ? 'dark' : 'light');
  }

  static void _apply(bool dark) => DT.palette = dark ? DTPalette.dark : DTPalette.light;
}

/// true = dark theme.
final darkThemeProvider = StateNotifierProvider<ThemeChoiceNotifier, bool>(
    (ref) => ThemeChoiceNotifier(ref.watch(sharedPrefsProvider)));

/// The user's first name for the Home greeting; empty until they set it in Profile.
class UserNameNotifier extends StateNotifier<String> {
  UserNameNotifier(this._prefs) : super(_prefs.getString(_key) ?? '');
  final SharedPreferences _prefs;
  static const _key = 'user_name';

  Future<void> set(String name) async {
    state = name.trim();
    await _prefs.setString(_key, state);
  }
}

final userNameProvider =
    StateNotifierProvider<UserNameNotifier, String>((ref) => UserNameNotifier(ref.watch(sharedPrefsProvider)));

