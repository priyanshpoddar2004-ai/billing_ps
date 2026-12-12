/// Parses a quantity typed by staff ("2", "12.5", "0.250") into milli-units.
/// Returns null when the text is not a positive number with at most 3 decimals.
int? parseQtyMilli(String text) {
  final m = RegExp(r'^(\d+)(?:\.(\d{1,3}))?$').firstMatch(text.trim());
  if (m == null) return null;
  final whole = int.parse(m.group(1)!);
  final frac = int.parse((m.group(2) ?? '0').padRight(3, '0'));
  final v = whole * 1000 + frac;
  return v > 0 ? v : null;
}

/// 12500 -> "12.5", 2000 -> "2", 250 -> "0.25"
String formatQty(int milli) {
  final whole = milli ~/ 1000;
  final frac = (milli % 1000).toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
  return frac.isEmpty ? '$whole' : '$whole.$frac';
}

/// 73160 -> "731.60"; negative values keep the sign: -48 -> "-0.48"
String formatMoney(int paise) {
  final neg = paise < 0;
  final a = paise.abs();
  final s = '${a ~/ 100}.${(a % 100).toString().padLeft(2, '0')}';
  return neg ? '-$s' : s;
}

/// Parses an amount typed in rupees ("62", "62.5", "1250.75") into paise. Zero is allowed.
int? parseMoneyPaise(String text) {
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(text.trim());
  if (m == null) return null;
  return int.parse(m.group(1)!) * 100 + int.parse((m.group(2) ?? '0').padRight(2, '0'));
}
