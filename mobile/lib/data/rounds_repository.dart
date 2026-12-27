import 'package:sqflite/sqflite.dart';
import '../core/storage/app_database.dart';
import '../domain/rounds.dart';

class RoundsRepository {
  RoundsRepository(this._app);
  final AppDatabase _app;

  Future<List<Round>> list() async =>
      (await (await _app.db).query('rounds', orderBy: 'start_date, id')).map(Round.fromMap).toList();

  Future<void> save(Round r) async =>
      (await _app.db).insert('rounds', r.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  /// Deletes the round and its events. Wallet transactions it logged stay.
  Future<void> delete(String id) async {
    final db = await _app.db;
    await db.transaction((t) async {
      await t.delete('round_events', where: 'round_id = ?', whereArgs: [id]);
      await t.delete('rounds', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<List<RoundEvent>> events(String roundId) async => (await (await _app.db)
          .query('round_events', where: 'round_id = ?', whereArgs: [roundId], orderBy: 'period_index, rowid'))
      .map(RoundEvent.fromMap)
      .toList();

  Future<void> addEvent(RoundEvent e) async =>
      (await _app.db).insert('round_events', e.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> deleteEvent(String id) async =>
      (await _app.db).delete('round_events', where: 'id = ?', whereArgs: [id]);
}
