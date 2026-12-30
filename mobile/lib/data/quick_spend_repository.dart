import '../core/storage/app_database.dart';
import '../domain/quick_spend.dart';

/// One-tap spends, in the order they show.
class QuickSpendRepository {
  QuickSpendRepository(this._app);
  final AppDatabase _app;

  Future<List<QuickSpend>> list() async {
    final db = await _app.db;
    final rows = await db.query('quick_spends', orderBy: 'position, id');
    return rows.map(QuickSpend.fromMap).toList();
  }

  Future<void> create(QuickSpend q) async {
    final db = await _app.db;
    await db.insert('quick_spends', q.toMap());
  }

  Future<void> update(QuickSpend q) async {
    final db = await _app.db;
    await db.update('quick_spends', q.toMap(), where: 'id = ?', whereArgs: [q.id]);
  }

  Future<void> delete(String id) async {
    final db = await _app.db;
    await db.delete('quick_spends', where: 'id = ?', whereArgs: [id]);
  }
}
