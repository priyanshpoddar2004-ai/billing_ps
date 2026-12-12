import 'package:sqflite_common/sqlite_api.dart';

class Sku {
  final String id;
  final String name;
  final String unit;
  final String hsn;
  final int gstRateBp;
  final int pricePaise;
  const Sku(this.id, this.name, this.unit, this.hsn, this.gstRateBp, this.pricePaise);
}

class Category {
  final String id;
  final String name;
  final String? parentId; // null for a primary category
  const Category(this.id, this.name, this.parentId);
}

/// All categories, primary ones first in their saved order, each followed by nothing special:
/// callers group by parentId.
Future<List<Category>> loadCategories(Database db) async {
  final rows = await db.rawQuery('SELECT id, name, parent_id FROM category ORDER BY sort_order, name');
  return rows.map((r) => Category(r['id'] as String, r['name'] as String, r['parent_id'] as String?)).toList();
}

/// categoryId may be a primary category (includes everything under it) or a secondary one.
Future<List<Sku>> searchSkus(Database db, String query, {String? categoryId, int limit = 60}) async {
  final args = <Object?>['%${query.trim()}%'];
  var where = 'active = 1 AND name LIKE ?';
  if (categoryId != null) {
    where += ' AND id IN (SELECT sc.sku_id FROM sku_category sc JOIN category c ON c.id = sc.category_id '
        'WHERE c.id = ? OR c.parent_id = ?)';
    args.add(categoryId);
    args.add(categoryId);
  }
  args.add(limit);
  final rows = await db.rawQuery(
      'SELECT id, name, unit, hsn, gst_rate_bp, price_paise FROM sku WHERE $where ORDER BY name LIMIT ?', args);
  return rows
      .map((r) => Sku(r['id'] as String, r['name'] as String, r['unit'] as String,
          r['hsn'] as String, r['gst_rate_bp'] as int, r['price_paise'] as int))
      .toList();
}

/// Stock on hand in base units (milli) for one outlet: the sum of the ledger.
Future<int> stockOnHandMilli(Database db, String outletId, String skuId) async {
  final r = await db.rawQuery(
      'SELECT COALESCE(SUM(qty_base_milli), 0) AS s FROM stock_movement WHERE outlet_id = ? AND sku_id = ?',
      [outletId, skuId]);
  return r.first['s'] as int;
}

/// True when entered prices already include GST (the shop's default); false when GST is added on top.
Future<bool> priceIncludesGst(Database db) async {
  final r = await db.rawQuery("SELECT value FROM settings WHERE key = 'price_includes_gst'");
  return r.isNotEmpty && r.first['value'] == '1';
}
