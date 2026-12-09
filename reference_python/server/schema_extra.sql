-- Server-side additions. The invoice, invoice_line, payment, stock_movement tables are the same as the device schema.
CREATE TABLE sync_event (
  event_id TEXT PRIMARY KEY, device_id TEXT NOT NULL, seq INTEGER NOT NULL, entity TEXT NOT NULL,
  payload TEXT NOT NULL, received_at TEXT NOT NULL, outcome TEXT NOT NULL);
CREATE UNIQUE INDEX sync_event_device_seq ON sync_event(device_id, seq);
CREATE TABLE sync_exception (
  id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, device_id TEXT NOT NULL, event_id TEXT,
  ref TEXT, detail TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'OPEN', created_at TEXT NOT NULL);
CREATE TABLE device_sync_state (device_id TEXT PRIMARY KEY, last_seq INTEGER NOT NULL DEFAULT 0, last_sync_at TEXT);
CREATE TRIGGER sync_event_no_update BEFORE UPDATE ON sync_event BEGIN SELECT RAISE(ABORT, 'sync events are immutable'); END;
CREATE TRIGGER sync_event_no_delete BEFORE DELETE ON sync_event BEGIN SELECT RAISE(ABORT, 'sync events cannot be deleted'); END;
