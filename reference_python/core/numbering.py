"""Invoice-number formatting. The pattern is a setting, so it can change if the CA advises."""
import re
from datetime import date

DEFAULT_FORMAT = "{outlet}{device}{type}/{fy}/{serial:6}"
MAX_LEN = 16
_PLACEHOLDER = re.compile(r"\{(\w+)(?::(\d+))?\}")
_ALLOWED = re.compile(r"^[A-Za-z0-9/-]+$")


def financial_year_code(d: date) -> str:
    """FY starts 1 April. 2026-12-06 -> '2627'."""
    start = d.year if d.month >= 4 else d.year - 1
    return f"{start % 100:02d}{(start + 1) % 100:02d}"


def format_number(fmt: str, outlet: str, device: str, doc_type: str, fy: str, serial: int) -> str:
    values = {"outlet": outlet, "device": device, "type": doc_type, "fy": fy, "serial": serial}

    def sub(m):
        key, width = m.group(1), int(m.group(2) or 0)
        if key not in values:
            raise ValueError(f"unknown placeholder {key!r}")
        return str(values[key]).zfill(width) if key == "serial" else str(values[key])

    s = _PLACEHOLDER.sub(sub, fmt)
    if len(s) > MAX_LEN:
        raise ValueError(f"invoice number {s!r} exceeds {MAX_LEN} characters")
    if not _ALLOWED.match(s):
        raise ValueError(f"invoice number {s!r} has characters other than letters, digits, '-' and '/'")
    return s


def validate_format(fmt: str, outlet: str, device: str, doc_type: str) -> None:
    """Reject a pattern that could ever produce an illegal number (checked with the largest serial)."""
    format_number(fmt, outlet, device, doc_type, "2627", 999999)
