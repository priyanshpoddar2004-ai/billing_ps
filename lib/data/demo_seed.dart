import 'package:sqflite_common/sqlite_api.dart';

import 'categories_seed.dart';

/// Which outlet, device and employee this tablet is using.
class DeviceContext {
  final String outletId;
  final String deviceId;
  final String employeeId;
  final int maxDiscountBp; // the signed-in employee's discount limit
  const DeviceContext(this.outletId, this.deviceId, this.employeeId, {this.maxDiscountBp = 0});
}

/// Temporary sample data so the billing screen can be tried before the master-data screens exist.
/// Does nothing when the database already holds an outlet.
Future<DeviceContext> seedDemoIfEmpty(Database db) async {
  await seedCategoriesIfEmpty(db);
  final n = (await db.rawQuery('SELECT COUNT(*) AS c FROM outlet')).first['c'] as int;
  if (n == 0) {
    // id, name, unit, base unit, conversion (milli), HSN, GST bp, price paise (GST included), category, opening stock (base milli)
    final skus = <List<Object?>>[
      ['tmt12', 'Local TMT 12 mm', 'kg', 'kg', 1000, '7214', 1800, 6200, 'local-tmt', 5000000],
      ['tmt16', 'Local TMT 16 mm', 'kg', 'kg', 1000, '7214', 1800, 6100, 'local-tmt', 5000000],
      ['etmt12', 'Elegant TMT 12 mm', 'kg', 'kg', 1000, '7214', 1800, 6800, 'elegant-tmt', 3000000],
      ['pipe', 'Local Pipe 6 m', 'pc', 'kg', 10660, '7306', 1800, 240000, 'local-pipes', 200000],
      ['structura', 'Tata Structura 40x40', 'pc', 'kg', 24000, '7306', 1800, 98000, 'tata-structura', 100000],
      ['bsheet', 'Bhushan Sheet 8 ft', 'pc', 'pc', 1000, '7210', 1800, 85000, 'bhushan-sheets', 400000],
      ['tsheet', 'Tata Sheet 8 ft', 'pc', 'pc', 1000, '7210', 1800, 92000, 'tata-sheets', 400000],
      ['cement', 'Cement 50 kg bag', 'bag', 'kg', 50000, '2523', 2800, 38500, 'hardware', 2000000],
    ];
    await db.transaction((t) async {
      await t.execute("INSERT INTO outlet VALUES ('o1','A','Barakar','19',1)");
      await t.execute("INSERT INTO device VALUES ('d1','o1','2',1)");
      await t.execute("INSERT INTO employee VALUES ('e1','Priya','BILLING',300)");
      await t.execute("INSERT INTO settings VALUES ('price_includes_gst','1')");
      for (final s in skus) {
        await t.execute('INSERT INTO sku VALUES (?,?,?,?,?,?,?,?,1)', s.sublist(0, 8));
        await t.execute('INSERT INTO sku_category VALUES (?,?)', [s[0], s[8]]);
        await t.execute('INSERT INTO stock_movement VALUES (?,?,?,?,?,?,?,?,?)',
            ['op_${s[0]}', 'o1', s[0], s[9], 'OPENING', 'OPENING', 'seed', 'd1', 'seed']);
      }
    });
  }
  final e = await db.rawQuery("SELECT max_discount_bp FROM employee WHERE id = 'e1'");
  return DeviceContext('o1', 'd1', 'e1', maxDiscountBp: e.isEmpty ? 0 : e.first['max_discount_bp'] as int);
}
