# CON-AH report

## 1. What changed
- New `lib/data/database/daos/sales_return_value_cap.dart` (plain library, 145 lines): `ReturnInvoiceLock` (moved from the server guard, plus `run`), `linkedReturnDocs` (moved), `ReturnValueOverInvoiceException` (message: «مجموع المرتجعات على هذه الفاتورة يتجاوز قيمتها»), and an `AppDatabase` extension: `returnedValueOnInvoice`, `returnValueRemaining`, `assertReturnValueWithinInvoice`. Previous value = linked return documents `|total|` (the server's logic) + net standalone `sales_return` movements priced with `calculateReturnRefundTotal` (same formula that paid them out).
- `sales_return_cap_dao.dart`: movement query split into `getStandaloneReturnedNetByProduct` (same SQL); `getReturnedBaseQtyByProduct` behaves as before.
- `server_return_exchange_guard.dart`: lock and `linkedReturnDocs` now re-exported from the shared file; `returnValueCapViolations` uses `returnValueRemaining` (same 0.01 tolerance via `kReturnValueTolerance`).
- `returns_repository_cap.dart` / `returns_repository_impl.dart`: `_returnLockTails` removed, `_withInvoiceReturnLock` delegates to `ReturnInvoiceLock.run`; value check `_assertReturnValueCap` runs inside the lock and transaction, right after `_validateReturnQuantities`, before any write. `FOR UPDATE` row lock unchanged.
- `viaExchange` is exempt from the value cap, exactly as the server (`enforceReturnPolicy` applies it only to `context == 'return'`).
- Behaviour note: the server cap now also counts office/draft-shape returns (before, only return documents), so phone-after-office is capped too.

## 2. Tests (new: `test/phase1/returns_cap/return_value_cap_shared_lock_test.dart`, 4 tests, SQLite)
- (a) sale 22.750 (2 × 11.375), phone return doc qty 1 priced 20 (quantity-legit), office return of the remaining unit → rejected with the exception; journal entries, stock movements, stock and safe unchanged.
- (a2) server guard sees office-shape returns. (b) full return passes (stock +2, safe −22.75); 3 × partial passes then 4th rejected by quantity; phone-at-sale-price then office remainder passes.
- (c) 10 rounds of concurrent office + API-shaped return (lock → guard → insert, 30 ms window), alternating order: exactly one succeeds each round, returned qty 1, stock +1.
- Mutants (SHA-256 verified, restored byte-identical): (1) value check call removed in `returns_repository_impl.dart` 8C90720C…9F39 → 78B89E0A…74F4: (a) FAILS. (2) separate `_returnLockTails` in `returns_repository_cap.dart` 2CB39A91…1D5F → 8DBFCFEA…32D5: (c) FAILS at round 0 (`[true, 2]`). Note: with no delay in the server leg (c) did not detect mutant 2 on SQLite (the two paths never interleave), hence the 30 ms window that models the handler's awaits.

## 3. Checks run
- Related set (18 files: `returns_cap/*` incl. pg file (skipped), `edit_reversal_live_path_test`, `quick_return_and_edit_reversal`, api return concurrency / price guard / value cap real payload, drafts lifecycle, exchange atomicity, returns accuracy, quantity validation, multi-return, cancel, shift/safe): 132 pass, 1 skipped, 1 fail = `edit_reversal_live_path_test` (known defect 378, not counted).
- `test/security` + `test/structural` one run: all pass except `pos_device_pairing_test` (30 s timeout under machine load); rerun alone: 7/7 pass.
- `dart analyze lib`: 0 errors; no issues in my files (an unused import I introduced was removed before the last run).
- `dart run tool/gen_assistant_kb.dart --check`: exit 0.
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conAH -Base 197db58e -FrozenFile …`: FAIL=0, WARN=1 (dart processes of other lanes). `git diff --ignore-cr-at-eol --numstat HEAD`: 4 files, +50/−79, matches my work; edited files LF, new files LF. `git -C D:\PICPOS-ERP status` shows no change of mine (pre-existing dirty files only).

## 4. Not verified / limits
- No PostgreSQL run (`returns_cap_pg_test` skipped by design); FOR UPDATE behaviour only unchanged by inspection.
- Value of office-shape previous returns is estimated from net stock-movement quantities; a returned product that writes no stock movement (non-tracked / recipe-only item) is not counted in the previous value (same gap the quantity cap already has).
- Did not re-run the full related set after the final unused-import removal and EOL normalisation (only analyze + KB check + verify_delivery); `test/security` and `test/structural` ran once before that.
- `cloud_document_poster.dart` (`processSalesReturn` caller) now also gets the value cap; not separately tested.
- Not touched: `lib/presentation/**`, schema, `signoffs.json`, FROZEN files. Temp logs I created were deleted; `.dart_tool`/`build` copies are git-ignored.
