import '../core/storage/app_database.dart';
import '../domain/models.dart';

class WishlistRepository {
  WishlistRepository(this._app);
  final AppDatabase _app;

  Future<void> add(WishlistItem item) async {
    final db = await _app.db;
    await db.insert('wishlist_items', item.toMap());
  }

  Future<List<WishlistItem>> list() async {
    final db = await _app.db;
    final rows = await db.query('wishlist_items', orderBy: 'added_at DESC');
    return rows.map(WishlistItem.fromMap).toList();
  }

  Future<void> setStatus(String id, String status, DateTime at) async {
    final db = await _app.db;
    await db.update('wishlist_items', {'status': status, 'resolved_at': at.toIso8601String()},
        where: 'id = ?', whereArgs: [id]);
  }
}
