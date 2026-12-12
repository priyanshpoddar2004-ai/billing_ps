import 'package:flutter_test/flutter_test.dart';
import 'package:prahlad_pos/core/tax.dart';
import 'package:prahlad_pos/data/billing_repo.dart';
import 'package:prahlad_pos/data/local_db.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> makeDb() async {
  final db = await openLocalDb(databaseFactoryFfi, inMemoryDatabasePath);
  await db.execute("INSERT INTO outlet VALUES ('o1','A','Barakar','19',1),('o2','B','Outlet B','19',1)");
  await db.execute("INSERT INTO device VALUES ('d1','o1','2',1),('d2','o1','3',1),('d3','o2','1',1)");
  await db.execute("INSERT INTO employee VALUES ('e1','Priya','BILLING',300),('e2','Manager','MANAGER',1000)");
  await db.execute(
      "INSERT INTO sku VALUES ('tmt12','TMT 12 mm','kg','kg',1000,'7214',1800,6200,1),"
      "('pipe','Pipe 6 m','pc','kg',10660,'7306',1800,240000,1)");
  return db;
}

// 10 kg at 62 rupees, 18% GST = 73,160 paise
Future<String> sell(Database db,
    {String dev = 'd1', String emp = 'e1', int discountBp = 0, DateTime? now, int qtyMilli = 10000}) {
  final total = computeInvoice([LineIn(qtyMilli: qtyMilli, ratePaise: 6200, gstRateBp: 1800)],
          discountBp: discountBp)
      .grandTotal;
  return finalizeInvoice(db,
      deviceId: dev,
      employeeId: emp,
      items: [SaleItem('tmt12', qtyMilli)],
      payments: [PaymentIn('CASH', total)],
      discountBp: discountBp,
      now: now ?? DateTime(2026, 12, 6, 11));
}

Future<int> count(Database db, String sql) async =>
    (await db.rawQuery(sql)).first.values.first as int;

