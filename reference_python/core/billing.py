"""Reference implementation of 'finalize invoice' as ONE database transaction.
The Flutter app mirrors these steps; this version is runnable and tested here."""
import json
import uuid
from datetime import datetime
from decimal import ROUND_HALF_UP, Decimal

from .numbering import DEFAULT_FORMAT, financial_year_code, format_number
from .tax import LineIn, compute_invoice

DOC_TYPE_LETTER = {"GST_INVOICE": "T", "CREDIT_NOTE": "C", "RECEIPT": "R"}


def _rows(conn, sql, params=()):
    cur = conn.execute(sql, params)
    cols = [c[0] for c in cur.description]
    return [dict(zip(cols, r)) for r in cur.fetchall()]


def _paise(d: Decimal) -> int:
    return int((d * 100).to_integral_value())


def finalize_invoice(conn, *, device_id, employee_id, customer_id, items, payments,
                     discount_pct=Decimal("0"), supply="INTRA", now=None):
    """items: [(sku_id, Decimal qty)], payments: [(method, paise)]. Returns invoice number."""
    now = now or datetime.now()
    conn.execute("BEGIN IMMEDIATE")
    try:
        dev = conn.execute("SELECT d.id, d.code, d.active, o.id, o.code FROM device d JOIN outlet o ON o.id=d.outlet_id WHERE d.id=?", (device_id,)).fetchone()
        if not dev or not dev[2]:
            raise ValueError("device not registered or inactive")
        outlet_id, outlet_code, device_code = dev[3], dev[4], dev[1]
        emp = conn.execute("SELECT max_discount_bp FROM employee WHERE id=?", (employee_id,)).fetchone()
        if emp is None:
            raise ValueError("unknown employee")
        if int(discount_pct * 100) > emp[0]:
            raise PermissionError("discount above this employee's limit")
        if not items:
            raise ValueError("no items")
        fmt = (conn.execute("SELECT value FROM settings WHERE key='invoice_number_format'").fetchone() or [DEFAULT_FORMAT])[0]
        lines_in, sku_rows = [], []
        for sku_id, qty in items:
            if qty != qty.quantize(Decimal("0.001")):
                raise ValueError("quantity allows at most 3 decimals")
            r = conn.execute("SELECT id,name,unit,conv_milli,hsn,gst_rate_bp,price_paise,active FROM sku WHERE id=?", (sku_id,)).fetchone()
            if r is None or not r[7]:
                raise ValueError(f"unknown or inactive sku {sku_id}")
            sku_rows.append((r, qty))
            lines_in.append(LineIn(qty, Decimal(r[6]) / 100, Decimal(r[5]) / 100, r[4]))
        inv = compute_invoice(lines_in, supply, discount_pct)
        if sum(p for _, p in payments) != _paise(inv.grand_total):
            raise ValueError("payments must equal the invoice total")
        fy = financial_year_code(now.date())
        conn.execute("INSERT OR IGNORE INTO invoice_series(device_id,doc_type,fy,last_serial) VALUES (?,?,?,0)", (device_id, "GST_INVOICE", fy))
        serial = conn.execute("SELECT last_serial FROM invoice_series WHERE device_id=? AND doc_type='GST_INVOICE' AND fy=?", (device_id, fy)).fetchone()[0] + 1
        number = format_number(fmt, outlet_code, device_code, DOC_TYPE_LETTER["GST_INVOICE"], fy, serial)
        conn.execute("UPDATE invoice_series SET last_serial=? WHERE device_id=? AND doc_type='GST_INVOICE' AND fy=?", (serial, device_id, fy))
        inv_id, ts = str(uuid.uuid4()), now.isoformat(timespec="seconds")
        conn.execute("INSERT INTO invoice VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (
            inv_id, number, fy, "GST_INVOICE", outlet_id, device_id, employee_id, customer_id, supply, int(discount_pct * 100),
            _paise(inv.taxable), _paise(inv.cgst), _paise(inv.sgst), _paise(inv.igst), _paise(inv.round_off), _paise(inv.grand_total), ts))
        for (r, qty), lo in zip(sku_rows, inv.lines):
            conn.execute("INSERT INTO invoice_line VALUES (?,?,?,?,?,?,?,?,?,?,?,?)", (
                str(uuid.uuid4()), inv_id, r[0], r[1], r[2], r[4], int(qty * 1000), r[6], r[5],
                _paise(lo.discount), _paise(lo.taxable), _paise(lo.cgst + lo.sgst + lo.igst)))
            base_milli = int((qty * r[3]).to_integral_value(ROUND_HALF_UP))   # qty * conv_milli/1000 base units, in milli-units
            conn.execute("INSERT INTO stock_movement VALUES (?,?,?,?,?,?,?,?,?)", (
                str(uuid.uuid4()), outlet_id, r[0], -base_milli, "SALE", "INVOICE", inv_id, device_id, ts))
        for method, amt in payments:
            conn.execute("INSERT INTO payment VALUES (?,?,?,?)", (str(uuid.uuid4()), inv_id, method, amt))
        payload = {
            "invoice": _rows(conn, "SELECT * FROM invoice WHERE id=?", (inv_id,))[0],
            "lines": _rows(conn, "SELECT * FROM invoice_line WHERE invoice_id=?", (inv_id,)),
            "payments": _rows(conn, "SELECT * FROM payment WHERE invoice_id=?", (inv_id,)),
            "movements": _rows(conn, "SELECT * FROM stock_movement WHERE source_type='INVOICE' AND source_id=?", (inv_id,)),
        }
        conn.execute("INSERT INTO outbox(event_id,entity,entity_id,payload,created_at) VALUES (?,?,?,?,?)",
                     (str(uuid.uuid4()), "invoice", inv_id, json.dumps(payload), ts))
        conn.execute("INSERT INTO audit_log(at,actor,action,entity,entity_id,detail) VALUES (?,?,?,?,?,?)", (ts, employee_id, "INVOICE_CREATED", "invoice", inv_id, number))
        conn.execute("COMMIT")
        return number
    except BaseException:
        conn.execute("ROLLBACK")
        raise
