import 'package:sqflite/sqflite.dart';
import '../core/storage/app_database.dart';
import '../domain/recurring.dart';

class RecurringRepository {
  RecurringRepository(this._app);
  final AppDatabase _app;

  Future<List<RecurringRule>> list() async {
    final db = await _app.db;
    final rows = await db.query('recurring', orderBy: 'start_day, id');
    return rows.map(RecurringRule.fromMap).toList();
  }

  Future<RecurringRule?> byId(String id) async {
    final db = await _app.db;
    final rows = await db.query('recurring', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : RecurringRule.fromMap(rows.first);
  }

  Future<void> create(RecurringRule r) async {
    final db = await _app.db;
    await db.insert('recurring', r.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> save(RecurringRule r) => create(r);

  Future<void> delete(String id) async {
    final db = await _app.db;
    await db.delete('recurring', where: 'id = ?', whereArgs: [id]);
  }
}
