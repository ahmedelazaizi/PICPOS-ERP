# Security batch A report

Tree: `D:\PICPOS-lanes\sec-a` (branch `lane/sec-a`, base `fe61743d`). Nothing committed.

## A. Line tax dropped by a direct request (`pos_tax_toggle`)

### What was found (confirmed, not just claimed)
- `POST /api/sales` (`ApiSalesHandler.postSale`) checks only `sales_create`, then the price/discount guard
  (`server_price_discount_guard.dart`, which never looks at tax) and `_verifySaleTotals`.
- `_verifySaleTotals` -> `computeServerInvoiceMath` recomputes totals, but with the **client's own** `taxRate`
  per line (`server_invoice_math.dart:53`). The only server-side tax fact used is the product tax-exempt flag.
  `Products.taxRate` and `pos_default_tax_rate` are not consulted on this path. So the recomputation is
  self-consistent with whatever rate the body states, and `totals_mismatch` cannot catch a zeroed rate
  when `tax`, `taxAmount` and `total` are zeroed consistently.
- `pos_tax_toggle` is enforced only in the UI (`picpos_cart_permissions.dart`, `cart_totals_panel.dart`).
  The sales-invoice form's per-line tax override (`lib/core/tax/line_tax_rate_override.dart`, documented as an
  owner-approved exception) has **no** permission at all.
- `/api/m1/pos/sales` was not traced (the map flagged it as unverified); I did not check it.

### Decisive test: `test/integration/api_sale_tax_toggle_guard_test.dart`
Pattern copied from `test/integration/api_sale_price_discount_guard_test.dart` (in-memory `AppDatabase.forTesting()`,
`ApiSalesHandler.postSale` called with a user context). User has only `sales_create`; product tax 16%, price 100.

| Case | Observed |
|---|---|
| Honest line (`taxRate` 16, tax 16, total 116) | 200, stored with tax 16 |
| `taxRate: 0`, `taxAmount: 0`, `tax: 0`, `total: 100`, no `pos_tax_toggle` | **200, stored with tax 0.0 / total 100.0** (gap confirmed) |
| Same body, user holds `pos_tax_toggle` | 200, tax 0 (as designed; passes trivially because no guard exists) |

Verbatim probe output: `PROBE status=200 ... invoices=[tax=0.0 total=100.0]`.

### Action taken: no fix, test left skipped
Fixing it safely is outside the allowed scope:
- There is no reference rate on the host. A check against `Products.taxRate` or `pos_default_tax_rate` has two
  candidates and I could not confirm which one the desktop POS, the phone POS (`mobile_pos` sends the product
  `taxRate`) and the rep app each treat as canonical.
- Gating "rate lower than reference" on `pos_tax_toggle` would also reject the sales-invoice form's legitimate
  per-line override for sales-only users, a behaviour change for an existing flow. A new permission code is
  forbidden, and granting or changing existing permissions is forbidden.

The failing assertion is kept as a skipped test (`skip:` with the reason). The honest-sale test and the
`pos_tax_toggle` holder test pass.

What is needed: an owner decision on which permission authorises a line-tax override (`pos_tax_toggle` for POS
only, or a new code for the invoice form), and a canonical reference rate (`Products.taxRate`, with
`pos_default_tax_rate` as the fallback). Then, in `api_sales_post_support.dart` `_verifySaleTotals`, reject
(403, a stable code such as `tax_override_not_permitted`) any line whose rate is below the reference unless the
user holds the permission or the line is tax-exempt. That is roughly 30–40 lines in one file plus audit logging.
Check the `/api/m1/pos/sales` path and the rep/phone clients first. Un-skip the test with the fix.

## B. Fail-closed cloud DB password

### Changed
- `server/lib/picpos_cloud.dart`: `CloudConfig.dbPassword` no longer falls back to a literal. A missing or empty
  `DB_PASSWORD` throws `StateError` with a clear message. A placeholder value is used only when
  `PICPOS_ALLOW_DEV_DEFAULTS=true` (new getter `allowDevDefaults`, exact string `true`).
