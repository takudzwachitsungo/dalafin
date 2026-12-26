import 'package:sqflite/sqflite.dart';
import '../core/storage/app_database.dart';
import '../domain/budget_engine.dart';
import '../domain/models.dart';
import 'settings_repository.dart';
import 'transaction_repository.dart';

class TodayBudget {
  final int limitCents;
  final int rolloverCents;
  final int spentCents;
  final int streak;
  const TodayBudget({required this.limitCents, required this.rolloverCents, required this.spentCents, required this.streak});
  int get availableCents => limitCents + rolloverCents;
}

/// Closes finished days on the device (Design Decision 7) and keeps the
/// closes correct when past transactions change.
class DayCloseService {
  DayCloseService(this._app, this._txns, this._settings, {DateTime Function() clock = DateTime.now}) : _clock = clock;

  final AppDatabase _app;
  final TransactionRepository _txns;
  final SettingsRepository _settings;
  final DateTime Function() _clock;

  /// Closes every day from the day after the last close (or the start date)
  /// up to yesterday. Safe to call repeatedly; does nothing if the clock is
  /// earlier than the last close.
  Future<void> catchUp() async {
    final last = await _lastCloseDate();
    final from = last == null ? null : _nextDay(last);
    await _rebuild(from: from, deleteExisting: false);
  }

  /// Discards closes on or after [day] and closes them again.
  Future<void> recomputeFrom(String day) => _rebuild(from: day, deleteExisting: true);

  Future<TodayBudget> today() async {
    final settings = _settings.load();
    final now = _clock();
    final todayKey = dayKey(now);
    final db = await _app.db;
    final rows = await db.query('day_closes', where: 'date < ?', whereArgs: [todayKey], orderBy: 'date DESC');
    final closes = rows.map(DayClose.fromMap).toList();
    final yesterday = dayKey(DateTime(now.year, now.month, now.day - 1));
    final rollover = closes.isNotEmpty && closes.first.date == yesterday ? closes.first.rolloverOutCents : 0;
    return TodayBudget(
      limitCents: dailyLimitCents(settings, now),
      rolloverCents: rollover,
      spentCents: await _txns.expenseSpentOn(todayKey),
      streak: currentStreak(closes),
    );
  }

  /// The latest [count] closed days, newest first.
  Future<List<DayClose>> recentCloses(int count) async {
    final db = await _app.db;
    final rows = await db.query('day_closes', orderBy: 'date DESC', limit: count);
    return rows.map(DayClose.fromMap).toList();
  }

  Future<void> _rebuild({required String? from, required bool deleteExisting}) async {
    final settings = _settings.load();
    final start = settings.startDate;
    if (!settings.onboarded || start == null) return;

    final now = _clock();
    final todayKey = dayKey(now);
    var day = from == null || from.compareTo(dayKey(start)) < 0 ? dayKey(start) : from;

    final db = await _app.db;
    final prevRows = await db.query('day_closes', where: 'date < ?', whereArgs: [day], orderBy: 'date DESC', limit: 1);
    var rolloverIn = prevRows.isEmpty ? 0 : DayClose.fromMap(prevRows.first).rolloverOutCents;

    // A day already closed keeps the limit it was closed with; only days
    // closing for the first time use the current settings.
    final keptLimits = {
      for (final r in await db.query('day_closes', columns: ['date', 'limit_cents'], where: 'date >= ?', whereArgs: [day]))
        r['date'] as String: r['limit_cents'] as int,
    };

    // Compute outside the write transaction (sqflite transactions must not
    // be interleaved with queries on the outer database handle).
    final newCloses = <DayClose>[];
    while (day.compareTo(todayKey) < 0) {
      final close = closeDay(
        date: day,
        limitCents: keptLimits[day] ?? dailyLimitCents(settings, DateTime.parse(day)),
        spentCents: await _txns.expenseSpentOn(day),
        rolloverInCents: rolloverIn,
      );
      newCloses.add(close);
      rolloverIn = close.rolloverOutCents;
      day = _nextDay(day);
    }
    if (newCloses.isEmpty && !deleteExisting) return;

    final firstDay = from ?? dayKey(start);
    await db.transaction((t) async {
      if (deleteExisting) await t.delete('day_closes', where: 'date >= ?', whereArgs: [firstDay]);
      for (final c in newCloses) {
        await t.insert('day_closes', c.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<String?> _lastCloseDate() async {
    final db = await _app.db;
    final rows = await db.rawQuery('SELECT MAX(date) AS d FROM day_closes');
    return rows.first['d'] as String?;
  }

  static String _nextDay(String day) {
    final d = DateTime.parse(day);
    return dayKey(DateTime(d.year, d.month, d.day + 1));
  }
}
