import 'dart:convert';
import 'dart:math';

import 'package:sqflite_common/sqlite_api.dart';

import '../core/numbering.dart';
import '../core/tax.dart';

class SaleItem {
  final String skuId;
  final int qtyMilli;
  /// Selling price per unit in paise. Null means the list price. A lower price counts as a discount
  /// and is held to the employee's discount limit.
  final int? ratePaise;
  const SaleItem(this.skuId, this.qtyMilli, {this.ratePaise});
}

class PaymentIn {
  final String method; // CASH | UPI | BANK | CREDIT
  final int paise;
  const PaymentIn(this.method, this.paise);
}

class BillingException implements Exception {
  final String message;
  const BillingException(this.message);
  @override
  String toString() => 'BillingException: $message';
}

final Random _rng = Random.secure();

String newId() {
  String hex(int n) => List.generate(n, (_) => _rng.nextInt(16).toRadixString(16)).join();
  return '${hex(8)}-${hex(4)}-4${hex(3)}-${(8 + _rng.nextInt(4)).toRadixString(16)}${hex(3)}-${hex(12)}';
}

const _docTypeLetter = 'T';
const _docType = 'GST_INVOICE';

/// Finalizes one GST tax invoice in a single database transaction. Any failure rolls back
/// everything, including the invoice number, so numbers are never wasted and never duplicated.
/// Returns the invoice number.
Future<String> finalizeInvoice(
  Database db, {
  required String deviceId,
  required String employeeId,
  String? customerId,
  required List<SaleItem> items,
  required List<PaymentIn> payments,
  int discountBp = 0,
  Supply supply = Supply.intra,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  return db.transaction<String>((txn) async {
    final dev = await txn.rawQuery(
        'SELECT d.code AS dcode, d.active AS active, o.id AS oid, o.code AS ocode '
        'FROM device d JOIN outlet o ON o.id = d.outlet_id WHERE d.id = ?',
        [deviceId]);
    if (dev.isEmpty || dev.first['active'] != 1) {
      throw const BillingException('device not registered or inactive');
    }
    final outletId = dev.first['oid'] as String;
    final outletCode = dev.first['ocode'] as String;
    final deviceCode = dev.first['dcode'] as String;

    final emp = await txn.rawQuery('SELECT max_discount_bp FROM employee WHERE id = ?', [employeeId]);
    if (emp.isEmpty) throw const BillingException('unknown employee');
    final maxBp = emp.first['max_discount_bp'] as int;
    if (discountBp > maxBp) {
      throw const BillingException("discount above this employee's limit");
    }
    if (items.isEmpty) throw const BillingException('no items');

    final fmtRows = await txn.rawQuery("SELECT value FROM settings WHERE key = 'invoice_number_format'");
    final fmt = fmtRows.isEmpty ? defaultInvoiceFormat : fmtRows.first['value'] as String;

    final inclRows = await txn.rawQuery("SELECT value FROM settings WHERE key = 'price_includes_gst'");
    final inclusive = inclRows.isNotEmpty && inclRows.first['value'] == '1';

    final skus = <Map<String, Object?>>[];
    final rates = <int>[];
    final linesIn = <LineIn>[];
    for (final it in items) {
      final r = await txn.rawQuery(
          'SELECT id, name, unit, conv_milli, hsn, gst_rate_bp, price_paise, active FROM sku WHERE id = ?',
          [it.skuId]);
      if (r.isEmpty || r.first['active'] != 1) {
        throw BillingException('unknown or inactive sku ${it.skuId}');
      }
      final list = r.first['price_paise'] as int;
      final rate = it.ratePaise ?? list;
      if (rate < 0) throw const BillingException('price cannot be negative');
      // Price cut plus bill discount together may not exceed the employee's limit (integer maths).
      if (rate * (10000 - discountBp) < list * (10000 - maxBp)) {
        throw const BillingException("price or discount is below this employee's limit");
      }
      skus.add(r.first);
      rates.add(rate);
      linesIn.add(LineIn(qtyMilli: it.qtyMilli, ratePaise: rate, gstRateBp: r.first['gst_rate_bp'] as int));
    }

    final inv = computeInvoice(linesIn, supply: supply, discountBp: discountBp, taxInclusive: inclusive);
    final paid = payments.fold<int>(0, (a, p) => a + p.paise);
    if (paid != inv.grandTotal) {
      throw const BillingException('payments must equal the invoice total');
    }

    final fy = financialYearCode(at);
    await txn.rawInsert(
        'INSERT OR IGNORE INTO invoice_series(device_id, doc_type, fy, last_serial) VALUES (?,?,?,0)',
        [deviceId, _docType, fy]);
    final s = await txn.rawQuery(
        'SELECT last_serial FROM invoice_series WHERE device_id = ? AND doc_type = ? AND fy = ?',
        [deviceId, _docType, fy]);
    final serial = (s.first['last_serial'] as int) + 1;
    final number = formatInvoiceNumber(fmt,
        outlet: outletCode, device: deviceCode, type: _docTypeLetter, fy: fy, serial: serial);
    await txn.rawUpdate(
        'UPDATE invoice_series SET last_serial = ? WHERE device_id = ? AND doc_type = ? AND fy = ?',
        [serial, deviceId, _docType, fy]);

    final invId = newId();
    final ts = at.toIso8601String().split('.').first;
    await txn.insert('invoice', {
      'id': invId,
      'invoice_no': number,
      'fy': fy,
      'doc_type': _docType,
      'outlet_id': outletId,
      'device_id': deviceId,
      'employee_id': employeeId,
      'customer_id': customerId,
      'supply': supply == Supply.intra ? 'INTRA' : 'INTER',
      'discount_bp': discountBp,
      'taxable_paise': inv.taxable,
      'cgst_paise': inv.cgst,
      'sgst_paise': inv.sgst,
      'igst_paise': inv.igst,
      'round_off_paise': inv.roundOff,
      'grand_total_paise': inv.grandTotal,
      'created_at': ts,
    });
    for (var i = 0; i < items.length; i++) {
      final sku = skus[i];
      final lo = inv.lines[i];
      await txn.insert('invoice_line', {
        'id': newId(),
        'invoice_id': invId,
        'sku_id': sku['id'],
        'name_snapshot': sku['name'],
        'unit_snapshot': sku['unit'],
        'hsn': sku['hsn'],
        'qty_milli': items[i].qtyMilli,
        'rate_paise': rates[i],
        'gst_rate_bp': sku['gst_rate_bp'],
        'discount_paise': lo.discount,
        'taxable_paise': lo.taxable,
        'tax_paise': lo.tax,
      });
      final baseMilli = divRound(items[i].qtyMilli * (sku['conv_milli'] as int), 1000);
      await txn.insert('stock_movement', {
        'id': newId(),
        'outlet_id': outletId,
        'sku_id': sku['id'],
        'qty_base_milli': -baseMilli,
        'movement_type': 'SALE',
        'source_type': 'INVOICE',
        'source_id': invId,
        'device_id': deviceId,
        'created_at': ts,
      });
    }
    for (final p in payments) {
      await txn.insert('payment', {
        'id': newId(),
        'invoice_id': invId,
        'method': p.method,
        'amount_paise': p.paise,
      });
    }

    final payload = {
      'invoice': (await txn.query('invoice', where: 'id = ?', whereArgs: [invId])).first,
      'lines': await txn.query('invoice_line', where: 'invoice_id = ?', whereArgs: [invId]),
      'payments': await txn.query('payment', where: 'invoice_id = ?', whereArgs: [invId]),
      'movements': await txn.query('stock_movement',
          where: "source_type = 'INVOICE' AND source_id = ?", whereArgs: [invId]),
    };
    await txn.insert('outbox', {
      'event_id': newId(),
      'entity': 'invoice',
      'entity_id': invId,
      'payload': jsonEncode(payload),
      'created_at': ts,
    });
    await txn.insert('audit_log', {
      'at': ts,
      'actor': employeeId,
      'action': 'INVOICE_CREATED',
      'entity': 'invoice',
      'entity_id': invId,
      'detail': number,
    });
    return number;
  });
}
