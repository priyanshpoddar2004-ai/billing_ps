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

Future<List<Sku>> searchSkus(Database db, String query, {int limit = 30}) async {
  final rows = await db.rawQuery(
      'SELECT id, name, unit, hsn, gst_rate_bp, price_paise FROM sku '
      'WHERE active = 1 AND name LIKE ? ORDER BY name LIMIT ?',
      ['%${query.trim()}%', limit]);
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
