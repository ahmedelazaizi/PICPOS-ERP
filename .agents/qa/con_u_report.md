# CON-U report

## 1. Cost price leak (S1) — reality matched the description
`_canSeeCost(request)` (new, in `lib/services/api/routes/api_get_catalog.dart`): true only when the verified session user holds `products_cost_view` (`db.userHasPermission`; the system-administrator role bypasses there, exactly as for every other check); no verified identity => false. When false the `costPrice` KEY IS OMITTED (not zeroed).

Why omit rather than `null`: the only in-repo consumers are the desktop sync strategies (`product_sync_strategy`, `product_unit_sync_strategy`, `sales_sync_strategy`), which did `parseDouble(x['costPrice'])` => 0 for null/absent and would have overwritten the local cost with 0. They now use `containsKey` and keep the local value when the key is absent (older clients that do not know this keep today's `parseDouble` behaviour: 0). `mobile/`, `mobile_pos/`, `mobile_warehouse/`, `packages/picpos_api_client/` and `web_session_guard.dart` have no `costPrice` consumer (grep). The POS barcode fallbacks (`pos_search_controller.dart:560`, `picpos_search_controller_barcode.dart:329`) already read `as num? ?? 0`.

Every cost-bearing location found in `lib/services/api/**` and what was done:
| Location | Action |
|---|---|
| `api_get_catalog.dart` `_getProducts` (:39) | gated |
| `api_get_catalog.dart` `_getProductByBarcodeQuery` (:171) | gated |
| `api_get_catalog.dart` `_getUpdatedProducts` (:291) | gated |
| `api_get_catalog.dart` `_getProductUnits` (:399) | gated |
| `api_get_documents.dart` sales-invoice items `costPrice` (:41) | gated |
| `api_get_catalog.dart` `_getProductBatches` `unitCost` (:440) | NOT changed (column is NOT NULL on the client; needs a client change; see "Not verified / left") |
| `api_get_documents.dart` stock movements `unitCost` (:273), inventory balances `averageCost` (:322) | NOT changed: already behind `stock_view` / `inventory_view` (`StockReadGuard`) and they feed inventory valuation on sync clients |
| `api_get_documents.dart` purchase-invoice items / purchase-order items `unitCost` (:229, :435) | NOT changed: supplier price of a purchase document (purchases view), not product cost; sync-critical |
| `api_get_directory.dart` `unitCostAtSale` (sale BOM consumption, :365) | NOT changed (same sync reason; reported) |
| `m1_wh/wh_purchase_invoice_handlers.dart:64,149` `lastCost` | already gated by `seeCost` (the pattern followed) |
| `api_routes_m1_pos.dart:350` | request-side echo of the client's own `costPrice`, not a response leak |
| write paths (`api_product_handler`, `api_sales_handler`, `server_*`) | take cost as INPUT / server-side computation; not responses |

## 2. `/api/shifts/close` without manager approval — reality matched
Legacy route = `ApiDataHandler.postCloseShift` (`lib/services/api/data/api_data_cash.dart`); callers: `ServerProxy.closeShift` (desktop client-mode replay: `pos_closing_controller` -> `ClientWriteInterceptor.closeShift`, `sync_worker.dart:159`, `offline_sync_worker_replay.dart:346`). The phone route is `/api/m1/pos/shifts/close`.
Fix: `legacyShiftVarianceGate` added to `lib/services/api/m1_shift_variance_policy.dart` — same `m1ShiftVarianceLimits` (critical limit), same `m1ShiftVarianceApproval` (signed proof, scope `shift_variance`, approver validity, `approve_high_value_return`, single-use), same 422 `variance_approval_required` + `code` + `criticalLimit` + `variance`. Variance = `actualCash - computeShiftDrawerScope(...).expectedCash` (the phone route's `_m1ShiftExpectedCash`). Proof read from body `approvalProof` or header `x-approval-proof`. Not triggered for already-closed shifts (replay) or when no critical limit is configured.
System administrator (role «مدير النظام», the bypass role) closes without a separate proof, so the office screen as admin is unchanged.
RISK to flag: desktop CLIENT-MODE cashiers (non-admin) closing above the critical limit send no proof through `ServerProxy.closeShift` (the local manager dialog does not forward a signed proof) => their replay is now refused (422) until the client forwards a proof. Closing under the limit, or as admin, is unaffected. Forwarding the proof needs presentation/proxy changes (`pos_closing_controller`, `server_proxy_cash.dart`) outside this task's brief.

## 3. «كاشير» is sale-only (owner decision 2026-12-16)
- `lib/core/permissions/role_grant_matrix.dart`: removed `posReturn`, `posExchange`, `dashboardAccess`, `mobileAdminAccess`, `dashboardAlerts` from «كاشير»; comment rewritten to state the 2026-12-16 decision (supersedes 2026-08-16/19). «كاشير متقدم» and «مدير فرع» unchanged.
- The matrix is only a mirror: the real fresh-install source is the seeder, so `lib/data/database/database_seeder_permissions.dart` (SQLite; cashier list) and `database_seeder_postgres.dart` (PG cashier list: `pos_return`, `pos_exchange`) were updated too — otherwise `role_grant_matrix_seeder_agreement_test` (drift detector) would split and new installs would still grant them. Text only; no schema, no PG connection.
- Buttons: reality differed from the description — «مرتجع سريع» / «استبدال» in `pos_picpos/widgets/picpos_payment_panel.dart` were always VISIBLE and asked for manager approval on click (`ensureQuickReturnPermission`). They are now hidden for callers without the grant: `showQuickReturnButtonCodes` / `showExchangeButtonCodes` (new, `picpos_cart_permissions.dart`; admin, grant, or conditional grant => visible; permissions still loading => hidden). Neither file is in `FROZEN_KEEP.txt`.
- Effect on NEW installs only. Existing databases keep their `role_permissions` rows (no migration, no schema).

## Tests (new)
- `test/integration/con_u_cost_visibility_test.dart` — no cost permission / no identity => no `costPrice` on products, products/updated, products/barcode, product-units, sales items; holder => sees it; admin => sees it; sync client keeps local cost when key omitted.
- `test/integration/con_u_legacy_shift_close_variance_test.dart` — above limit without proof => 422 `variance_approval_required` (shift stays open); wrong-scope proof => same code with `approval_mismatch`; valid proof => closed; under limit => closed; admin => closed.
- `test/unit/con_u_cashier_sale_only_matrix_test.dart` — matrix + fresh seeded DB: cashier lacks the five, advanced cashier and branch manager keep them.

## Tests that pinned the old decision (updated, expectation only, each with a comment citing 2026-12-16)
- `test/structural/perm_registry_grant_fingerprint_test.dart`: golden fingerprint `6572bdd3...` -> `2cc0cc15...`, cashier count 24 -> 19 (guard says "update only with an explicit decision": this is it).
- `test/structural/perm_behavior_snapshot_test.dart` (+ `perm_behavior_snapshot.txt`, re-captured with the documented `PERM_SNAPSHOT_WRITE=1`): same fingerprint; cashier rows in matrix and in both seeders.
- `test/structural/permission_literal_guard_test.dart`: lowered counts only (SQLite seed 404 -> 399, PG seed 70 -> 68, ceiling 583 -> 576; "only goes down").
- `test/unit/conditional_grant_gate_structure_test.dart`: classified the one new read-visibility `userHasPermission` call in `api_get_catalog.dart`.
- `test/qa_e2e/service_permission_enforcement_test.dart` (DEFECT-007, "cashier holds pos_exchange without pos_return"): the fixture now grants `pos_exchange` explicitly because the default cashier no longer has it; the assertion is unchanged.
No security test was weakened or skipped.

## Results (commands actually run)
- New tests: 18 tests in 3 files, all pass.
- Mutations (restored byte-identical, SHA-256 equal): cost (unconditional `costPrice` in products/barcode) -> fails; shift (gate call removed) -> fails; role (`Perm.posReturn` back in «كاشير») -> fails. Hashes: cost orig `6154C393AA5C6C13...D24D` mutated `8F85E7395ECB8AAF...72C6`; shift orig `48C9573BB0B1785D...D711` mutated `036E85521B56BA6C...3480`; role orig `51802005DDF17B99...18E8` mutated `2F3590A3A4E58DD3...D7E`.
- Related set (188 files: names matching permission/role/grant/parity/shift/api_get/catalog, excluding PG-only dirs): all pass except `test/assessment/asm1_default_roles_daily_ops_test.dart` ("قيد يومية → 403 edition_not_enabled accounting lite" for «مدير النظام»). It concerns the edition gate, not cashier/cost/shift; I did NOT run it on the base commit, so "pre-existing" is an inference, not a measurement.
- `test/security`: 194 passed. `test/structural`: all passed after the updates above (the only two failures were the snapshot ones, re-captured). `test/unit/permission_audit_invariants_test.dart`: 6 passed.
- `dart analyze lib`: exit 0, 0 lines matching `^\s+error` (6 pre-existing infos).
- `dart run tool/gen_assistant_kb.dart --check`: exit 0.
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conU -Base 3771e590 -FrozenFile ...`: FAIL=0 WARN=1 (the warning: other dart/flutter processes on the machine).
- `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD`: 19 tracked files; new files LF, no control characters.

## Existing installations / upgrade behaviour
Existing databases keep every `role_permissions` row (nothing removes grants). The matrix fingerprint changed, so `grantMissingDefaultsOnce` will run once on next boot of each install: it is grant-only, but it also re-inserts any default an operator had removed (known property of that mechanism). To apply the sale-only decision to an existing cashier role the operator must untick the five grants; no migration was written (as instructed).

## Not verified / left
- Desktop client-mode (non-admin) close above the critical limit is now refused 422 until the client forwards a proof (see §2). Not exercised end to end (no client-mode fleet test run).
- Left un-gated and reported: product batches `unitCost`, stock movements `unitCost`, inventory balances `averageCost`, purchase documents `unitCost`, `unitCostAtSale`. Gating them needs client strategies that tolerate absent keys and an owner call on purchase docs.
- Price-below-cost message ordering (ui_audit ج-3.3) is a separate S2 needing an owner decision; untouched.
- No PostgreSQL was touched; PG seeder change is text only and was covered by the snapshot test through the SQLite engine path only.
- Widget-level hiding of the two buttons is covered by the existing widget suites passing plus the pure helpers; there is no new widget test that pumps the panel with a cashier lacking the grant.
- One incident: a cleanup of my own log files in `.agents/qa/` also deleted 280 tracked report files; I restored all of them from the index (`git ls-files -d` now empty, status shows only this task's changes). verify_delivery was re-run after that.