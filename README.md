# PRAHLAD STORES billing (billing_ps)

Offline-first multi-outlet GST billing for Prahlad Stores: Flutter app (Android), SQLite on every device, PostgreSQL and a REST API on the server.

## Status

Phase 3 (core billing) is in progress.

| Part | State |
| --- | --- |
| reference_python/ | Tested reference of the core rules: GST engine, invoice numbering, immutable ledger schema, atomic invoice save, and server-side sync ingest (idempotent, flags problems instead of dropping invoices). 33 tests. |
| lib/core/ | Dart port of the tax engine and invoice numbering, with unit tests in test/. First compiled and run by CI on GitHub. |
| Flutter UI and local database | Not started. |
| Backend API and PostgreSQL | Not started (the ingest rules are done and tested in reference_python/server/). |
| Change feed (master data to devices) | Not started. |

## Decisions

- One GSTIN, every sale is a GST tax invoice (no non-GST receipts).
- One invoice series per device, for example A2T/2627/000123. The format is a setting, awaiting the CA's confirmation.
- E-invoicing is out of scope for now.
- Money is stored as integer paise, quantities as integer milli-units, rates in basis points. No floating point.

## CI

.github/workflows/ci.yml runs the Python tests, then flutter analyze, flutter test, and builds a debug APK that is attached to each run as an artifact.
