import json
import sqlite3
from datetime import datetime
from decimal import Decimal as D
from pathlib import Path

import pytest

from core.billing import finalize_invoice
from core.tax import LineIn, compute_invoice
from server.ingest import ACCEPTED, DUPLICATE, REJECTED, ingest_batch

ROOT = Path(__file__).parent.parent
SCHEMA = (ROOT / "db" / "schema.sql").read_text()
EXTRA = (ROOT / "server" / "schema_extra.sql").read_text()
MASTER = """
INSERT INTO outlet VALUES ('o1','A','Barakar','19',1),('o2','B','Outlet B','19',1);
INSERT INTO device VALUES ('d1','o1','2',1),('d2','o1','3',1),('d3','o2','1',1);
INSERT INTO employee VALUES ('e1','Priya','BILLING',300);
INSERT INTO sku VALUES ('tmt12','TMT 12 mm','kg','kg',1000,'7214',1800,6200,1);
"""


def make_db(server=False):
    c = sqlite3.connect(":memory:", isolation_level=None)
    c.executescript(SCHEMA + (EXTRA if server else ""))
    c.executescript(MASTER)
    return c


@pytest.fixture
def dev():
    return make_db()


@pytest.fixture
def srv():
    return make_db(server=True)


def sell(c, device="d1", qty="10"):
    total = compute_invoice([LineIn(D(qty), D("62"), D("18"))]).grand_total
    return finalize_invoice(c, device_id=device, employee_id="e1", customer_id=None, items=[("tmt12", D(qty))],
                            payments=[("CASH", int(total * 100))], now=datetime(2026, 12, 6, 10, 0))


def events(c):
    return [{"event_id": e, "seq": s, "entity": ent, "payload": json.loads(p)}
            for s, e, ent, p in c.execute("SELECT seq,event_id,entity,payload FROM outbox ORDER BY seq")]


def kinds(s):
    return sorted(k for (k,) in s.execute("SELECT kind FROM sync_exception"))


def count(s, t):
    return s.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0]


def test_roundtrip_matches_device(dev, srv):
    for _ in range(3): sell(dev)
    res = ingest_batch(srv, "d1", events(dev))
    assert [r[1] for r in res] == [ACCEPTED] * 3
    q = "SELECT invoice_no, grand_total_paise FROM invoice ORDER BY invoice_no"
    assert srv.execute(q).fetchall() == dev.execute(q).fetchall()
    sq = "SELECT SUM(qty_base_milli) FROM stock_movement"
    assert srv.execute(sq).fetchone() == dev.execute(sq).fetchone()
    assert kinds(srv) == ["NEGATIVE_STOCK"] * 3        # no opening stock in this test, so each sale drives stock negative


def test_upload_is_idempotent(dev, srv):
    for _ in range(2): sell(dev)
    ev = events(dev)
    ingest_batch(srv, "d1", ev)
    again = ingest_batch(srv, "d1", ev)
    assert [r[1] for r in again] == [DUPLICATE] * 2
    assert count(srv, "invoice") == 2 and count(srv, "payment") == 2


def test_interrupted_upload_resumes_without_duplicates(dev, srv):
    for _ in range(3): sell(dev)
    ev = events(dev)
    ingest_batch(srv, "d1", ev[:2])                      # connection died after two
    res = ingest_batch(srv, "d1", ev)                    # device resends everything it has not seen confirmed
    assert [r[1] for r in res] == [DUPLICATE, DUPLICATE, ACCEPTED]
    assert count(srv, "invoice") == 3
    assert "SEQ_GAP" not in kinds(srv) and "NUMBER_GAP" not in kinds(srv)


def test_missing_event_is_flagged_but_everything_received_is_stored(dev, srv):
    for _ in range(3): sell(dev)
    ev = events(dev)
    ingest_batch(srv, "d1", [ev[0], ev[2]])
    assert count(srv, "invoice") == 2
    assert {"SEQ_GAP", "NUMBER_GAP"} <= set(kinds(srv))


def test_tampered_total_is_flagged_not_overwritten(dev, srv):
    sell(dev)
    ev = events(dev)
    ev[0]["payload"]["invoice"]["grand_total_paise"] += 100
    ingest_batch(srv, "d1", ev)
    assert "TOTAL_MISMATCH" in kinds(srv)
    assert srv.execute("SELECT grand_total_paise FROM invoice").fetchone()[0] == ev[0]["payload"]["invoice"]["grand_total_paise"]


def test_foreign_series_number_is_flagged_and_original_untouched(dev, srv):
    sell(dev, "d1")
    d2 = make_db()
    sell(d2, "d2")
    ingest_batch(srv, "d1", events(dev))
    forged = events(d2)
    forged[0]["payload"]["invoice"]["invoice_no"] = "A2T/2627/000001"      # claims d1's number
    ingest_batch(srv, "d2", forged)
    assert {"SERIES_VIOLATION", "DUPLICATE_NUMBER"} <= set(kinds(srv))
    assert count(srv, "invoice") == 1
    assert srv.execute("SELECT device_id FROM invoice").fetchone()[0] == "d1"
    assert srv.execute("SELECT outcome FROM sync_event WHERE device_id='d2'").fetchone()[0] == ACCEPTED   # raw event kept


def test_revoked_or_unknown_device_is_refused(dev, srv):
    sell(dev)
    srv.execute("UPDATE device SET active=0 WHERE id='d1'")
    with pytest.raises(PermissionError):
        ingest_batch(srv, "d1", events(dev))
    with pytest.raises(PermissionError):
        ingest_batch(srv, "nope", events(dev))
    assert count(srv, "invoice") == 0


def test_malformed_event_does_not_block_the_rest(dev, srv):
    for _ in range(3): sell(dev)
    ev = events(dev)
    del ev[1]["payload"]["lines"]
    res = ingest_batch(srv, "d1", ev)
    assert [r[1] for r in res] == [ACCEPTED, REJECTED, ACCEPTED]
    assert count(srv, "invoice") == 2
    assert "MALFORMED_EVENT" in kinds(srv)
    assert srv.execute("SELECT COUNT(*) FROM sync_event WHERE outcome='REJECTED'").fetchone()[0] == 1   # raw event kept


def test_two_devices_one_outlet_have_separate_series_and_combined_stock(srv):
    d1, d2 = make_db(), make_db()
    sell(d1, "d1", "5"); sell(d2, "d2", "7")
    ingest_batch(srv, "d1", events(d1)); ingest_batch(srv, "d2", events(d2))
    assert sorted(r[0] for r in srv.execute("SELECT invoice_no FROM invoice")) == ["A2T/2627/000001", "A3T/2627/000001"]
    assert srv.execute("SELECT SUM(qty_base_milli) FROM stock_movement WHERE outlet_id='o1'").fetchone()[0] == -12000


def test_negative_stock_flagged_when_devices_oversell(srv):
    srv.execute("INSERT INTO stock_movement VALUES ('open','o1','tmt12',10000,'OPENING','OPENING','x','d1','t')")
    d1, d2 = make_db(), make_db()
    sell(d1, "d1", "8"); sell(d2, "d2", "8")             # both sold 8 kg of the 10 kg that existed
    ingest_batch(srv, "d1", events(d1)); ingest_batch(srv, "d2", events(d2))
    assert kinds(srv) == ["NEGATIVE_STOCK"]
    assert count(srv, "invoice") == 2                    # both sales stand
