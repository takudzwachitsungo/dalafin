import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';
import 'package:dalafin/core/storage/app_database.dart';

bool _ffiReady = false;

void _initFfi() {
  if (_ffiReady) return;
  sqfliteFfiInit();
  _ffiReady = true;
}

/// A fresh, empty in-memory database at the current schema version.
///
/// sqflite shares one open in-memory database per path, so callers must
/// close it when done (widget tests: TestHarness does this).
Future<AppDatabase> openTestDb() async {
  _initFfi();
  final db = AppDatabase(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath);
  await db.db;
  return db;
}

/// Builds an account with sensible defaults for tests.
Account testAccount(String id, {int opening = 0, TariffType tariff = TariffType.none, String type = 'cash'}) => Account(
      id: id,
      name: id,
      accountType: type,
      openingBalanceCents: opening,
      tariff: tariff,
      createdAt: DateTime(2026, 1, 1),
    );

/// Builds a transaction with sensible defaults for tests.
Txn testTxn(String id, TxnType type, String account,
        {String? to, int amount = 0, int fee = 0, DateTime? at, String? category = 'Food & Dining'}) =>
    Txn(
      id: id,
      type: type,
      accountId: account,
      toAccountId: to,
      amountCents: amount,
      feeCents: fee,
      category: type == TxnType.expense ? category : null,
      occurredAt: at ?? DateTime(2026, 12, 13, 10),
    );
