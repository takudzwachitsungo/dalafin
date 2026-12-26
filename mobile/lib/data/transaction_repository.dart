import 'package:sqflite/sqflite.dart';
import '../core/storage/app_database.dart';
import '../domain/models.dart';

class TransactionRepository {
  TransactionRepository(this._app);
  final AppDatabase _app;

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

  /// Sum of USD expense `amount + fee` on a local calendar day (`yyyy-MM-dd`).
  /// The budget is in USD; ZiG wallets are excluded until v2 adds a rate.
  Future<int> expenseSpentOn(String day) async {
    final start = DateTime.parse(day);
    final end = DateTime(start.year, start.month, start.day + 1);
    final db = await _app.db;
    final rows = await db.rawQuery(
      "SELECT COALESCE(SUM(t.amount_cents + t.fee_cents), 0) AS s FROM transactions t "
      "JOIN accounts a ON a.id = t.account_id "
      "WHERE t.type = 'expense' AND a.currency = 'USD' AND t.occurred_at >= ? AND t.occurred_at < ?",
      [start.toIso8601String(), end.toIso8601String()],
    );
    return rows.first['s'] as int;
  }

  /// Sum of USD expense `amount + fee` for `from <= t < to`.
  Future<int> expenseBetween(DateTime from, DateTime to) async {
    final db = await _app.db;
    final rows = await db.rawQuery(
      "SELECT COALESCE(SUM(t.amount_cents + t.fee_cents), 0) AS s FROM transactions t "
      "JOIN accounts a ON a.id = t.account_id "
      "WHERE t.type = 'expense' AND a.currency = 'USD' AND t.occurred_at >= ? AND t.occurred_at < ?",
      [from.toIso8601String(), to.toIso8601String()],
    );
    return rows.first['s'] as int;
  }

  /// USD expense totals (`amount + fee`) per category for `from <= t < to`.
  Future<Map<String, int>> expenseByCategory(DateTime from, DateTime to) async {
    final db = await _app.db;
    final rows = await db.rawQuery(
      "SELECT COALESCE(t.category, 'Other') AS c, SUM(t.amount_cents + t.fee_cents) AS s FROM transactions t "
      "JOIN accounts a ON a.id = t.account_id "
      "WHERE t.type = 'expense' AND a.currency = 'USD' AND t.occurred_at >= ? AND t.occurred_at < ? GROUP BY c",
      [from.toIso8601String(), to.toIso8601String()],
    );
    return {for (final r in rows) r['c'] as String: r['s'] as int};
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
