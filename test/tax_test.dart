import 'package:flutter_test/flutter_test.dart';
import 'package:prahlad_pos/core/tax.dart';

void main() {
  test('intra-state, tax exclusive', () {
    final r = computeInvoice([const LineIn(qtyMilli: 100000, ratePaise: 6200, gstRateBp: 1800)]);
    expect([r.taxable, r.cgst, r.sgst, r.igst], [620000, 55800, 55800, 0]);
    expect(r.grandTotal, 731600);
    expect(r.roundOff, 0);
  });

  test('discount and round off', () {
    final r = computeInvoice(
        [const LineIn(qtyMilli: 100000, ratePaise: 6200, gstRateBp: 1800)],
        discountBp: 300);
    expect(r.lines[0].discount, 18600);
    expect(r.taxable, 601400);
    expect(r.cgst, 54126);
    expect(r.sgst, 54126);
    expect(r.totalBeforeRound, 709652);
    expect(r.grandTotal, 709700);
    expect(r.roundOff, 48);
  });

  test('tax inclusive price', () {
    final r = computeInvoice(
        [const LineIn(qtyMilli: 1000, ratePaise: 118000, gstRateBp: 1800)],
        taxInclusive: true);
    expect([r.taxable, r.cgst, r.sgst, r.grandTotal], [100000, 9000, 9000, 118000]);
  });

  test('inter-state uses IGST', () {
    final r = computeInvoice(
        [const LineIn(qtyMilli: 1000, ratePaise: 100000, gstRateBp: 1800)],
        supply: Supply.inter);
    expect([r.igst, r.cgst, r.sgst], [18000, 0, 0]);
  });

  test('decimal quantity and odd paise split never lose a paisa', () {
    final r = computeInvoice([const LineIn(qtyMilli: 12500, ratePaise: 8500, gstRateBp: 1800)]);
    expect(r.taxable, 106250);
    expect(r.cgst + r.sgst, 19125);
  });

  test('mixed rates', () {
    final r = computeInvoice([
      const LineIn(qtyMilli: 2000, ratePaise: 10010, gstRateBp: 1800),
      const LineIn(qtyMilli: 1000, ratePaise: 5000, gstRateBp: 500),
    ]);
    expect(r.taxable, 25020);
    expect(r.cgst + r.sgst + r.igst, 3854);
  });

  test('invalid lines are rejected', () {
    expect(() => computeInvoice([const LineIn(qtyMilli: 0, ratePaise: 100, gstRateBp: 1800)]),
        throwsArgumentError);
    expect(() => computeInvoice([const LineIn(qtyMilli: 1000, ratePaise: -1, gstRateBp: 1800)]),
        throwsArgumentError);
  });
}
