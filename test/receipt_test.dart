import 'package:flutter_test/flutter_test.dart';
import 'package:prahlad_pos/core/qty.dart';
import 'package:prahlad_pos/printing/receipt.dart';

ReceiptData sample({bool dup = false}) => ReceiptData(
      shopName: 'PRAHLAD STORES',
      address: 'Begunia More, Barakar',
      invoiceNo: 'A2T/2627/000123',
      dateTime: '2026-12-09 23:10',
      lines: const [ReceiptLine('Local TMT 12 mm', 'kg', 100000, 6200, 620000)],
      discountPaise: 18600,
      roundOff: 0,
      grandTotal: 601400,
      duplicate: dup,
    );

void main() {
  test('quantity parsing', () {
    expect(parseQtyMilli('2'), 2000);
    expect(parseQtyMilli('12.5'), 12500);
    expect(parseQtyMilli('0.250'), 250);
    expect(parseQtyMilli('0'), isNull);
    expect(parseQtyMilli('1.2345'), isNull);
    expect(parseQtyMilli('abc'), isNull);
  });

  test('money parsing and formatting', () {
    expect(parseMoneyPaise('62'), 6200);
    expect(parseMoneyPaise('62.5'), 6250);
    expect(parseMoneyPaise('0'), 0);
    expect(parseMoneyPaise('-1'), isNull);
    expect(parseMoneyPaise('1.234'), isNull);
    expect(formatQty(12500), '12.5');
    expect(formatQty(2000), '2');
    expect(formatQty(250), '0.25');
    expect(formatMoney(709700), '7097.00');
    expect(formatMoney(5), '0.05');
    expect(formatMoney(-48), '-0.48');
  });

  test('receipt fits both paper widths, shows a simple total and no tax split', () {
    for (final w in [32, 48]) {
      final lines = receiptLines(sample(), width: w);
      expect(lines.every((l) => l.length <= w), isTrue, reason: 'width $w');
      expect(lines.any((l) => l.startsWith('TOTAL') && l.endsWith('6014.00')), isTrue);
      expect(lines.any((l) => l.startsWith('Discount') && l.endsWith('-186.00')), isTrue);
      expect(lines.any((l) => l.contains('A2T/2627/000123')), isTrue);
      final text = lines.join('\n');
      expect(text.contains('CGST') || text.contains('SGST') || text.contains('IGST') || text.contains('Taxable'), isFalse);
    }
  });

  test('duplicate copies are marked', () {
    expect(receiptLines(sample()).any((l) => l.contains('DUPLICATE')), isFalse);
    expect(receiptLines(sample(dup: true)).any((l) => l.contains('DUPLICATE COPY')), isTrue);
  });

  test('escpos starts with initialise and ends with cut; non-ASCII becomes ?', () {
    final b = escposBytes(['Rs ₹ 10']);
    expect(b.sublist(0, 2), [0x1B, 0x40]);
    expect(b.sublist(b.length - 4), [0x1D, 0x56, 0x42, 0x00]);
    expect(String.fromCharCodes(b.sublist(2, 2 + 6)), 'Rs ? 1');
  });
}
