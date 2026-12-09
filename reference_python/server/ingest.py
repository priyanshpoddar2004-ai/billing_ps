"""Receives events uploaded by devices. Rule: a well-formed invoice that a customer already holds is ALWAYS
stored; anything suspicious becomes an open exception for the administrator, never a silent rejection."""
import json
from datetime import datetime
from decimal import Decimal

from core.numbering import DEFAULT_FORMAT, format_number
from core.tax import LineIn, compute_invoice

ACCEPTED, DUPLICATE, REJECTED = "ACCEPTED", "DUPLICATE", "REJECTED"


def _flag(conn, kind, device_id, event_id, ref, detail, now):
    conn.execute("INSERT INTO sync_exception(kind,device_id,event_id,ref,detail,created_at) VALUES (?,?,?,?,?,?)",
                 (kind, device_id, event_id, ref, detail, now))


def _insert(conn, table, row):
    cols = list(row)
    conn.execute(f"INSERT INTO {table}({','.join(cols)}) VALUES ({','.join('?' * len(cols))})", [row[c] for c in cols])


def ingest_batch(conn, device_id, events, now=None):
    """events: [{'event_id','seq','entity','payload'(dict)}]. Returns [(event_id, outcome)] in order.
    Each event is its own savepoint, so one bad event never blocks the others."""
    now = (now or datetime.now()).isoformat(timespec="seconds")
    dev = conn.execute("SELECT d.active, d.code, o.code FROM device d JOIN outlet o ON o.id=d.outlet_id WHERE d.id=?", (device_id,)).fetchone()
    if dev is None or not dev[0]:
        raise PermissionError("unknown or revoked device")
    device_code, outlet_code = dev[1], dev[2]
    fmt = (conn.execute("SELECT value FROM settings WHERE key='invoice_number_format'").fetchone() or [DEFAULT_FORMAT])[0]
    results = []
    conn.execute("BEGIN IMMEDIATE")
    try:
        conn.execute("INSERT OR IGNORE INTO device_sync_state(device_id,last_seq) VALUES (?,0)", (device_id,))
        for ev in events:
            eid = ev["event_id"]
            if conn.execute("SELECT 1 FROM sync_event WHERE event_id=?", (eid,)).fetchone():
                results.append((eid, DUPLICATE))
                continue
            conn.execute("SAVEPOINT ev")
            try:
                last_seq = conn.execute("SELECT last_seq FROM device_sync_state WHERE device_id=?", (device_id,)).fetchone()[0]
                if ev["seq"] != last_seq + 1:
                    _flag(conn, "SEQ_GAP", device_id, eid, str(ev["seq"]), f"expected seq {last_seq + 1}, got {ev['seq']}", now)
                if ev["entity"] == "invoice":
                    _store_invoice(conn, device_id, outlet_code, device_code, fmt, eid, ev["payload"], now)
                else:
                    raise ValueError(f"unsupported entity {ev['entity']}")
                conn.execute("INSERT INTO sync_event VALUES (?,?,?,?,?,?,?)", (eid, device_id, ev["seq"], ev["entity"], json.dumps(ev["payload"]), now, ACCEPTED))
                conn.execute("UPDATE device_sync_state SET last_seq=MAX(last_seq,?), last_sync_at=? WHERE device_id=?", (ev["seq"], now, device_id))
                conn.execute("RELEASE ev")
                results.append((eid, ACCEPTED))
            except Exception as e:                       # malformed: keep the raw event for the administrator
                conn.execute("ROLLBACK TO ev")
                conn.execute("RELEASE ev")
                _flag(conn, "MALFORMED_EVENT", device_id, eid, str(ev.get("seq")), f"{type(e).__name__}: {e}", now)
                conn.execute("INSERT OR IGNORE INTO sync_event VALUES (?,?,?,?,?,?,?)",
                             (eid, device_id, ev["seq"], ev.get("entity", "?"), json.dumps(ev.get("payload")), now, REJECTED))
                results.append((eid, REJECTED))
        conn.execute("COMMIT")
        return results
    except BaseException:
        conn.execute("ROLLBACK")
        raise


def _store_invoice(conn, device_id, outlet_code, device_code, fmt, eid, p, now):
    inv, lines, pays, moves = p["invoice"], p["lines"], p["payments"], p["movements"]
    if inv["device_id"] != device_id:
        _flag(conn, "DEVICE_MISMATCH", device_id, eid, inv["invoice_no"], "invoice says another device", now)
    # 1. series check: the number must belong to THIS device's own series and follow the previous serial.
    serial = int(inv["invoice_no"].rsplit("/", 1)[-1])
    expected = format_number(fmt, outlet_code, device_code, "T", inv["fy"], serial)
    if inv["invoice_no"] != expected:
        _flag(conn, "SERIES_VIOLATION", device_id, eid, inv["invoice_no"], f"expected a number like {expected}", now)
    prev = conn.execute("SELECT invoice_no FROM invoice WHERE device_id=? AND fy=? ORDER BY CAST(substr(invoice_no, -6) AS INTEGER) DESC LIMIT 1",
                        (device_id, inv["fy"])).fetchone()
    prev_serial = int(prev[0].rsplit("/", 1)[-1]) if prev else 0
    if serial != prev_serial + 1:
        _flag(conn, "NUMBER_GAP", device_id, eid, inv["invoice_no"], f"previous serial {prev_serial}, this {serial}", now)
    # 2. recompute totals with the same engine; compare, never overwrite.
    li = [LineIn(Decimal(l["qty_milli"]) / 1000, Decimal(l["rate_paise"]) / 100, Decimal(l["gst_rate_bp"]) / 100) for l in lines]
    calc = compute_invoice(li, inv["supply"], Decimal(inv["discount_bp"]) / 100)
    if int(calc.grand_total * 100) != inv["grand_total_paise"]:
        _flag(conn, "TOTAL_MISMATCH", device_id, eid, inv["invoice_no"], f"device {inv['grand_total_paise']} paise, server {int(calc.grand_total * 100)} paise", now)
    if sum(x["amount_paise"] for x in pays) != inv["grand_total_paise"]:
        _flag(conn, "PAYMENT_MISMATCH", device_id, eid, inv["invoice_no"], "payments do not add up to the invoice total", now)
    # 3. store. A duplicate number from another event cannot take the same slot: keep the raw event, flag it.
    if conn.execute("SELECT 1 FROM invoice WHERE fy=? AND invoice_no=?", (inv["fy"], inv["invoice_no"])).fetchone():
        _flag(conn, "DUPLICATE_NUMBER", device_id, eid, inv["invoice_no"], "number already used by another invoice; raw event kept", now)
        return
    _insert(conn, "invoice", inv)
    for l in lines: _insert(conn, "invoice_line", l)
    for x in pays: _insert(conn, "payment", x)
    for m in moves:
        _insert(conn, "stock_movement", m)
        bal = conn.execute("SELECT SUM(qty_base_milli) FROM stock_movement WHERE outlet_id=? AND sku_id=?", (m["outlet_id"], m["sku_id"])).fetchone()[0]
        if bal < 0:
            _flag(conn, "NEGATIVE_STOCK", device_id, eid, m["sku_id"], f"balance {bal} milli-units at outlet {m['outlet_id']}", now)
