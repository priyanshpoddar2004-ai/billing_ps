import sqlite3
from datetime import date, datetime
from decimal import Decimal as D
from pathlib import Path

import pytest

from core.billing import finalize_invoice
from core.numbering import DEFAULT_FORMAT, financial_year_code, format_number, validate_format
from core.tax import LineIn, compute_invoice

SCHEMA = (Path(__file__).parent.parent / "db" / "schema.sql").read_text()


# ---------- tax engine ----------
def test_intra_exclusive_basic():
    r = compute_invoice([LineIn(D("100"), D("62"), D("18"))])
    assert (r.taxable, r.cgst, r.sgst, r.igst) == (D("6200.00"), D("558.00"), D("558.00"), D("0.00"))
    assert r.grand_total == D("7316.00") and r.round_off == D("0.00")


def test_discount_and_round_off():
    r = compute_invoice([LineIn(D("100"), D("62"), D("18"))], discount_pct=D("3"))
    assert r.lines[0].discount == D("186.00") and r.taxable == D("6014.00")
    assert r.cgst == r.sgst == D("541.26")
    assert r.total_before_round == D("7096.52") and r.grand_total == D("7097.00") and r.round_off == D("0.48")


def test_inclusive_price():
    r = compute_invoice([LineIn(D("1"), D("1180"), D("18"))], tax_inclusive=True)
    assert r.taxable == D("1000.00") and r.cgst == D("90.00") and r.sgst == D("90.00") and r.grand_total == D("1180.00")


def test_inter_state_igst():
    r = compute_invoice([LineIn(D("1"), D("1000"), D("18"))], supply="INTER")
    assert r.igst == D("180.00") and r.cgst == r.sgst == D("0.00")


def test_decimal_quantity_and_odd_paise_split():
    r = compute_invoice([LineIn(D("12.5"), D("85"), D("18"))])   # 1062.50 taxable, tax 191.25
    assert r.taxable == D("1062.50")
    assert r.cgst + r.sgst == D("191.25")                       # split never loses a paisa


def test_mixed_rates_and_no_float():
    r = compute_invoice([LineIn(D("2"), D("100.10"), D("18")), LineIn(D("1"), D("50"), D("5"))])
    assert r.taxable == D("250.20")
    assert isinstance(r.grand_total, D)
    assert r.cgst + r.sgst + r.igst == D("36.04") + D("2.50")   # 18% of 200.20 = 36.036 -> 36.04


@pytest.mark.parametrize("bad", [LineIn(D("0"), D("1"), D("18")), LineIn(D("1"), D("-1"), D("18"))])
def test_invalid_lines_rejected(bad):
    with pytest.raises(ValueError):
        compute_invoice([bad])


# ---------- numbering ----------
def test_financial_year_boundary():
    assert financial_year_code(date(2027, 3, 31)) == "2627"
    assert financial_year_code(date(2027, 4, 1)) == "2728"
    assert financial_year_code(date(2026, 12, 6)) == "2627"


def test_format_and_length():
    n = format_number(DEFAULT_FORMAT, "A", "2", "T", "2627", 123)
    assert n == "A2T/2627/000123" and len(n) == 15


def test_format_rejects_bad_patterns():
    with pytest.raises(ValueError):
        validate_format("{outlet}{device}{type}/{fy}/{serial:8}", "A", "2", "T")   # too long
    with pytest.raises(ValueError):
        validate_format("{outlet}{device}{type}#{fy}/{serial:6}", "A", "2", "T")   # illegal character
    validate_format(DEFAULT_FORMAT, "A", "2", "T")


# ---------- database and billing ----------
@pytest.fixture
def db():
    c = sqlite3.connect(":memory:", isolation_level=None)
    c.executescript(SCHEMA)
    c.execute("INSERT INTO outlet VALUES ('o1','A','Barakar','19',1),('o2','B','Outlet B','19',1)")
    c.execute("INSERT INTO device VALUES ('d1','o1','2',1),('d2','o1','3',1),('d3','o2','1',1)")
    c.execute("INSERT INTO employee VALUES ('e1','Priya','BILLING',300),('e2','Manager','MANAGER',1000)")
    c.execute("INSERT INTO sku VALUES ('tmt12','TMT 12 mm','kg','kg',1000,'7214',1800,6200,1),('pipe','Pipe 6 m','pc','kg',10660,'7306',1800,240000,1)")
    return c


def sell(c, dev="d1", emp="e1", qty="10", sku="tmt12", disc="0", now=None):
    total_rs = compute_invoice([LineIn(D(qty), D({"tmt12": "62", "pipe": "2400"}[sku]), D("18"))], discount_pct=D(disc)).grand_total
    return finalize_invoice(c, device_id=dev, employee_id=emp, customer_id=None, items=[(sku, D(qty))],
                            payments=[("CASH", int(total_rs * 100))], discount_pct=D(disc), now=now or datetime(2026, 12, 6, 11, 0))


