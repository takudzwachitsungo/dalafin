import 'package:sqflite/sqflite.dart';
import '../core/storage/app_database.dart';
import '../domain/loans.dart';
import '../domain/models.dart';

class LoansRepository {
  LoansRepository(this._app);
  final AppDatabase _app;

  Future<List<Loan>> list() async =>
      (await (await _app.db).query('loans', orderBy: 'start_date DESC, rowid DESC')).map(Loan.fromMap).toList();

  Future<void> save(Loan l) async =>
      (await _app.db).insert('loans', l.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  /// Saves a loan and, when money moved, its wallet entry: both or neither.
  Future<void> saveWith(Loan l, Txn? txn) => _write((t) async {
        if (txn != null) await _put(t, 'transactions', txn.toMap());
        await _put(t, 'loans', l.toMap());
      });

  /// Deletes the loan, its payments and the wallet entries they made.
  Future<void> delete(String id) => _write((t) async {
        await t.delete('transactions',
            where: "kind = 'loan' AND id IN (SELECT txn_id FROM loans WHERE id = ? "
                'UNION SELECT txn_id FROM loan_payments WHERE loan_id = ?)',
            whereArgs: [id, id]);
        await t.delete('loan_payments', where: 'loan_id = ?', whereArgs: [id]);
        await t.delete('loans', where: 'id = ?', whereArgs: [id]);
      });

  /// Every loan's payments, oldest first.
  Future<List<LoanPayment>> payments() async =>
      (await (await _app.db).query('loan_payments', orderBy: 'date, rowid')).map(LoanPayment.fromMap).toList();

  Future<void> addPayment(LoanPayment p, [Txn? txn]) => _write((t) async {
        if (txn != null) await _put(t, 'transactions', txn.toMap());
        await _put(t, 'loan_payments', p.toMap());
      });

  /// Removes a payment and the wallet entry it made.
  Future<void> deletePayment(String id) => _write((t) async {
        await t.delete('transactions',
            where: "kind = 'loan' AND id IN (SELECT txn_id FROM loan_payments WHERE id = ?)", whereArgs: [id]);
        await t.delete('loan_payments', where: 'id = ?', whereArgs: [id]);
      });

  Future<void> _write(Future<void> Function(Transaction t) work) async => (await _app.db).transaction(work);

  static Future<void> _put(Transaction t, String table, Map<String, Object?> row) =>
      t.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);
}
