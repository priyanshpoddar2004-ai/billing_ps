import 'package:flutter_test/flutter_test.dart';
import 'package:prahlad_pos/core/numbering.dart';

void main() {
  test('financial year boundary at 1 April', () {
    expect(financialYearCode(DateTime(2027, 3, 31)), '2627');
    expect(financialYearCode(DateTime(2027, 4, 1)), '2728');
    expect(financialYearCode(DateTime(2026, 12, 6)), '2627');
  });

  test('default format is 15 characters', () {
    final n = formatInvoiceNumber(defaultInvoiceFormat,
        outlet: 'A', device: '2', type: 'T', fy: '2627', serial: 123);
    expect(n, 'A2T/2627/000123');
    expect(n.length, 15);
  });

  test('bad patterns are rejected', () {
    expect(
        () => validateInvoiceFormat('{outlet}{device}{type}/{fy}/{serial:8}',
            outlet: 'A', device: '2', type: 'T'),
        throwsArgumentError);
    expect(
        () => validateInvoiceFormat('{outlet}{device}{type}#{fy}/{serial:6}',
            outlet: 'A', device: '2', type: 'T'),
        throwsArgumentError);
    validateInvoiceFormat(defaultInvoiceFormat, outlet: 'A', device: '2', type: 'T');
  });
}
