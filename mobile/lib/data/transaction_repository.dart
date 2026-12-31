import 'package:sqflite/sqflite.dart';
import '../core/money/rates.dart';
import '../core/storage/app_database.dart';
import '../domain/models.dart';

class TransactionRepository {
  /// Without [rates], only USD spending counts (other currencies have no rate).
  TransactionRepository(this._app, {Rates rates = const Rates()}) : _rates = rates;
  final AppDatabase _app;
  final Rates _rates;

  /// Spending rows grouped by currency, as USD cents. Investment wallets and
  /// round contributions and loans never count as spending; currencies without a rate are left out.
  int _usdTotal(List<Map<String, Object?>> rows) {
    var total = 0;
    for (final r in rows) {
      total += _rates.toUsdCents(r['s'] as int, r['cur'] as String) ?? 0;
    }
    return total;
  }

  static const _expenseFilter =
      "WHERE t.type = 'expense' AND COALESCE(t.kind, '') NOT IN ('round', 'loan') AND a.account_type != 'investment' "
      "AND t.occurred_at >= ? AND t.occurred_at < ?";

  /// Daily spending: fixed bills are left out, since the plan already took them off.
  static const _spendFilter = '$_expenseFilter AND t.fixed = 0';

  Future<void> add(Txn txn) async {
    final db = await _app.db;
    await db.insert('transactions', txn.toMap());
  }

  Future<void> update(Txn txn) async {
    final db = await _app.db;
    await db.update('transactions', txn.toMap(), where: 'id = ?', whereArgs: [txn.id]);
  }

  Future<void> delete(String id) async {
    final db = await _app.db;
    await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
  }

  Future<Txn?> byId(String id) async {
    final db = await _app.db;
    final rows = await db.query('transactions', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Txn.fromMap(rows.first);
  }

  /// Transactions with `from <= occurredAt < to`, newest first.
  Future<List<Txn>> inRange(DateTime fromInclusive, DateTime toExclusive) async {
    final db = await _app.db;
    final rows = await db.query(
      'transactions',
      where: 'occurred_at >= ? AND occurred_at < ?',
      whereArgs: [fromInclusive.toIso8601String(), toExclusive.toIso8601String()],
      orderBy: 'occurred_at DESC',
    );
    return rows.map(Txn.fromMap).toList();
  }

  /// Expense `amount + fee` on a local calendar day (`yyyy-MM-dd`), in USD cents.
  Future<int> expenseSpentOn(String day) async {
    final start = DateTime.parse(day);
    return expenseBetween(start, DateTime(start.year, start.month, start.day + 1));
  }

  /// Expense `amount + fee` for `from <= t < to`, in USD cents.
  Future<int> expenseBetween(DateTime from, DateTime to) async {
    final db = await _app.db;
    final rows = await db.rawQuery(
      "SELECT a.currency AS cur, SUM(t.amount_cents + t.fee_cents) AS s FROM transactions t "
      "JOIN accounts a ON a.id = t.account_id $_spendFilter GROUP BY a.currency",
      [from.toIso8601String(), to.toIso8601String()],
    );
    return _usdTotal(rows);
  }

  /// Expense totals (`amount + fee`) per category for `from <= t < to`, in USD cents.
  /// Fixed bills count unless [bills] is false.
  Future<Map<String, int>> expenseByCategory(DateTime from, DateTime to, {bool bills = true}) async {
    final db = await _app.db;
    final rows = await db.rawQuery(
      "SELECT COALESCE(t.category, 'Other') AS c, a.currency AS cur, SUM(t.amount_cents + t.fee_cents) AS s "
      "FROM transactions t JOIN accounts a ON a.id = t.account_id "
      "${bills ? _expenseFilter : _spendFilter} GROUP BY c, a.currency",
      [from.toIso8601String(), to.toIso8601String()],
    );
    final out = <String, int>{};
    for (final r in rows) {
      final usd = _rates.toUsdCents(r['s'] as int, r['cur'] as String);
      if (usd != null) out[r['c'] as String] = (out[r['c'] as String] ?? 0) + usd;
    }
    return out;
  }

  /// Whether any expense was ever logged.
  Future<bool> hasAnyExpense() async {
    final db = await _app.db;
    return (await db.rawQuery("SELECT 1 FROM transactions WHERE type = 'expense' LIMIT 1")).isNotEmpty;
  }

  Future<Map<String, int>> getCategoryLimits() async {
    final db = await _app.db;
    final rows = await db.query('category_limits');
    return {for (final r in rows) r['category'] as String: r['monthly_limit_cents'] as int};
  }

  /// Sets a monthly limit; 0 or less removes it.
  Future<void> setCategoryLimit(String category, int monthlyLimitCents) async {
    final db = await _app.db;
    if (monthlyLimitCents <= 0) {
      await db.delete('category_limits', where: 'category = ?', whereArgs: [category]);
      return;
    }
    await db.insert('category_limits', {'category': category, 'monthly_limit_cents': monthlyLimitCents},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

/// Nightly reflections: at most one per day.
class ReflectionRepository {
  ReflectionRepository(this._app);
  final AppDatabase _app;

  Future<Reflection?> forDate(String day) async {
    final db = await _app.db;
    final rows = await db.query('reflections', where: 'date = ?', whereArgs: [day]);
    return rows.isEmpty ? null : Reflection.fromMap(rows.first);
  }

  /// Saves the day's reflection, updating it if one exists.
  Future<void> upsertForDate(Reflection r) async {
    final db = await _app.db;
    final existing = await forDate(r.date);
    if (existing == null) {
      await db.insert('reflections', r.toMap());
    } else {
      await db.update('reflections', {'mood': r.mood, 'note': r.note}, where: 'id = ?', whereArgs: [existing.id]);
    }
  }
}