def test_numbers_consecutive_per_device_and_independent(db):
    assert [sell(db) for _ in range(3)] == ["A2T/2627/000001", "A2T/2627/000002", "A2T/2627/000003"]
    assert sell(db, dev="d2") == "A3T/2627/000001"       # other device, own series
    assert sell(db, dev="d3") == "B1T/2627/000001"       # other outlet


def test_series_resets_each_financial_year(db):
    sell(db, now=datetime(2027, 3, 31, 9, 0))
    assert sell(db, now=datetime(2027, 4, 1, 9, 0)) == "A2T/2728/000001"


def test_failed_save_consumes_no_number_and_leaves_no_rows(db):
    sell(db)
    with pytest.raises(ValueError):
        finalize_invoice(db, device_id="d1", employee_id="e1", customer_id=None, items=[("nosuch", D("1"))], payments=[], now=datetime(2026, 12, 6))
    with pytest.raises(ValueError):                       # payments do not match total
        finalize_invoice(db, device_id="d1", employee_id="e1", customer_id=None, items=[("tmt12", D("1"))], payments=[("CASH", 1)], now=datetime(2026, 12, 6))
    assert db.execute("SELECT COUNT(*) FROM invoice").fetchone()[0] == 1
    assert sell(db) == "A2T/2627/000002"                  # no gap


def test_discount_limit_enforced(db):
    with pytest.raises(PermissionError):
        sell(db, disc="5")                                # Priya limit is 3.00%
    assert sell(db, emp="e2", disc="5") == "A2T/2627/000001"


def test_finalized_records_are_immutable(db):
    sell(db)
    for sql in ("UPDATE invoice SET grand_total_paise=1", "DELETE FROM invoice", "UPDATE invoice_line SET qty_milli=1",
                "DELETE FROM invoice_line", "UPDATE stock_movement SET qty_base_milli=1", "DELETE FROM stock_movement",
                "UPDATE payment SET amount_paise=1", "DELETE FROM audit_log"):
        with pytest.raises(sqlite3.DatabaseError):
            db.execute(sql)


def test_series_cannot_be_rewound_or_skipped(db):
    sell(db); sell(db)
    for v in (0, 1, 5):
        with pytest.raises(sqlite3.DatabaseError):
            db.execute("UPDATE invoice_series SET last_serial=?", (v,))


def test_duplicate_invoice_number_rejected_by_database(db):
    sell(db)
    row = db.execute("SELECT * FROM invoice").fetchone()
    dup = list(row); dup[0] = "other-id"
    with pytest.raises(sqlite3.IntegrityError):
        db.execute("INSERT INTO invoice VALUES (" + ",".join("?" * len(dup)) + ")", dup)


def test_stock_is_ledger_sum_with_unit_conversion(db):
    db.execute("INSERT INTO stock_movement VALUES ('m0','o1','tmt12',100000,'OPENING','OPENING','x','d1','t')")
    sell(db, qty="12.5")                                   # 12.5 kg
    sell(db, sku="pipe", qty="2")                          # 2 pcs x 10.66 kg base each
    kg_milli = db.execute("SELECT SUM(qty_base_milli) FROM stock_movement WHERE sku_id='tmt12' AND outlet_id='o1'").fetchone()[0]
    assert kg_milli == 100000 - 12500
    assert db.execute("SELECT SUM(qty_base_milli) FROM stock_movement WHERE sku_id='pipe'").fetchone()[0] == -21320


def test_sale_movement_must_be_negative(db):
    with pytest.raises(sqlite3.IntegrityError):
        db.execute("INSERT INTO stock_movement VALUES ('m1','o1','tmt12',500,'SALE','INVOICE','x','d1','t')")


def test_each_invoice_queued_for_upload_and_audited(db):
    sell(db); sell(db)
    assert db.execute("SELECT COUNT(*) FROM outbox WHERE synced_at IS NULL").fetchone()[0] == 2
    assert db.execute("SELECT COUNT(*) FROM audit_log WHERE action='INVOICE_CREATED'").fetchone()[0] == 2


def test_number_format_is_a_setting(db):
    db.execute("INSERT INTO settings VALUES ('invoice_number_format','{outlet}{device}/{fy}/{serial:5}')")
    assert sell(db) == "A2/2627/00001"


def test_failure_after_number_taken_rolls_back_everything(db):
    sell(db)
    total = int(compute_invoice([LineIn(D("10"), D("62"), D("18"))]).grand_total * 100)
    with pytest.raises(sqlite3.IntegrityError):           # invalid payment method fails AFTER the serial was advanced
        finalize_invoice(db, device_id="d1", employee_id="e1", customer_id=None, items=[("tmt12", D("10"))],
                         payments=[("BARTER", total)], now=datetime(2026, 12, 6))
    assert db.execute("SELECT last_serial FROM invoice_series").fetchone()[0] == 1
    assert db.execute("SELECT COUNT(*) FROM stock_movement").fetchone()[0] == 1
    assert sell(db) == "A2T/2627/000002"
