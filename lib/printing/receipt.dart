import 'dart:typed_data';

import '../core/qty.dart';

class ReceiptLine {
  final String name;
  final String unit;
  final int qtyMilli;
  final int ratePaise;
  final int amountPaise; // taxable amount after discount
  const ReceiptLine(this.name, this.unit, this.qtyMilli, this.ratePaise, this.amountPaise);
}

class ReceiptData {
  final String shopName;
  final String address;
  final String gstin; // empty when not configured
  final String invoiceNo;
  final String dateTime;
  final List<ReceiptLine> lines;
  final int taxable;
  final int cgst;
  final int sgst;
  final int igst;
  final int roundOff;
  final int grandTotal;
  final bool duplicate;
  const ReceiptData({
    required this.shopName,
    required this.address,
    this.gstin = '',
    required this.invoiceNo,
    required this.dateTime,
    required this.lines,
    required this.taxable,
    required this.cgst,
    required this.sgst,
    required this.igst,
    required this.roundOff,
    required this.grandTotal,
    this.duplicate = false,
  });
}

String _fit(String s, int w) => s.length <= w ? s : s.substring(0, w);

String _center(String s, int w) {
  final t = _fit(s, w);
  final pad = (w - t.length) ~/ 2;
  return ' ' * pad + t;
}

String _twoCol(String left, String right, int w) {
  final r = _fit(right, w);
  final l = _fit(left, w - r.length - 1 < 0 ? 0 : w - r.length - 1);
  return l + ' ' * (w - l.length - r.length) + r;
}

/// Plain-text receipt, wrapped for a 58 mm (32 columns) or 80 mm (48 columns) printer.
List<String> receiptLines(ReceiptData r, {int width = 32}) {
  final rule = '-' * width;
  final out = <String>[
    _center(r.shopName, width),
    _center(r.address, width),
    if (r.gstin.isNotEmpty) _center('GSTIN ${r.gstin}', width),
    _center('TAX INVOICE', width),
    if (r.duplicate) _center('*** DUPLICATE COPY ***', width),
    rule,
    _twoCol('No: ${r.invoiceNo}', '', width),
    _twoCol(r.dateTime, '', width),
    rule,
  ];
  for (final l in r.lines) {
    out.add(_fit(l.name, width));
    out.add(_twoCol('  ${formatQty(l.qtyMilli)} ${l.unit} x ${formatMoney(l.ratePaise)}', formatMoney(l.amountPaise), width));
  }
  out.add(rule);
  out.add(_twoCol('Taxable', formatMoney(r.taxable), width));
  if (r.igst > 0) {
    out.add(_twoCol('IGST', formatMoney(r.igst), width));
  } else {
    out.add(_twoCol('CGST', formatMoney(r.cgst), width));
    out.add(_twoCol('SGST', formatMoney(r.sgst), width));
  }
  if (r.roundOff != 0) out.add(_twoCol('Round off', formatMoney(r.roundOff), width));
  out.add(_twoCol('TOTAL', formatMoney(r.grandTotal), width));
  out.add(rule);
  out.add(_center('Thank you. Visit again.', width));
  return out;
}

/// ESC/POS bytes for a generic thermal printer: initialise, text, feed, partial cut.
Uint8List escposBytes(List<String> lines) {
  final b = BytesBuilder();
  b.add([0x1B, 0x40]);
  for (final line in lines) {
    for (final c in line.codeUnits) {
      b.addByte(c >= 32 && c < 127 ? c : 0x3F);
    }
    b.addByte(0x0A);
  }
  b.add([0x1B, 0x64, 0x03]);
  b.add([0x1D, 0x56, 0x42, 0x00]);
  return b.toBytes();
}
