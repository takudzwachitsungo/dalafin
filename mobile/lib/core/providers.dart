import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/account_repository.dart';
import '../data/settings_repository.dart';
import '../data/transaction_repository.dart';
import '../data/wishlist_repository.dart';
import '../domain/models.dart';
import 'storage/app_database.dart';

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
final transactionRepositoryProvider = Provider((ref) => TransactionRepository(ref.watch(databaseProvider)));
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
}

final settingsProvider = StateNotifierProvider<SettingsNotifier, BudgetSettings>(
    (ref) => SettingsNotifier(ref.watch(settingsRepositoryProvider)));
