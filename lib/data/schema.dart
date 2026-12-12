// Local (SQLite) schema. Money = integer paise, quantity = integer milli-units.
// Mirrors reference_python/db/schema.sql (which is covered by tests) plus the category tables.
const List<String> localSchema = [
  '''CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)''',
  '''CREATE TABLE outlet (id TEXT PRIMARY KEY, code TEXT NOT NULL UNIQUE, name TEXT NOT NULL, state_code TEXT NOT NULL, active INTEGER NOT NULL DEFAULT 1)''',
  '''CREATE TABLE device (id TEXT PRIMARY KEY, outlet_id TEXT NOT NULL REFERENCES outlet(id), code TEXT NOT NULL, active INTEGER NOT NULL DEFAULT 1, UNIQUE(outlet_id, code))''',
  '''CREATE TABLE employee (id TEXT PRIMARY KEY, name TEXT NOT NULL, role TEXT NOT NULL, max_discount_bp INTEGER NOT NULL DEFAULT 0)''',
  '''CREATE TABLE customer (id TEXT PRIMARY KEY, name TEXT NOT NULL, phone TEXT, gstin TEXT, state_code TEXT)''',
  '''CREATE TABLE sku (
  id TEXT PRIMARY KEY, name TEXT NOT NULL, unit TEXT NOT NULL, base_unit TEXT NOT NULL,
  conv_milli INTEGER NOT NULL DEFAULT 1000,      -- 1 billed unit = conv_milli/1000 base units
  hsn TEXT NOT NULL, gst_rate_bp INTEGER NOT NULL, -- 1800 = 18.00 percent
  price_paise INTEGER NOT NULL CHECK (price_paise >= 0), active INTEGER NOT NULL DEFAULT 1)''',
  '''CREATE TABLE category (id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE, parent_id TEXT REFERENCES category(id), sort_order INTEGER NOT NULL DEFAULT 0)''',
  '''CREATE TABLE sku_category (sku_id TEXT PRIMARY KEY REFERENCES sku(id), category_id TEXT NOT NULL REFERENCES category(id))''',
  '''CREATE TABLE invoice_series (
  device_id TEXT NOT NULL REFERENCES device(id), doc_type TEXT NOT NULL, fy TEXT NOT NULL,
  last_serial INTEGER NOT NULL DEFAULT 0 CHECK (last_serial >= 0),
  PRIMARY KEY (device_id, doc_type, fy))''',
  '''CREATE TABLE invoice (
  id TEXT PRIMARY KEY, invoice_no TEXT NOT NULL, fy TEXT NOT NULL, doc_type TEXT NOT NULL,
  outlet_id TEXT NOT NULL REFERENCES outlet(id), device_id TEXT NOT NULL REFERENCES device(id),
  employee_id TEXT NOT NULL REFERENCES employee(id), customer_id TEXT REFERENCES customer(id),
  supply TEXT NOT NULL CHECK (supply IN ('INTRA','INTER')), discount_bp INTEGER NOT NULL DEFAULT 0,
  taxable_paise INTEGER NOT NULL, cgst_paise INTEGER NOT NULL, sgst_paise INTEGER NOT NULL, igst_paise INTEGER NOT NULL,
  round_off_paise INTEGER NOT NULL, grand_total_paise INTEGER NOT NULL,
  created_at TEXT NOT NULL, UNIQUE (fy, invoice_no))''',
  '''CREATE TABLE invoice_line (
  id TEXT PRIMARY KEY, invoice_id TEXT NOT NULL REFERENCES invoice(id), sku_id TEXT NOT NULL REFERENCES sku(id),
  name_snapshot TEXT NOT NULL, unit_snapshot TEXT NOT NULL, hsn TEXT NOT NULL,
  qty_milli INTEGER NOT NULL CHECK (qty_milli > 0), rate_paise INTEGER NOT NULL, gst_rate_bp INTEGER NOT NULL,
  discount_paise INTEGER NOT NULL, taxable_paise INTEGER NOT NULL, tax_paise INTEGER NOT NULL)''',
  '''CREATE TABLE payment (
  id TEXT PRIMARY KEY, invoice_id TEXT NOT NULL REFERENCES invoice(id),
  method TEXT NOT NULL CHECK (method IN ('CASH','UPI','BANK','CREDIT')), amount_paise INTEGER NOT NULL CHECK (amount_paise > 0))''',
  '''CREATE TABLE stock_movement (
  id TEXT PRIMARY KEY, outlet_id TEXT NOT NULL REFERENCES outlet(id), sku_id TEXT NOT NULL REFERENCES sku(id),
  qty_base_milli INTEGER NOT NULL CHECK (qty_base_milli <> 0),
  movement_type TEXT NOT NULL CHECK (movement_type IN ('OPENING','PURCHASE','SALE','SALE_RETURN','PURCHASE_RETURN','TRANSFER_OUT','TRANSFER_IN','TRANSIT_LOSS','ADJUSTMENT')),
  source_type TEXT NOT NULL, source_id TEXT NOT NULL, device_id TEXT NOT NULL REFERENCES device(id), created_at TEXT NOT NULL,
  CHECK ((movement_type = 'SALE' AND qty_base_milli < 0) OR (movement_type = 'SALE_RETURN' AND qty_base_milli > 0) OR movement_type NOT IN ('SALE','SALE_RETURN')))''',
  '''CREATE TABLE audit_log (id INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT NOT NULL, actor TEXT NOT NULL, action TEXT NOT NULL, entity TEXT NOT NULL, entity_id TEXT NOT NULL, detail TEXT)''',
  '''CREATE TABLE outbox (seq INTEGER PRIMARY KEY AUTOINCREMENT, event_id TEXT NOT NULL UNIQUE, entity TEXT NOT NULL, entity_id TEXT NOT NULL, payload TEXT NOT NULL, created_at TEXT NOT NULL, synced_at TEXT)''',
  '''CREATE TRIGGER invoice_no_update BEFORE UPDATE ON invoice BEGIN SELECT RAISE(ABORT, 'invoices are immutable'); END''',
  '''CREATE TRIGGER invoice_no_delete BEFORE DELETE ON invoice BEGIN SELECT RAISE(ABORT, 'invoices cannot be deleted'); END''',
  '''CREATE TRIGGER line_no_update BEFORE UPDATE ON invoice_line BEGIN SELECT RAISE(ABORT, 'invoice lines are immutable'); END''',
  '''CREATE TRIGGER line_no_delete BEFORE DELETE ON invoice_line BEGIN SELECT RAISE(ABORT, 'invoice lines cannot be deleted'); END''',
  '''CREATE TRIGGER pay_no_update BEFORE UPDATE ON payment BEGIN SELECT RAISE(ABORT, 'payments are immutable'); END''',
  '''CREATE TRIGGER pay_no_delete BEFORE DELETE ON payment BEGIN SELECT RAISE(ABORT, 'payments cannot be deleted'); END''',
  '''CREATE TRIGGER stock_no_update BEFORE UPDATE ON stock_movement BEGIN SELECT RAISE(ABORT, 'stock movements are immutable'); END''',
  '''CREATE TRIGGER stock_no_delete BEFORE DELETE ON stock_movement BEGIN SELECT RAISE(ABORT, 'stock movements cannot be deleted'); END''',
  '''CREATE TRIGGER audit_no_update BEFORE UPDATE ON audit_log BEGIN SELECT RAISE(ABORT, 'audit log is append-only'); END''',
  '''CREATE TRIGGER audit_no_delete BEFORE DELETE ON audit_log BEGIN SELECT RAISE(ABORT, 'audit log is append-only'); END''',
  '''CREATE TRIGGER series_forward_only BEFORE UPDATE ON invoice_series WHEN NEW.last_serial <> OLD.last_serial + 1 BEGIN SELECT RAISE(ABORT, 'series must advance by exactly 1'); END''',
];
