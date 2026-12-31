import 'package:sqflite/sqflite.dart';
import '../core/storage/app_database.dart';
import '../domain/loans.dart';

class LoansRepository {
  LoansRepository(this._app);
  final AppDatabase _app;

  Future<List<Loan>> list() async =>
      (await (await _app.db).query('loans', orderBy: 'start_date DESC, rowid DESC')).map(Loan.fromMap).toList();

  Future<void> save(Loan l) async =>
      (await _app.db).insert('loans', l.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  /// Deletes the loan and its payments. Wallet entries are the caller's to keep or remove.
  Future<void> delete(String id) async {
    final db = await _app.db;
    await db.transaction((t) async {
      await t.delete('loan_payments', where: 'loan_id = ?', whereArgs: [id]);
      await t.delete('loans', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// Every loan's payments, oldest first.
  Future<List<LoanPayment>> payments() async =>
      (await (await _app.db).query('loan_payments', orderBy: 'date, rowid')).map(LoanPayment.fromMap).toList();

  Future<void> addPayment(LoanPayment p) async =>
      (await _app.db).insert('loan_payments', p.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> deletePayment(String id) async =>
      (await _app.db).delete('loan_payments', where: 'id = ?', whereArgs: [id]);
}
