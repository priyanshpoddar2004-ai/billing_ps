/// Invoice-number formatting. The pattern is a setting so it can change if the CA advises.
/// Placeholders: {outlet} {device} {type} {fy} {serial:N} (serial left-padded with zeros to N).
const String defaultInvoiceFormat = '{outlet}{device}{type}/{fy}/{serial:6}';
const int maxInvoiceNumberLength = 16;

final RegExp _placeholder = RegExp(r'\{(\w+)(?::(\d+))?\}');
final RegExp _allowed = RegExp(r'^[A-Za-z0-9/-]+$');

/// Financial year starts 1 April. 2026-12-06 gives '2627'.
String financialYearCode(DateTime d) {
  final start = d.month >= 4 ? d.year : d.year - 1;
  String two(int y) => (y % 100).toString().padLeft(2, '0');
  return two(start) + two(start + 1);
}

String formatInvoiceNumber(
  String format, {
  required String outlet,
  required String device,
  required String type,
  required String fy,
  required int serial,
}) {
  final s = format.replaceAllMapped(_placeholder, (m) {
    final key = m[1]!;
    final width = m[2] == null ? 0 : int.parse(m[2]!);
    switch (key) {
      case 'outlet':
        return outlet;
      case 'device':
        return device;
      case 'type':
        return type;
      case 'fy':
        return fy;
      case 'serial':
        return serial.toString().padLeft(width, '0');
      default:
        throw ArgumentError('unknown placeholder $key');
    }
  });
  if (s.length > maxInvoiceNumberLength) {
    throw ArgumentError('invoice number $s exceeds $maxInvoiceNumberLength characters');
  }
  if (!_allowed.hasMatch(s)) {
    throw ArgumentError("invoice number $s has characters other than letters, digits, '-' and '/'");
  }
  return s;
}

/// Rejects a pattern that could ever produce an illegal number (checked with the largest serial).
void validateInvoiceFormat(String format,
    {required String outlet, required String device, required String type}) {
  formatInvoiceNumber(format, outlet: outlet, device: device, type: type, fy: '2627', serial: 999999);
}
