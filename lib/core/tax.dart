/// GST engine. Money is integer paise, quantity is integer milli-units,
/// rates and discounts are basis points (1800 = 18.00%). No floating point.

/// Integer division rounded half up. Requires n >= 0 and d > 0.
int divRound(int n, int d) {
  if (n < 0 || d <= 0) {
    throw ArgumentError('divRound needs n >= 0 and d > 0');
  }
  return (2 * n + d) ~/ (2 * d);
}

enum Supply { intra, inter }

class LineIn {
  final int qtyMilli;
  final int ratePaise; // per billed unit
  final int gstRateBp;
  const LineIn({required this.qtyMilli, required this.ratePaise, required this.gstRateBp});
}

class LineOut {
  final int gross;
  final int discount;
  final int taxable;
  final int cgst;
  final int sgst;
  final int igst;
  const LineOut(this.gross, this.discount, this.taxable, this.cgst, this.sgst, this.igst);
  int get tax => cgst + sgst + igst;
  int get total => taxable + tax;
}

class InvoiceOut {
  final List<LineOut> lines;
  final int taxable;
  final int cgst;
  final int sgst;
  final int igst;
  final int totalBeforeRound;
  final int roundOff;
  final int grandTotal;
  const InvoiceOut(this.lines, this.taxable, this.cgst, this.sgst, this.igst,
      this.totalBeforeRound, this.roundOff, this.grandTotal);
}

InvoiceOut computeInvoice(
  List<LineIn> lines, {
  Supply supply = Supply.intra,
  int discountBp = 0,
  bool taxInclusive = false,
}) {
  if (discountBp < 0 || discountBp > 10000) {
    throw ArgumentError('discountBp out of range');
  }
  final out = <LineOut>[];
  for (final ln in lines) {
    if (ln.qtyMilli <= 0 || ln.ratePaise < 0 || ln.gstRateBp < 0) {
      throw ArgumentError('invalid line');
    }
    final gross = divRound(ln.qtyMilli * ln.ratePaise, 1000);
    final disc = divRound(gross * discountBp, 10000);
    final net = gross - disc;
    int taxable;
    int tax;
    if (taxInclusive) {
      taxable = divRound(net * 10000, 10000 + ln.gstRateBp);
      tax = net - taxable;
    } else {
      taxable = net;
      tax = divRound(taxable * ln.gstRateBp, 10000);
    }
    if (supply == Supply.intra) {
      final cgst = divRound(tax, 2);
      out.add(LineOut(gross, disc, taxable, cgst, tax - cgst, 0));
    } else {
      out.add(LineOut(gross, disc, taxable, 0, 0, tax));
    }
  }
  var taxable = 0, cgst = 0, sgst = 0, igst = 0;
  for (final l in out) {
    taxable += l.taxable;
    cgst += l.cgst;
    sgst += l.sgst;
    igst += l.igst;
  }
  final before = taxable + cgst + sgst + igst;
  final grand = divRound(before, 100) * 100;
  return InvoiceOut(out, taxable, cgst, sgst, igst, before, grand - before, grand);
}
