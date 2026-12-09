"""GST calculation engine. All money uses Decimal, never float.
Rates come from data (tax_rule table), never from code."""
from dataclasses import dataclass
from decimal import Decimal, ROUND_HALF_UP

PAISE = Decimal("0.01")
RUPEE = Decimal("1")


def q(x: Decimal) -> Decimal:
    return x.quantize(PAISE, rounding=ROUND_HALF_UP)


@dataclass(frozen=True)
class LineIn:
    qty: Decimal
    rate: Decimal          # per billed unit
    gst_rate: Decimal      # percent, for example Decimal("18")
    hsn: str = ""


@dataclass(frozen=True)
class LineOut:
    gross: Decimal
    discount: Decimal
    taxable: Decimal
    cgst: Decimal
    sgst: Decimal
    igst: Decimal
    total: Decimal         # taxable + all tax


@dataclass(frozen=True)
class InvoiceOut:
    lines: list
    taxable: Decimal
    cgst: Decimal
    sgst: Decimal
    igst: Decimal
    total_before_round: Decimal
    round_off: Decimal
    grand_total: Decimal


def compute_invoice(lines, supply="INTRA", discount_pct=Decimal("0"), tax_inclusive=False) -> InvoiceOut:
    """supply: INTRA (CGST+SGST) or INTER (IGST). discount_pct applies to every line before tax."""
    if supply not in ("INTRA", "INTER"):
        raise ValueError("supply must be INTRA or INTER")
    if not (Decimal("0") <= discount_pct <= Decimal("100")):
        raise ValueError("discount_pct out of range")
    out = []
    for ln in lines:
        if ln.qty <= 0 or ln.rate < 0 or ln.gst_rate < 0:
            raise ValueError("invalid line")
        gross = q(ln.qty * ln.rate)
        disc = q(gross * discount_pct / Decimal(100))
        net = gross - disc
        if tax_inclusive:
            taxable = q(net * Decimal(100) / (Decimal(100) + ln.gst_rate))
            tax = net - taxable
        else:
            taxable = net
            tax = q(taxable * ln.gst_rate / Decimal(100))
        if supply == "INTRA":
            cgst = q(tax / 2)
            sgst = tax - cgst
            igst = Decimal("0.00")
        else:
            cgst = sgst = Decimal("0.00")
            igst = tax
        out.append(LineOut(gross, disc, taxable, cgst, sgst, igst, taxable + tax))
    taxable = sum((l.taxable for l in out), Decimal("0.00"))
    cgst = sum((l.cgst for l in out), Decimal("0.00"))
    sgst = sum((l.sgst for l in out), Decimal("0.00"))
    igst = sum((l.igst for l in out), Decimal("0.00"))
    before = taxable + cgst + sgst + igst
    grand = before.quantize(RUPEE, rounding=ROUND_HALF_UP).quantize(PAISE)
    return InvoiceOut(out, taxable, cgst, sgst, igst, before, grand - before, grand)
