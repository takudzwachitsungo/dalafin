import 'package:sqflite/sqflite.dart';

/// Local SQLite database. Money columns are integer cents.
///
/// The factory and path are injected so tests can use sqflite_common_ffi
/// with an in-memory database.
class AppDatabase {
  AppDatabase({required DatabaseFactory factory, required String path})
      : _factory = factory,
        _path = path;

  static const int schemaVersion = 8;

  final DatabaseFactory _factory;
  final String _path;
  Future<Database>? _db;

  Future<Database> get db => _db ??= _open();

  Future<void> close() async {
    final pending = _db;
    _db = null;
    if (pending != null) await (await pending).close();
  }

  Future<Database> _open() => _factory.openDatabase(
        _path,
        options: OpenDatabaseOptions(
          version: schemaVersion,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
          onCreate: (db, _) async {
            await _createV2(db);
            await _upgradeTo3(db);
            await _upgradeTo4(db);
            await _upgradeTo5(db);
            await _upgradeTo6(db);
            await _upgradeTo7(db);
            await _upgradeTo8(db);
          },
          onUpgrade: _onUpgrade,
        ),
      );

  static Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // Pre-release reset: v1 held only demo data (Design Decision 4).
      for (final t in ['transactions', 'recurring_expenses', 'wishlist_items', 'accounts']) {
        await db.execute('DROP TABLE IF EXISTS $t');
      }
      await _createV2(db);
    }
    if (oldVersion < 3) await _upgradeTo3(db);
    if (oldVersion < 4) await _upgradeTo4(db);
    if (oldVersion < 5) await _upgradeTo5(db);
    if (oldVersion < 6) await _upgradeTo6(db);
    if (oldVersion < 7) await _upgradeTo7(db);
    if (oldVersion < 8) await _upgradeTo8(db);
    // Future versions: add additive migrations here, guarded by oldVersion.
  }

  /// v3: wishlist items can carry a photo (a file in the app's folder).
  static Future<void> _upgradeTo3(Database db) => db.execute('ALTER TABLE wishlist_items ADD COLUMN photo_path TEXT');

  /// v4: spending that repeats and logs itself.
  static Future<void> _upgradeTo4(Database db) => db.execute('''
      CREATE TABLE IF NOT EXISTS recurring (
        id TEXT PRIMARY KEY,
        amount_cents INTEGER NOT NULL,
        category TEXT NOT NULL,
        note TEXT,
        account_id TEXT NOT NULL,
        repeat TEXT NOT NULL,
        weekday INTEGER NOT NULL DEFAULT 1,
        month_day INTEGER NOT NULL DEFAULT 1,
        start_day TEXT NOT NULL,
        last_run_day TEXT,
        paused INTEGER NOT NULL DEFAULT 0
      )''');

  /// v5: how each spend was paid, for fees by kind.
  static Future<void> _upgradeTo5(Database db) async {
    final cols = (await db.rawQuery('PRAGMA table_info(transactions)')).map((c) => c['name']).toList();
    if (cols.isEmpty || cols.contains('kind')) return; // no table yet, or already there
    await db.execute('ALTER TABLE transactions ADD COLUMN kind TEXT');
  }

  /// v6: optional add-ons: ZSE/VFEX shares and rounds.
  static Future<void> _upgradeTo6(Database db) async {
    final batch = db.batch()
      ..execute('''
        CREATE TABLE IF NOT EXISTS share_lots (
          id TEXT PRIMARY KEY, exchange TEXT NOT NULL, symbol TEXT NOT NULL, date TEXT NOT NULL,
          shares INTEGER NOT NULL, price_cents INTEGER NOT NULL, fees_cents INTEGER NOT NULL DEFAULT 0)''')
      ..execute('''
        CREATE TABLE IF NOT EXISTS share_sales (
          id TEXT PRIMARY KEY, exchange TEXT NOT NULL, symbol TEXT NOT NULL, date TEXT NOT NULL,
          shares INTEGER NOT NULL, price_cents INTEGER NOT NULL, fees_cents INTEGER NOT NULL DEFAULT 0)''')
      ..execute('''
        CREATE TABLE IF NOT EXISTS dividends (
          id TEXT PRIMARY KEY, exchange TEXT NOT NULL, symbol TEXT NOT NULL, date TEXT NOT NULL,
          amount_cents INTEGER NOT NULL)''')
      ..execute('''
        CREATE TABLE IF NOT EXISTS typed_prices (
          exchange TEXT NOT NULL, symbol TEXT NOT NULL, date TEXT NOT NULL, price_cents INTEGER NOT NULL,
          PRIMARY KEY (exchange, symbol))''')
      ..execute('''
        CREATE TABLE IF NOT EXISTS rounds (
          id TEXT PRIMARY KEY, name TEXT NOT NULL, members_json TEXT NOT NULL, my_index INTEGER NOT NULL,
          contribution_cents INTEGER NOT NULL, currency TEXT NOT NULL, frequency TEXT NOT NULL,
          start_date TEXT NOT NULL, keep_going INTEGER NOT NULL DEFAULT 0)''')
      ..execute('''
        CREATE TABLE IF NOT EXISTS round_events (
          id TEXT PRIMARY KEY, round_id TEXT NOT NULL, period_index INTEGER NOT NULL, type TEXT NOT NULL,
          member_index INTEGER NOT NULL, amount_cents INTEGER NOT NULL, date TEXT NOT NULL, txn_id TEXT)''');
    await batch.commit(noResult: true);
  }

  /// v7: wallets with two balances (rows sharing wallet_id), recurring income and fixed bills, quick spends.
  static Future<void> _upgradeTo7(Database db) async {
    Future<void> add(String table, String column, String type) => _addColumn(db, table, column, type);

    await add('accounts', 'wallet_id', 'TEXT');
    await add('recurring', 'type', "TEXT NOT NULL DEFAULT 'expense'");
    await add('recurring', 'fixed', 'INTEGER NOT NULL DEFAULT 0');
    await add('recurring', 'plan_cents', 'INTEGER NOT NULL DEFAULT 0');
    await add('transactions', 'fixed', 'INTEGER NOT NULL DEFAULT 0');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS quick_spends (
        id TEXT PRIMARY KEY, label TEXT NOT NULL, amount_cents INTEGER NOT NULL, category TEXT NOT NULL,
        account_id TEXT NOT NULL, position INTEGER NOT NULL DEFAULT 0)''');
  }

  static Future<void> _createV2(Database db) async {
    final batch = db.batch();
    batch.execute('''
      CREATE TABLE accounts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        account_type TEXT NOT NULL,
        currency TEXT NOT NULL DEFAULT 'USD',
        opening_balance_cents INTEGER NOT NULL DEFAULT 0,
        tariff TEXT NOT NULL DEFAULT 'none',
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )''');
    batch.execute('''
      CREATE TABLE transactions (
        id TEXT PRIMARY KEY,
        type TEXT NOT NULL CHECK(type IN ('expense','income','transfer')),
        account_id TEXT NOT NULL REFERENCES accounts(id),
        to_account_id TEXT REFERENCES accounts(id),
        amount_cents INTEGER NOT NULL,
        fee_cents INTEGER NOT NULL DEFAULT 0,
        category TEXT,
        occurred_at TEXT NOT NULL,
        is_impulse INTEGER NOT NULL DEFAULT 0,
        note TEXT,
        emergency_reason TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )''');
    batch.execute('CREATE INDEX idx_transactions_occurred_at ON transactions(occurred_at)');
    batch.execute('''
      CREATE TABLE wishlist_items (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        price_cents INTEGER NOT NULL,
        cooldown_days INTEGER NOT NULL,
        added_at TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'waiting',
        resolved_at TEXT
      )''');
    batch.execute('''
      CREATE TABLE day_closes (
        date TEXT PRIMARY KEY,
        limit_cents INTEGER NOT NULL,
        spent_cents INTEGER NOT NULL,
        rollover_in_cents INTEGER NOT NULL,
        rollover_out_cents INTEGER NOT NULL,
        was_safe INTEGER NOT NULL
      )''');
    batch.execute('''
      CREATE TABLE category_limits (
        category TEXT PRIMARY KEY,
        monthly_limit_cents INTEGER NOT NULL
      )''');
    batch.execute('''
      CREATE TABLE reflections (
        id TEXT PRIMARY KEY,
        date TEXT NOT NULL UNIQUE,
        mood TEXT NOT NULL,
        note TEXT,
        created_at TEXT NOT NULL
      )''');
    await batch.commit(noResult: true);
  }

  /// Share prices to four decimals; money lent and borrowed.
  static Future<void> _upgradeTo8(Database db) async {
    for (final t in ['share_lots', 'share_sales', 'typed_prices']) {
      await _addColumn(db, t, 'price_e4', 'INTEGER');
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS loans (
        id TEXT PRIMARY KEY, direction TEXT NOT NULL, person TEXT NOT NULL, principal_cents INTEGER NOT NULL,
        currency TEXT NOT NULL, start_date TEXT NOT NULL, plan TEXT NOT NULL, due_date TEXT,
        instalments INTEGER NOT NULL DEFAULT 1, interest TEXT NOT NULL, rate_bp INTEGER NOT NULL DEFAULT 0,
        reducing INTEGER NOT NULL DEFAULT 0, instalment_cents INTEGER, note TEXT, txn_id TEXT,
        closed_on TEXT)''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS loan_payments (
        id TEXT PRIMARY KEY, loan_id TEXT NOT NULL, amount_cents INTEGER NOT NULL, date TEXT NOT NULL, txn_id TEXT)''');
  }

  static Future<void> _addColumn(Database db, String table, String column, String type) async {
    final cols = (await db.rawQuery('PRAGMA table_info($table)')).map((c) => c['name']).toList();
    if (cols.isEmpty || cols.contains(column)) return; // no table yet, or already there
    await db.execute('ALTER TABLE $table ADD COLUMN $column $type');
  }
}