void main() {
  setUpAll(() => sqfliteFfiInit());

  test('numbers are consecutive per device and independent across devices', () async {
    final db = await makeDb();
    expect([await sell(db), await sell(db), await sell(db)],
        ['A2T/2627/000001', 'A2T/2627/000002', 'A2T/2627/000003']);
    expect(await sell(db, dev: 'd2'), 'A3T/2627/000001');
    expect(await sell(db, dev: 'd3'), 'B1T/2627/000001');
  });

  test('series restarts each financial year', () async {
    final db = await makeDb();
    await sell(db, now: DateTime(2027, 3, 31, 9));
    expect(await sell(db, now: DateTime(2027, 4, 1, 9)), 'A2T/2728/000001');
  });

  test('failed save leaves no rows and consumes no number', () async {
    final db = await makeDb();
    await sell(db);
    await expectLater(
        finalizeInvoice(db,
            deviceId: 'd1', employeeId: 'e1', items: [const SaleItem('nosuch', 1000)], payments: []),
        throwsA(isA<BillingException>()));
    await expectLater(
        finalizeInvoice(db,
            deviceId: 'd1',
            employeeId: 'e1',
            items: [const SaleItem('tmt12', 1000)],
            payments: [const PaymentIn('CASH', 1)]),
        throwsA(isA<BillingException>()));
    expect(await count(db, 'SELECT COUNT(*) FROM invoice'), 1);
    expect(await sell(db), 'A2T/2627/000002');
  });

  test('failure after the number is taken rolls back everything', () async {
    final db = await makeDb();
    await sell(db);
    await expectLater(
        finalizeInvoice(db,
            deviceId: 'd1',
            employeeId: 'e1',
            items: [const SaleItem('tmt12', 10000)],
            payments: [const PaymentIn('BARTER', 73160)],
            now: DateTime(2026, 12, 6)),
        throwsA(anything));
    expect(await count(db, 'SELECT last_serial FROM invoice_series'), 1);
    expect(await count(db, 'SELECT COUNT(*) FROM stock_movement'), 1);
    expect(await sell(db), 'A2T/2627/000002');
  });

  test("employee discount limit is enforced", () async {
    final db = await makeDb();
    await expectLater(sell(db, discountBp: 500), throwsA(isA<BillingException>()));
    expect(await sell(db, emp: 'e2', discountBp: 500), 'A2T/2627/000001');
  });

  test('finalized records cannot be changed or deleted', () async {
    final db = await makeDb();
    await sell(db);
    for (final sql in [
      'UPDATE invoice SET grand_total_paise = 1',
      'DELETE FROM invoice',
      'UPDATE invoice_line SET qty_milli = 1',
      'DELETE FROM invoice_line',
      'UPDATE stock_movement SET qty_base_milli = 1',
      'DELETE FROM stock_movement',
      'UPDATE payment SET amount_paise = 1',
      'DELETE FROM audit_log',
      'UPDATE invoice_series SET last_serial = 5',
    ]) {
      await expectLater(db.execute(sql), throwsA(anything), reason: sql);
    }
  });

  test('stock is a ledger sum with unit conversion', () async {
    final db = await makeDb();
    await db.execute("INSERT INTO stock_movement VALUES ('m0','o1','tmt12',100000,'OPENING','OPENING','x','d1','t')");
    await sell(db, qtyMilli: 12500);
    final total = computeInvoice([const LineIn(qtyMilli: 2000, ratePaise: 240000, gstRateBp: 1800)]).grandTotal;
    await finalizeInvoice(db,
        deviceId: 'd1',
        employeeId: 'e1',
        items: [const SaleItem('pipe', 2000)],
        payments: [PaymentIn('CASH', total)],
        now: DateTime(2026, 12, 6));
    expect(await count(db, "SELECT SUM(qty_base_milli) FROM stock_movement WHERE sku_id='tmt12'"), 100000 - 12500);
    expect(await count(db, "SELECT SUM(qty_base_milli) FROM stock_movement WHERE sku_id='pipe'"), -21320);
  });

  test('each invoice is queued for upload and audited', () async {
    final db = await makeDb();
    await sell(db);
    await sell(db);
    expect(await count(db, 'SELECT COUNT(*) FROM outbox WHERE synced_at IS NULL'), 2);
    expect(await count(db, "SELECT COUNT(*) FROM audit_log WHERE action='INVOICE_CREATED'"), 2);
  });

  test('number format is a setting', () async {
    final db = await makeDb();
    await db.execute("INSERT INTO settings VALUES ('invoice_number_format','{outlet}{device}/{fy}/{serial:5}')");
    expect(await sell(db), 'A2/2627/00001');
  });

  test('price can be changed per line and is stored on the invoice line', () async {
    final db = await makeDb();
    // 6100 is within Priya's 3% limit against the list price of 6200; 6500 is above list.
    for (final rate in [6100, 6500]) {
      final total = computeInvoice([LineIn(qtyMilli: 10000, ratePaise: rate, gstRateBp: 1800)]).grandTotal;
      await finalizeInvoice(db,
          deviceId: 'd1',
          employeeId: 'e1',
          items: [SaleItem('tmt12', 10000, ratePaise: rate)],
          payments: [PaymentIn('CASH', total)],
          now: DateTime(2026, 12, 6));
    }
    final rows = await db.rawQuery('SELECT rate_paise FROM invoice_line ORDER BY rowid');
    expect(rows.map((r) => r['rate_paise']).toList(), [6100, 6500]);
  });

  test('a price cut beyond the employee limit is refused and nothing is saved', () async {
    final db = await makeDb();
    final total = computeInvoice([const LineIn(qtyMilli: 10000, ratePaise: 6000, gstRateBp: 1800)]).grandTotal;
    await expectLater(
        finalizeInvoice(db,
            deviceId: 'd1',
            employeeId: 'e1',
            items: [const SaleItem('tmt12', 10000, ratePaise: 6000)],
            payments: [PaymentIn('CASH', total)]),
        throwsA(isA<BillingException>()));
    expect(await count(db, 'SELECT COUNT(*) FROM invoice'), 0);
    expect(await sell(db), 'A2T/2627/000001');
  });

  test('price cut and bill discount are limited together', () async {
    final db = await makeDb();
    // 2% price cut plus 2% bill discount is about 4%, above the 3% limit.
    final total = computeInvoice([const LineIn(qtyMilli: 10000, ratePaise: 6076, gstRateBp: 1800)], discountBp: 200).grandTotal;
    await expectLater(
        finalizeInvoice(db,
            deviceId: 'd1',
            employeeId: 'e1',
            items: [const SaleItem('tmt12', 10000, ratePaise: 6076)],
            payments: [PaymentIn('CASH', total)],
            discountBp: 200),
        throwsA(isA<BillingException>()));
  });

  test('GST-inclusive pricing: the entered price is the final price', () async {
    final db = await makeDb();
    await db.execute("INSERT INTO settings VALUES ('price_includes_gst','1')");
    await finalizeInvoice(db,
        deviceId: 'd1',
        employeeId: 'e1',
        items: [const SaleItem('tmt12', 10000)],
        payments: [const PaymentIn('CASH', 62000)],
        now: DateTime(2026, 12, 6));
    final r = (await db.rawQuery('SELECT taxable_paise, cgst_paise, sgst_paise, grand_total_paise FROM invoice')).first;
    expect([r['taxable_paise'], r['cgst_paise'], r['sgst_paise'], r['grand_total_paise']], [52542, 4729, 4729, 62000]);
  });
}
