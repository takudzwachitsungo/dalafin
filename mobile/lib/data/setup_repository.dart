import '../core/storage/app_database.dart';
import '../domain/models.dart';
import '../domain/quick_spend.dart';
import '../domain/recurring.dart';

/// What Get started creates, saved all together or not at all. Half a setup would make
/// second wallets when it's run again, and wallets can't be deleted.
class SetupRepository {
  SetupRepository(this._app);
  final AppDatabase _app;

  Future<void> save({
    required List<Account> accounts,
    required List<RecurringRule> rules,
    required List<QuickSpend> quickSpends,
  }) async {
    final db = await _app.db;
    await db.transaction((txn) async {
      for (final a in accounts) {
        await txn.insert('accounts', a.toMap());
      }
      for (final r in rules) {
        await txn.insert('recurring', r.toMap());
      }
      for (final q in quickSpends) {
        await txn.insert('quick_spends', q.toMap());
      }
    });
  }
}
