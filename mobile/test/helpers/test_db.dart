import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dalafin/core/storage/app_database.dart';

bool _ffiReady = false;

void _initFfi() {
  if (_ffiReady) return;
  sqfliteFfiInit();
  _ffiReady = true;
}

/// A fresh, empty in-memory database at the current schema version.
Future<AppDatabase> openTestDb() async {
  _initFfi();
  final db = AppDatabase(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
  await db.db;
  return db;
}
