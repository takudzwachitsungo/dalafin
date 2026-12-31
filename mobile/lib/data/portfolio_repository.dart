import 'package:sqflite/sqflite.dart';
import '../core/storage/app_database.dart';
import '../domain/portfolio.dart';

class PortfolioRepository {
  PortfolioRepository(this._app);
  final AppDatabase _app;

  Future<List<ShareLot>> lots() async =>
      (await (await _app.db).query('share_lots', orderBy: 'date, id')).map(ShareLot.fromMap).toList();

  Future<List<ShareSale>> sales() async =>
      (await (await _app.db).query('share_sales', orderBy: 'date, id')).map(ShareSale.fromMap).toList();

  Future<List<Dividend>> dividends() async =>
      (await (await _app.db).query('dividends', orderBy: 'date, id')).map(Dividend.fromMap).toList();

  /// One typed price per counter (the latest you entered), keyed by [holdingKey].
  Future<Map<String, TypedPrice>> typedPrices() async {
    final rows = await (await _app.db).query('typed_prices');
    return {for (final p in rows.map(TypedPrice.fromMap)) holdingKey(p.exchange, p.symbol): p};
  }

  Future<void> addLot(ShareLot l) async =>
      (await _app.db).insert('share_lots', l.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  /// Saves them all, or none if one fails.
  Future<void> addLots(List<ShareLot> lots) async {
    final db = await _app.db;
    await db.transaction((t) async {
      for (final l in lots) {
        await t.insert('share_lots', l.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<void> addSale(ShareSale s) async =>
      (await _app.db).insert('share_sales', s.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> addDividend(Dividend d) async =>
      (await _app.db).insert('dividends', d.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> setTypedPrice(TypedPrice p) async =>
      (await _app.db).insert('typed_prices', p.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> clearTypedPrice(String exchange, String symbol) async => (await _app.db)
      .delete('typed_prices', where: 'exchange = ? AND symbol = ?', whereArgs: [exchange, symbol]);

  Future<void> deleteLot(String id) async => (await _app.db).delete('share_lots', where: 'id = ?', whereArgs: [id]);

  Future<void> deleteSale(String id) async => (await _app.db).delete('share_sales', where: 'id = ?', whereArgs: [id]);

  Future<void> deleteDividend(String id) async =>
      (await _app.db).delete('dividends', where: 'id = ?', whereArgs: [id]);
}
