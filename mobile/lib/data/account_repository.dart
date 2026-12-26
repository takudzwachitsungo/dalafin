import '../core/storage/app_database.dart';
import '../domain/models.dart';

class AccountRepository {
  AccountRepository(this._app);
  final AppDatabase _app;

  /// Active wallets with balances computed from their transactions
  /// (Design Decision 2). Balances may be negative.
  Future<List<AccountWithBalance>> listWithBalances() async {
    final db = await _app.db;
    final rows = await db.rawQuery('''
      SELECT a.*,
        a.opening_balance_cents
        + COALESCE((SELECT SUM(t.amount_cents) FROM transactions t
                    WHERE t.type = 'income' AND t.account_id = a.id), 0)
        + COALESCE((SELECT SUM(t.amount_cents) FROM transactions t
                    WHERE t.type = 'transfer' AND t.to_account_id = a.id), 0)
        - COALESCE((SELECT SUM(t.amount_cents + t.fee_cents) FROM transactions t
                    WHERE t.type IN ('expense', 'transfer') AND t.account_id = a.id), 0)
        AS balance_cents
      FROM accounts a
      WHERE a.is_active = 1
      ORDER BY a.created_at, a.name
    ''');
    return [for (final r in rows) AccountWithBalance(Account.fromMap(r), r['balance_cents'] as int)];
  }

  Future<void> create(Account account) async {
    final db = await _app.db;
    await db.insert('accounts', account.toMap());
  }

  Future<void> update(Account account) async {
    final db = await _app.db;
    await db.update('accounts', account.toMap(), where: 'id = ?', whereArgs: [account.id]);
  }

  /// Hides a wallet; its transactions are kept so history stays intact.
  Future<void> archive(String id) async {
    final db = await _app.db;
    await db.update('accounts', {'is_active': 0}, where: 'id = ?', whereArgs: [id]);
  }
}
