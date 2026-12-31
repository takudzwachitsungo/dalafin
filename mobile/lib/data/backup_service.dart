import 'dart:convert';
import '../core/storage/app_database.dart';
import '../domain/loans.dart';
import '../domain/models.dart';
import '../domain/portfolio.dart';
import '../domain/quick_spend.dart';
import '../domain/recurring.dart';
import '../domain/rounds.dart';
import 'day_close_service.dart';
import 'settings_repository.dart';

class BackupFormatException implements Exception {
  BackupFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// JSON backup/restore of everything on the phone, and CSV export
/// (Design Decision 12).
class BackupService {
  BackupService(this._app, this._settings, this._closes);

  final AppDatabase _app;
  final SettingsRepository _settings;
  final DayCloseService _closes;

  static const format = 'dalafin-backup';
  static const version = 2;

  /// Insert order respects foreign keys; delete in reverse.
  static const tables = ['accounts', 'transactions', 'wishlist_items', 'day_closes', 'category_limits', 'reflections'];

  /// Recurring spends and add-on data. Always exported; a backup made before these existed leaves
  /// the phone's own add-on data as it is.
  static const optionalTables = ['recurring', 'share_lots', 'share_sales', 'dividends', 'typed_prices', 'rounds', 'round_events', 'quick_spends', 'loans', 'loan_payments'];

  Future<String> exportJson() async {
    final db = await _app.db;
    return jsonEncode({
      'format': format,
      'version': version,
      'exported_at': DateTime.now().toIso8601String(),
      'settings': _settings.load().toMap(),
      'tables': {for (final t in [...tables, ...optionalTables]) t: await db.query(t)},
    });
  }

  /// Replaces all data with the backup. Throws [BackupFormatException] and
  /// leaves existing data untouched if the file is not a valid backup.
  Future<void> restoreJson(String json) async {
    final (settings, data) = _validate(json);
    final db = await _app.db;
    try {
      await db.transaction((t) async {
        for (final table in tables.reversed) {
          await t.delete(table);
        }
        for (final table in tables) {
          for (final row in data[table]!) {
            await t.insert(table, row);
          }
        }
        for (final table in optionalTables) {
          final rows = data[table];
          if (rows == null) continue;
          await t.delete(table);
          for (final row in rows) {
            await t.insert(table, row);
          }
        }
      });
    } on BackupFormatException {
      rethrow;
    } catch (e) {
      throw BackupFormatException('This backup has data Dalafin cannot read ($e).');
    }
    await _settings.save(settings);
    final start = settings.startDate;
    if (start != null) await _closes.recomputeFrom(dayKey(start));
  }

  /// Parsing each row through its model catches wrong types (SQLite would
  /// accept them and the app would break after the data was replaced).
  static final Map<String, void Function(Map<String, Object?>)> _rowParsers = {
    'accounts': Account.fromMap,
    'transactions': Txn.fromMap,
    'wishlist_items': WishlistItem.fromMap,
    'day_closes': DayClose.fromMap,
    'category_limits': (r) {
      r['category'] as String;
      r['monthly_limit_cents'] as int;
    },
    'reflections': Reflection.fromMap,
    'recurring': RecurringRule.fromMap,
    'share_lots': ShareLot.fromMap,
    'share_sales': ShareSale.fromMap,
    'dividends': Dividend.fromMap,
    'typed_prices': TypedPrice.fromMap,
    'rounds': Round.fromMap,
    'round_events': RoundEvent.fromMap,
    'quick_spends': QuickSpend.fromMap,
    'loans': Loan.fromMap,
    'loan_payments': LoanPayment.fromMap,
  };

  (BudgetSettings, Map<String, List<Map<String, Object?>>>) _validate(String json) {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      throw BackupFormatException('This file is not a Dalafin backup.');
    }
    if (decoded is! Map<String, dynamic> || decoded['format'] != format) {
      throw BackupFormatException('This file is not a Dalafin backup.');
    }
    final v = decoded['version'];
    if (v is! int || v > version) {
      throw BackupFormatException('This backup is from a newer version of Dalafin. Update the app first.');
    }
    if (v < version) throw BackupFormatException('This backup version is no longer supported.');
    final rawSettings = decoded['settings'];
    final rawTables = decoded['tables'];
    if (rawSettings is! Map<String, dynamic> || rawTables is! Map<String, dynamic>) {
      throw BackupFormatException('This backup is incomplete.');
    }
    final data = <String, List<Map<String, Object?>>>{};
    for (final t in tables) {
      final rows = rawTables[t];
      if (rows is! List || rows.any((r) => r is! Map<String, dynamic>)) {
        throw BackupFormatException('This backup is incomplete (missing $t).');
      }
      data[t] = rows.cast<Map<String, dynamic>>();
      for (final row in data[t]!) {
        try {
          _rowParsers[t]!(row);
        } catch (_) {
          throw BackupFormatException('This backup has a damaged $t entry.');
        }
      }
    }
    for (final t in optionalTables) {
      final rows = rawTables[t];
      if (rows == null) continue;
      if (rows is! List || rows.any((r) => r is! Map<String, dynamic>)) {
        throw BackupFormatException('This backup has a damaged $t entry.');
      }
      data[t] = rows.cast<Map<String, dynamic>>();
      for (final row in data[t]!) {
        try {
          _rowParsers[t]!(row);
        } catch (_) {
          throw BackupFormatException('This backup has a damaged $t entry.');
        }
      }
    }
    try {
      return (BudgetSettings.fromMap(rawSettings), data);
    } catch (_) {
      throw BackupFormatException('This backup has unreadable settings.');
    }
  }

  Future<String> exportTransactionsCsv() async {
    final db = await _app.db;
    final accounts = await db.query('accounts');
    final names = {for (final r in accounts) r['id'] as String: r['name'] as String};
    // A wallet's USD and ZiG balances share its name, so each row says which one it is.
    final currencies = {for (final r in accounts) r['id'] as String: r['currency'] as String};
    final rows = (await db.query('transactions', orderBy: 'occurred_at')).map(Txn.fromMap);
    final buf = StringBuffer('date,type,wallet,to_wallet,category,currency,amount,fee,total,note\n');
    for (final t in rows) {
      buf.writeln([
        _csvDate(t.occurredAt),
        t.type.name,
        names[t.accountId] ?? '',
        names[t.toAccountId] ?? '',
        t.category ?? '',
        currencies[t.accountId] ?? '',
        _plain(t.amountCents),
        _plain(t.feeCents),
        _plain(t.totalCents),
        t.note ?? '',
      ].map(_csvField).join(','));
    }
    return buf.toString();
  }

  static String _csvDate(DateTime d) =>
      '${dayKey(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  static String _plain(int cents) =>
      '${cents < 0 ? '-' : ''}${cents.abs() ~/ 100}.${(cents.abs() % 100).toString().padLeft(2, '0')}';

  static String _csvField(String v) =>
      v.contains(RegExp(r'[",\n\r]')) ? '"${v.replaceAll('"', '""')}"' : v;
}
