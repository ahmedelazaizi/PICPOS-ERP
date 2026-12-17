# CON-AA report

Lane `lane/conAA`, base `22370a26`. No commit, push, schema, pubspec or permission-code change.

## 1. What changed
- `server/lib/src/service/admin_service.dart`: `AdminService.officeDay` — the signed payload `day` becomes `as_of_day` for `kpi.today`/`profit.today` when it is strict `YYYY-MM-DD`, a real date, and within ±2 days of both `asOf` and the receive time; otherwise UTC day of `asOf` (as before).
- `lib/services/admin_snapshots/admin_snapshot_builder.dart` (CRLF kept): `grossProfit` removed from `kpi.*`, added to `profit.*`; `day` (office-local) added to `kpi.today` and `profit.today` only.
- `packages/picpos_api_client/lib/src/manage_client.dart`: `SnapshotDay.dayOf` (payload `day` if valid within ±2 days of the signed `asOf`, else UTC date); `snapshotHistory` uses it, so two local days sharing one UTC date no longer collide.
- Phone: `dashboard_page.dart` reads `grossProfit` from `profit.today` («—» if absent); `month_section.dart` from `profit.month`/`profit.today` (line omitted if absent, like `netProfit`); `trend_data.dart` uses `SnapshotDay.dayOf` and ends the window at the later of UTC/local today.
- Existing tests adapted to the new shape: `mobile_admin/test/{reports_fixture,admin_flow_test,font_scale_layout_test}.dart`.

## 2. Tests added
- `server/test/con_aa_profit_day_test.dart` (9): sales-only user never gets `grossProfit` (latest and history); both-codes user gets it from `profit.*` only; profit-only user gets no `kpi.*`; valid day used; 14 invalid/far days fall back; non-daily kinds stay `latest`.
- `test/unit/admin_snapshots/con_aa_profit_day_snapshot_test.dart` (3): `kpi.*` has no `grossProfit`, `profit.*` has it; `day` only on the two daily kinds; signature covers `day`. 2 of 3 failed before the builder change.
- `packages/picpos_api_client/test/con_aa_snapshot_day_test.dart` (5).
- `mobile_admin/test/con_aa_gross_profit_test.dart` (9): dashboard from `profit.today`, «—» when absent, stale `kpi.today.grossProfit` never shown; month section; trend days.
- `test/e2e/con_aa_office_phone_e2e_test.dart` (tag `needs_postgres`): real builder -> real server -> `CloudManageClient`; scenario sale at 01:22 local; sales-only phone never sees profit; days under office day; sum of month days equals `kpi.month` netSales.

## 3. Results actually observed
- Server full `dart test`: 269 passed (260 + 9).
- Package non-network: 349 passed, 1 skipped (344 + 5).
- Mutations (`.agents/qa/con_aa_mutations.ps1`, SHA-256 verified restored): 8 of 8 caught, all files restored byte-identical. M1 grossProfit back into `kpi.*` fails the builder test and the two-end e2e; M2 builder drops `day` fails; M3 server ignores `day` fails the server tests (7 pass, 2 fail) and the e2e; M4 client ignores `day`, M5 dashboard reads `kpi`, M6 month reads `kpi` all fail.
- Two-end e2e: passed once (after the builder/server changes) with a temp DB `picpos_qa_conaa_<ts>` on 127.0.0.1:55432, dropped afterwards.
- Root `test/unit/admin_snapshots/`, `test/security`, `test/structural`: all passed (+1433, 7 skipped).
- mobile_admin (explicit file list without `e2e/`): first run +513 passed, 0 failed. This includes my 9 new tests, so it does not equal 514 + 9; I could not confirm how the 514 baseline was counted.
- `dart analyze` (touched folders in root, server, package, mobile_admin): no issues, except one `use_null_aware_elements` info in my new mobile test, fixed afterwards (not re-analyzed).
- `verify_delivery.ps1` (no `-Fix`): FAIL=0, WARN=1 (other dart processes running); 9 files changed, 98 insertions, 24 deletions.

## 4. Not verified / limits
## Final runs (second attempt; raw log: `.agents/qa/con_aa_runs.log`)
- `gen_assistant_kb.dart --check`: exit 0 (waited 1,310 s for the shared lock).
- Two-end e2e rerun: passed (`+1: All tests passed!`); month-days sum equals `kpi.month` netSales.
- mobile_admin without `e2e/` (29 files): +513 passed, 0 failed, run twice. The 514 baseline could not be reproduced by my method; the 9 new tests are inside the 513.
- `test/unit/admin_snapshots/` passes; `test/unit/presentation_db_import_guard_test.dart` FAILS on `lib/presentation/shift_close_picpos/widgets/shift_recovery_dialog.dart` (a new presentation import of `data/database`). I did not touch `lib/presentation` (git status empty there), so it is another lane's or a base issue; reported, not fixed.
- `dart analyze` of `mobile_admin/test/con_aa_gross_profit_test.dart` after the lint fix: no issues. `verify_delivery.ps1` (no `-Fix`): FAIL=0, WARN=1 (other dart processes running).
- Not run: `mobile_pos`, `mobile_warehouse` (missing package_config), full root `test/unit`.
- `mobile_pos` and `mobile_warehouse` NOT run: their `.dart_tool/package_config.json` was not in the allowed copy list, so `flutter test` crashes there. Neither uses `SnapshotDay` or `grossProfit` (grep).
- Full root `test/unit` not run.
- Plain `flutter test` in `mobile_admin` includes `test/e2e` which spawns the server against the default DB name; I killed it and did not run it. No orphan schema from this session was found in `picpos_cloud`.
- The e2e scenario is degenerate on a machine whose time zone is UTC (local day = UTC day); here it ran at UTC+2.
- The cloud cannot strip `grossProfit` from a `kpi.*` row an old office still signs (signature would break); until the office is updated, an old office still sends it to sales-only users' old phones. New phones ignore it.
- Helper scripts (git-ignored `*.ps1`): `.agents/qa/con_aa_db.ps1`, `.agents/qa/con_aa_mutations.ps1`.

## 5. Deployment note
Server first, then office, then phone. A new office with an old phone shows the gross-profit card empty (intended). A new phone with an old office reads `grossProfit` from `profit.*`, and shows «—» if it is not there. Days are keyed by the office-local `day` only once both server (for `as_of_day`) and phone/client are new; an old server keeps UTC `as_of_day`, but the new client still reads the signed `day`.
