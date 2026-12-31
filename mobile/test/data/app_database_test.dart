import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dalafin/core/storage/app_database.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/portfolio.dart';
import 'package:dalafin/domain/recurring.dart';
import '../helpers/test_db.dart';

void main() {
  test('creates_v2_tables', () async {
    final app = await openTestDb();
    final db = await app.db;
    final rows = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'");
    final names = rows.map((r) => r['name']).toSet();
    expect(names, containsAll(['accounts', 'transactions', 'wishlist_items', 'day_closes', 'category_limits', 'reflections']));
    final version = (await db.rawQuery('PRAGMA user_version')).first.values.first;
    expect(version, AppDatabase.schemaVersion);
    expect(await db.query('accounts'), isEmpty, reason: 'no seeded accounts');
    await app.close();
  });

  test('upgrades_v1_to_v2', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('dalafin_db');
    final path = p.join(dir.path, 'v1.db');
    final v1 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await db.execute('CREATE TABLE accounts (id TEXT PRIMARY KEY, name TEXT NOT NULL, current_balance REAL)');
            await db.execute('CREATE TABLE transactions (id TEXT PRIMARY KEY, amount REAL)');
            await db.execute('CREATE TABLE wishlist_items (id TEXT PRIMARY KEY)');
            await db.execute('CREATE TABLE recurring_expenses (id TEXT PRIMARY KEY)');
            await db.insert('accounts', {'id': 'acc_cash', 'name': 'USD Cash', 'current_balance': 50.0});
          },
        ));
    await v1.close();

    final app = AppDatabase(factory: databaseFactoryFfi, path: path);
    final db = await app.db;
    final version = (await db.rawQuery('PRAGMA user_version')).first.values.first;
    expect(version, AppDatabase.schemaVersion);
    final cols = (await db.rawQuery('PRAGMA table_info(accounts)')).map((c) => c['name']).toList();
    expect(cols, contains('opening_balance_cents'));
    expect(await db.query('accounts'), isEmpty);
    await app.close();
    await dir.delete(recursive: true);
  });

  test('upgrades_v2_to_v3_keeps_wishlist_and_adds_photo', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('dalafin_db');
    final path = p.join(dir.path, 'v2.db');
    final v2 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, _) async {
            await db.execute('CREATE TABLE accounts (id TEXT PRIMARY KEY, name TEXT NOT NULL, account_type TEXT NOT NULL, '
                "currency TEXT NOT NULL DEFAULT 'USD', opening_balance_cents INTEGER NOT NULL DEFAULT 0, "
                "tariff TEXT NOT NULL DEFAULT 'none', is_active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL)");
            await db.execute('CREATE TABLE wishlist_items (id TEXT PRIMARY KEY, name TEXT NOT NULL, price_cents INTEGER NOT NULL, '
                "cooldown_days INTEGER NOT NULL, added_at TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'waiting', resolved_at TEXT)");
            await db.insert('wishlist_items',
                {'id': 'w', 'name': 'Shoes', 'price_cents': 5000, 'cooldown_days': 14, 'added_at': '2026-11-01T00:00:00.000'});
          },
        ));
    await v2.close();

    final app = AppDatabase(factory: databaseFactoryFfi, path: path);
    final db = await app.db;
    final cols = (await db.rawQuery('PRAGMA table_info(wishlist_items)')).map((c) => c['name']).toList();
    expect(cols, contains('photo_path'));
    expect((await db.query('wishlist_items')).single['name'], 'Shoes');
    await app.close();
    await dir.delete(recursive: true);
  });

  test('upgrades_v3_to_v4_adds_recurring', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('dalafin_db');
    final path = p.join(dir.path, 'v3.db');
    final v3 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(version: 3, onCreate: (db, _) => db.execute('CREATE TABLE accounts (id TEXT PRIMARY KEY)')));
    await v3.close();
    final app = AppDatabase(factory: databaseFactoryFfi, path: path);
    final db = await app.db;
    final cols = (await db.rawQuery('PRAGMA table_info(recurring)')).map((c) => c['name']).toList();
    expect(cols, containsAll(['id', 'amount_cents', 'repeat', 'last_run_day', 'paused']));
    await app.close();
    await dir.delete(recursive: true);
  });

  test('upgrades_v4_to_v5_adds_kind', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('dalafin_db');
    final path = p.join(dir.path, 'v4.db');
    final v4 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 4,
            onCreate: (db, _) => db.execute(
                'CREATE TABLE transactions (id TEXT PRIMARY KEY, amount_cents INTEGER NOT NULL, fee_cents INTEGER NOT NULL)')));
    await v4.insert('transactions', {'id': 't', 'amount_cents': 100, 'fee_cents': 3});
    await v4.close();
    final app = AppDatabase(factory: databaseFactoryFfi, path: path);
    final db = await app.db;
    final cols = (await db.rawQuery('PRAGMA table_info(transactions)')).map((c) => c['name']).toList();
    expect(cols, contains('kind'));
    expect((await db.query('transactions')).single['fee_cents'], 3);
    await app.close();
    await dir.delete(recursive: true);
  });

  test('upgrades_v5_to_v6_adds_addon_tables', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('dalafin_db');
    final path = p.join(dir.path, 'v5.db');
    final v5 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 5,
            onCreate: (db, _) => db.execute('CREATE TABLE transactions (id TEXT PRIMARY KEY, kind TEXT)')));
    await v5.insert('transactions', {'id': 't', 'kind': 'send'});
    await v5.close();
    final app = AppDatabase(factory: databaseFactoryFfi, path: path);
    final db = await app.db;
    final names = (await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'")).map((r) => r['name']).toSet();
    expect(names, containsAll(['share_lots', 'share_sales', 'dividends', 'typed_prices', 'rounds', 'round_events']));
    expect((await db.query('transactions')).single['kind'], 'send');
    await app.close();
    await dir.delete(recursive: true);
  });

  test('upgrades_v6_to_v7_keeps_rows_and_adds_columns', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('dalafin_db');
    final path = p.join(dir.path, 'v6.db');
    final v6 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 6,
          onCreate: (db, _) async {
            await db.execute('CREATE TABLE accounts (id TEXT PRIMARY KEY, name TEXT NOT NULL, account_type TEXT NOT NULL, '
                "currency TEXT NOT NULL DEFAULT 'USD', opening_balance_cents INTEGER NOT NULL DEFAULT 0, "
                "tariff TEXT NOT NULL DEFAULT 'none', is_active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL)");
            await db.execute('CREATE TABLE transactions (id TEXT PRIMARY KEY, type TEXT NOT NULL, account_id TEXT NOT NULL, '
                'to_account_id TEXT, amount_cents INTEGER NOT NULL, fee_cents INTEGER NOT NULL DEFAULT 0, category TEXT, '
                'occurred_at TEXT NOT NULL, is_impulse INTEGER NOT NULL DEFAULT 0, note TEXT, emergency_reason TEXT, '
                'is_synced INTEGER NOT NULL DEFAULT 0, kind TEXT)');
            await db.execute('CREATE TABLE recurring (id TEXT PRIMARY KEY, amount_cents INTEGER NOT NULL, category TEXT NOT NULL, '
                'note TEXT, account_id TEXT NOT NULL, repeat TEXT NOT NULL, weekday INTEGER NOT NULL DEFAULT 1, '
                'month_day INTEGER NOT NULL DEFAULT 1, start_day TEXT NOT NULL, last_run_day TEXT, paused INTEGER NOT NULL DEFAULT 0)');
            await db.insert('accounts', {'id': 'eco', 'name': 'EcoCash', 'account_type': 'mobile_money', 'opening_balance_cents': 4000, 'created_at': '2026-11-01T00:00:00.000'});
            await db.insert('transactions', {'id': 't', 'type': 'expense', 'account_id': 'eco', 'amount_cents': 100, 'occurred_at': '2026-11-02T10:00:00.000'});
            await db.insert('recurring', {'id': 'r', 'amount_cents': 100, 'category': 'Transport', 'account_id': 'eco', 'repeat': 'daily', 'start_day': '2026-11-01T00:00:00.000'});
          },
        ));
    await v6.close();

    final app = AppDatabase(factory: databaseFactoryFfi, path: path);
    final db = await app.db;
    expect((await db.rawQuery('PRAGMA user_version')).first.values.first, AppDatabase.schemaVersion);
    final acc = Account.fromMap((await db.query('accounts')).single);
    expect(acc.walletId, isNull);
    expect(acc.openingBalanceCents, 4000);
    expect(Txn.fromMap((await db.query('transactions')).single).fixed, isFalse);
    final rule = RecurringRule.fromMap((await db.query('recurring')).single);
    expect(rule.type, RecurringType.expense);
    expect(rule.fixed, isFalse);
    expect(rule.planCents, 0);
    final names = (await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'")).map((r) => r['name']).toSet();
    expect(names, contains('quick_spends'));
    await app.close();
    await dir.delete(recursive: true);
  });

  test('upgrades_v7_to_v8_keeps_shares_and_adds_loans', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('dalafin_db');
    final path = p.join(dir.path, 'v7.db');
    final v7 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 7,
          onCreate: (db, _) async {
            for (final t in ['share_lots', 'share_sales']) {
              await db.execute('CREATE TABLE $t (id TEXT PRIMARY KEY, exchange TEXT NOT NULL, symbol TEXT NOT NULL, '
                  'date TEXT NOT NULL, shares INTEGER NOT NULL, price_cents INTEGER NOT NULL, fees_cents INTEGER NOT NULL DEFAULT 0)');
            }
            await db.execute('CREATE TABLE typed_prices (exchange TEXT NOT NULL, symbol TEXT NOT NULL, date TEXT NOT NULL, '
                'price_cents INTEGER NOT NULL, PRIMARY KEY (exchange, symbol))');
            await db.insert('share_lots', {'id': 'l', 'exchange': 'ZSE', 'symbol': 'DLTA', 'date': '2026-11-01', 'shares': 10, 'price_cents': 3113});
          },
        ));
    await v7.close();
    final app = AppDatabase(factory: databaseFactoryFfi, path: path);
    final db = await app.db;
    final lot = ShareLot.fromMap((await db.query('share_lots')).single);
    expect((lot.priceCents, lot.priceE4), (3113, 311300));
    for (final t in ['share_lots', 'share_sales', 'typed_prices']) {
      expect((await db.rawQuery('PRAGMA table_info($t)')).map((c) => c['name']), contains('price_e4'));
    }
    final names = (await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'")).map((r) => r['name']).toSet();
    expect(names, containsAll(['loans', 'loan_payments']));
    await app.close();
    await dir.delete(recursive: true);
  });
}