- `server/bin/server.dart`: the password is resolved once, before the DB retry loop. Without that, the throw
  would have been swallowed and retried for 60 s. A missing password now logs `[config] FATAL` and exits 78 like
  the other config errors. A warning is logged when dev defaults are on.
- Docs: `server/README.md` and `docs/ops/CLOUD-SERVER-DEPLOY.md` (one line each).
- The placeholder value is not written in this report or in any message.

### Note on `tokenSecret`
The brief says `tokenSecret` fails clearly. It does not: when missing or short it logs a warning and generates a
random secret (sessions reset on restart). I did not change it; it is not a literal secret, only a restart
hazard. The deploy doc already states this.

### Things that launch or configure the server (text check only; nothing was run against PG)
- `docker/docker-compose.yml` sets `DB_PASSWORD` explicitly (test-only value). OK.
- `tool/pg/run_pg_suite.ps1`, `tool/qa/run_full_gate.ps1`, `server/test/support/harness.dart` and
  `server/test/e2e/support/e2e_server.dart` use `TEST_DB_PASSWORD` and open the database directly. They never
  call `CloudConfig.dbPassword`, so they are unaffected.
- No `.github/workflows` file launches the server.
- Existing `CloudConfig` tests never read `dbPassword`.

### Tests
`server/test/cloud_config_db_password_test.dart` (7 tests): missing throws, empty throws, message names both
variables, explicit password returned, dev flag allows a placeholder, dev flag does not override an explicit
password, only the exact value `true` enables dev mode.
- Fail-first / mutation: I changed `dbPassword` so it returns a value instead of throwing, and the "missing
  DB_PASSWORD throws" test failed. I then restored the file from its original bytes and the SHA-256 matched
  (`38452670…9184`). The file was later converted CRLF to LF as the delivery check requires. Current SHA-256:
  `090AE1DA2039D2E68D97439DD6DD7C21A0E110E2A5B5AF36D59FA0F72443608E`.
- I did not run the test against the original code from git. The mutation reproduces the old behaviour.

## Verification (what was actually run)
- `run_full_gate.ps1 -Target` on `test/integration/api_sale_tax_toggle_guard_test.dart` (exit 0, 2 passed, 1 skipped),
  `api_sale_price_discount_guard_test.dart` (7 passed), `test/audit_repro/server_client/sp23_api_sales_test.dart`
  (exit 0), and `test/structural` in full (exit 0, 1143 passed, 7 skipped).
- In `server/`: `dart analyze lib`, `dart analyze test`, `dart analyze` all report no issues. `dart test` on the
  new test plus `tls_config_test.dart`: all 13 pass.
- `verify_delivery.ps1` without `-Fix`: first run failed with EOL flips on my 4 modified files only; after the
  manual LF conversion, FAIL=0, WARN=0.

### Not run
- `test/` in full, the PG suites and e2e (not allowed, PG is off).
- Other `ApiSalesHandler` tests besides the two above.
- Root `dart analyze` for the app: not run separately; the gate was used for the test targets.

## Environment notes (no source impact)
- The worktree had no `.dart_tool`, so I ran `flutter pub get` through the serial wrapper (`pubspec.lock` is
  unchanged). I copied the SQLCipher `sqlite3.dll` read-only from `D:\PICPOS-ERP\build\...` into
  `build\windows\x64\plugins\sqlcipher_flutter_libs\Release\` (and `build\native_assets\windows\`). `build/` is
  untracked.

## Defects noticed (not logged elsewhere, not fixed)
1. Confirmed: `/api/sales` accepts a client-chosen line tax rate with no permission check (section A).
2. `tokenSecret` does not fail closed (above).
3. `api_sales_handler.dart` lines ~603 and ~988 also take `taxRate`/`taxAmount` from the body (other write
   paths); not examined.
