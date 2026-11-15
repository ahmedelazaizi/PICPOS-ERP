# Study: Admin phone app (`mobile_admin`) gaps + Editions (Lite / Restaurants / Trade / Full)

> Read-only analysis. No code was changed, no tests or builds were run. Every claim cites `file:line` as it reads today.
> Inputs: `.agents/qa/rc1_additional_requirements.md` §4–§5, `.agents/qa/phone_apps_rc1_requirements.md` §3–§5, `docs/mobile/ARCHITECTURE-M.md`.

## ملخص تنفيذي (عربي)
- **تطبيق الإدارة:** ممكن، عبر القناة السحابية الموجودة نفسها (لقطات موقَّعة + أوامر عبر `relay_queue`، ينفّذها سطح المكتب ويعيد فحص الصلاحية). اكتشاف مهم: **أزرار الموافقة معطّلة في نسخة الإنتاج** (لا تعمل إلا في مُنشئ الاختبار). كذلك لا توجد استعلامات (`/manage/queries`) ولا خطوة تأكيد (step-up) ولا TOTP على الخادم.
- **لـRC1:** تفعيل الموافقات، وعرض الأصناف والمخازن والفواتير من لقطات موقَّعة، وإنشاء قيد **كمسودة** يعتمدها مستخدم آخر (قاعدة الصانع والمدقق موجودة في الـDAO)، مع step-up. ويأتي **بعد RC1**: التقارير الكاملة (ترحيل الاستعلامات M-2)، وإصدار الفواتير، وقناة الشبكة المحلية المباشرة.
- **الإصدارات:** ممكنة بلا تغيير في المخطط. حمولة مفتاح `PP2` (JSON موقَّع Ed25519) تقبل حقولاً إضافية. وفي النظام طبقة `BusinessProfile`/`FeaturePolicy`/`FeatureKey` جاهزة، لكنها **إعدادات عادية قابلة للتعديل** عبر `POST /api/settings` والمزامنة، ولا يفحصها أي مسار API. فالحل سقف استحقاقات (entitlements) من المفتاح الموقَّع يُفرض في التنقل، و`requirePermission`، ووسيط مسارات الـAPI، ولقطات السحابة، وتهيئة تطبيقات الهاتف.

---

# PART A — Admin phone app

## A.0 What exists today (verified)

| Layer | Fact | Evidence |
|---|---|---|
| App shell | 6 pages: Dashboard, Approvals, 3 `PlaceholderPage` (reports, operations, notifications), Settings | `mobile_admin/lib/shell/admin_shell.dart:36-58` |
| **Approvals: view-only in production** | The production constructor sets `_actionsEnabled = false`. Approve/reject buttons and `_decide`/`_sendOrPoll` work only through `ApprovalsPage.withActionsForTesting`. | `mobile_admin/lib/screens/approvals_page.dart:12-17, 63, 137, 252` |
| Session | Device token + session token + signing key + permissions in the Keystore. A revoked device triggers a wipe; a 401 clears the session. | `mobile_admin/lib/admin_session.dart:61-87, 212-219, 280-302` |
| Pairing | QR carries the desktop Ed25519 key (pinned). Manual pairing requires the user to confirm the fingerprint; on a mismatch the app unpairs. | `admin_session.dart:127-183`, `manage_client.dart:18-82` |
| App lock | Local PIN (PBKDF2), idle lock after 5 minutes | `mobile_admin/lib/app_lock.dart:9`, `admin_session.dart:99-119` |
| Android hardening | `usesCleartextTraffic=false`, `allowBackup=false`; **no `FLAG_SECURE` found** | `mobile_admin/android/app/src/main/AndroidManifest.xml:27,29` |
| Camera scanner | Already present (used for the pairing QR) and reusable for barcodes | `mobile_admin/lib/scan/camera_scan_view.dart:18-31` |
| Offline | Snapshots are held **in memory only**. `VerifiedSnapshots.toJson/fromJson` exists but the app never calls it. | `manage_client.dart:163-188`; no `toJson`/cache use in `mobile_admin/lib` |
| Client surface | pair/login/logout/unpair/snapshots/commands. `stepUp`, `submitQuery` and `pollQuery` throw `not_available_in_m1`. `submitCommand` **refuses every `financial` type**. | `packages/picpos_api_client/lib/src/manage_client.dart:442-458, 485-489` |
| Contract | `QueryTypes` (reports and lookups) and `CommandTypes` include `journal.create`, vouchers and cheques as `financial` | `contracts.dart:63-109` |
| Cloud routes | `/manage/pair, login, logout, unpair, snapshots, commands, commands/<id>` and `/desktop/relay/next, results`. **There is no `/manage/queries` and no `/manage/step-up`.** | `server/lib/src/http/admin_routes.dart:85-159` |
| Cloud login | The route passes only username and password; **TOTP is ignored server-side** (the client sends it) | `admin_routes.dart:98-105`, `manage_client.dart:329-345` |
| Cloud command gate | An allowlist of 10 approval types → permission code; branch-scope check; `commandId` + payload hash idempotency; 7-day expiry; audit rows | `server/lib/src/service/admin_commands.dart:15-26, 61-86, 87-151, 93` |
| Desktop executor | Runs on the linked primary desktop only (`CloudRelayWorker`). It re-checks the user (active, not locked), `mobile_admin_access` + `dashboard_access`, the command permission, `user_branch_access` and `expectedVersion`, and guarantees one execution through `remote_commands`. | `lib/services/admin_commands/admin_command_executor.dart:31-42, 74-189`; `lib/services/cloud_sync/cloud_sync_service.dart:349-353` |
| Four-eyes for journals | The DAO refuses approval by the maker (`maker_checker`), independent of the UI | `lib/data/database/daos/accounting_dao_writes.dart:1745-1756` |
| Approval protocol (LAN) | `X-Approval-Proof`: signed, single-use per operation, approver ≠ requester, holds the code outright. System admin is not enough for `criticalFinancialOps`. | `lib/services/api/approval_proof.dart:1-28`; `lib/core/permissions/manager_approval_rules.dart:12-25`; `permission_codes.dart:999-1006` (includes `void_paid_invoice`) |
| Snapshot builder | KPIs, cash, parties, branches, reps and approval lists (sales and purchase return drafts, leave, payroll, journals) per scope `all` or `branch:N` | `lib/services/admin_snapshots/admin_snapshot_builder.dart:36-157, 189-294` |
| LAN server | `/api/m1/admin/*` (designed in `contracts.dart:36-38`, ARCH-M §2.4) is **not implemented**. `LanDeviceRoutePolicy` knows only `warehouse`, `mirror` and `pos`. | `lib/services/api/lan_device_route_policy.dart:18-94`; `api_handler.dart:186-196` |
| Reusable LAN reads | `GET /api/m1/wh/items?barcode|q` returns items + per-warehouse stock (no prices; requires `warehouse_mobile_access` + `inventory_view`; blind-count aware). `/api/products`, `/api/inventory-balances`, `/api/warehouses`, `/api/sales` and `/api/journals` exist for the desktop mirror. | `lib/services/api/m1_wh/wh_read_handlers.dart:110-177`; `routes/api_routes_read.dart:15-67` |
| Reusable LAN writes | `POST /api/journals`, `POST /api/sales/void` (`sales_delete`), `DELETE /api/sales/<id>` | `routes/api_routes_write.dart:23,28,78`; `api_sales_handler.dart:1235-1281` |
| Shared search | `ProductSearchIndex` + `normalizeSearchText` (Arabic normalisation) in the api client | `packages/picpos_api_client/lib/src/product_search.dart:6, 93` |

### Why the admin app is snapshot-based and how that differs from the LAN channel
- The desktop sits behind NAT and the desktop→cloud link is **pull-based** (ARCH-M F6, `docs/mobile/ARCHITECTURE-M.md:24`). The owner is usually off-premises, so the cloud is the only reachable rendezvous point. The cloud is **not trusted with figures**: every snapshot is Ed25519-signed by the desktop over canonical JSON, and the phone verifies it against the pinned key, including kind/scope/asOf, so a relay cannot replay data across branches (`manage_client.dart:195-209, 412-440`). Snapshots also keep working when the desktop is off (they carry a stale `asOf`).
- Commands are **asynchronous** (`queued → delivered → done|rejected|expired`). The desktop is authoritative: it re-checks the user and permission and executes once.
- **LAN channel** (cashier/warehouse): synchronous HTTP to the desktop `ApiHandler`. Auth is HMAC device token + user session. The device kind restricts routes (`lan_device_route_policy.dart`), each handler calls `ApiUserCtx.requirePermission` (`api_user_context.dart:48`), and idempotency uses `x-idempotency-key`/`globalId`. It works only inside the shop network.
- Consequence: anything the admin app needs **live** (search by text, report with parameters) requires either a **pre-pushed signed snapshot** (works today, no new transport) or the unbuilt **query relay** (M-2). The cheap path for RC1 is snapshots.

## A.1 Per-requirement analysis and design

### (1) Manual journal entry
- **Exists:** `journal.create` declared as `financial` (`contracts.dart:102`); approval of pending journals over the relay (`admin_command_executor.dart:384-391`); DAO maker-checker (`accounting_dao_writes.dart:1745-1756`); desktop LAN `POST /api/journals` (`api_routes_write.dart:78`, used for mirror sync, not a phone contract).
- **Missing:** cloud allowlist entry (`admin_commands.dart:15-26`), executor handler (`admin_command_executor.dart:31-42`), `/manage/step-up`, client `financial` path (`manage_client.dart:485-489`), and account and cost-center lookups.
- **Design:**
  - Channel: cloud command `journal.create{commandId, branchId, date, memo, lines[{accountId, debit, credit, costCenterId?, memo?}]}`, amounts as decimal strings.
  - Execution: the executor calls the same `createJournalEntry` path **always as a draft** (`needs_approval=1`, `is_posted=0`). Posting happens only through the existing `journal.approve` by **another user** (the DAO enforces it). Result: `{entryId, entryNumber}`.
  - Permission: `accounting_journal` to create (`permission_codes.dart:808`), `approve_journal` to post (`:811`). Desktop validation: balanced lines, leaf/postable accounts, open period (`validateFinancialPeriod`), branch scope. Rejection codes are reused (`period_closed`, `validation_failed`).
  - Lookups for RC1: a new signed snapshot `lookup.accounts` (leaf accounts: id, code, name, type) and `lookup.cost_centers`, pushed with the 5-minute sync. The chart of accounts changes rarely, so no query relay is needed.
  - Step-up: `POST /manage/step-up {password}` → a 5-minute token **bound to the commandId hash** and checked by the cloud before queueing. Financial commands expire after 24 hours, not 7 days.
  - Audit: cloud `audit_log` (`admin_command_created`/`executed`/`rejected`), desktop `remote_commands`, and the entry's `created_by` = the mobile user.

### (2) Issuing and controlling invoices
- **Exists:** LAN void/delete with `sales_delete` (`api_sales_handler.dart:1235-1281`); `void_paid_invoice` is a critical code (`permission_codes.dart:930, 999-1006`); the approval-proof protocol.
- **Missing:** any invoice data or command on the cloud channel.
- **Design:**
  - **View / details (RC1):** signed snapshot `sales.recent` per `branch:N` (last 7 days, capped at about 300 headers: number, date, customer, total, paid, status, cashier) plus `sales.detail:<id>` only for flagged or large invoices. Full search by number or customer comes after RC1 as query `sales.lookup`.
  - **Cancel (RC1 if capacity, otherwise RC1.1):** command `sales.void{invoiceId, expectedVersion, reason}` → the executor reuses the **same internals as `postVoidSale`** (no second void path).
    - Permission: `sales_delete`; if the invoice is paid, `void_paid_invoice` too. The latter is in `criticalFinancialOps`, so system admin alone is not enough (`manager_approval_rules.dart:19-23`).
    - Step-up is mandatory and so is the reason.
    - A conditional grant (`cond:sales_delete`) turns the command into a **void request** that appears as a new approvals kind `approvals.sales_voids` for a different approver (four-eyes, same rule as `ManagerApprovalRules`).
  - **Approve:** reuse the existing approvals (return drafts, journals). Add approval for sales orders and quotations (`putSalesOrderStatus`/`putQuotationStatus` exist at `api_routes_write.dart:179,183`) after RC1.
  - **Issue a new invoice from the admin phone: after RC1.** It needs warehouse, safe and shift context (`ShiftRequiredException` is handled at `admin_command_executor.dart:171`), stock and pricing guards. Recommend credit/deferred invoices only, via `sales.invoice.create` calling `createSalesInvoice` with the server-side price and discount guards (`server_price_discount_guard.dart`, `server_totals_guard.dart`).

### (3) Full reports
- **Exists:** KPI, profit, cash, parties, branch and rep snapshots (`admin_snapshot_builder.dart`); report query types declared (`contracts.dart:63-78`); `relay_queue` has a `kind` column designed for `query` (ARCH-M §2.1); no route.
- **Design:**
  - RC1 ("fixed-period reports" as signed snapshots): `report.income_statement.month`, `report.trial_balance.month` (leaf level), `report.aging.ar` and `report.aging.ap`, `report.inventory_value` (cost only for `products_cost_view`, `permission_codes.dart:298`). Gates: `reports_view` + the specific `reports_*` code (`permission_codes.dart:620-662`), filtered on the cloud by mirrored permissions and re-filtered at build time.
  - After RC1 (M-2): `/manage/queries` + `queries/<id>` long-poll, desktop `MobileGateway` query executor calling the existing report DAOs, signed results, PDF/Excel share.

### (4) Items lookup (camera, manual barcode, text; prices; balances)
- **Exists:** camera scanner, shared `ProductSearchIndex`, LAN `/api/m1/wh/items` (no prices; warehouse device kind only).
- **Design (RC1):**
  - Signed snapshot `catalog.items` per branch scope: `{id, code, barcodes[], unit barcodes, name, salePrice(s), cost? (only for products_cost_view), stock[{warehouseId, qty, reserved}]}`.
  - Chunked: scope `branch:N`, kind `catalog.items.p<k>`, at most 2,000 items per chunk, because the snapshot primary key is `(company, kind, scope, day)` and items must stay small.
  - Pushed on change and at most every 15 minutes. The app indexes it locally with `ProductSearchIndex`. Barcode comes from the camera or manual entry (normalised by `barcode_normalizer.dart`).
  - Gates: `products_view` (`permission_codes.dart:262`) + `inventory_view` (`:246`).
  - Blind-count rule: reuse `canSeeQuantity` semantics (`wh_read_handlers.dart:145-150`) at build time.
  - After RC1: live query `lookup.items` and LAN direct.

### (5) Warehouses view + searchable picker
- **Design (RC1):**
  - Snapshot `inventory.warehouses` per branch: `{id, code, name, branchId, itemCount, qtyTotal, value? (cost permission), lowStockCount}`.
  - Warehouse screen → item list filtered from `catalog.items`.
  - Gate: `warehouses_view` (`permission_codes.dart:906`) + `user_warehouse_access`.
  - The **searchable picker** is the shared component required by `phone_apps_rc1_requirements.md` §4, built once in `packages/picpos_ui` and reused by the cashier, warehouse and admin apps.

## A.2 Offline / online behaviour
- Persist the last verified snapshots **encrypted** (Keystore-sealed AES key) using `VerifiedSnapshots.toJson`, re-verify the signature on load, and show the `asOf` badge (amber after 15 minutes, red after 60) and "desktop last seen" (`desktopLastSeenAt`).
- Commands need the cloud. The UI shows queued/delivered/expired (already implemented in the approvals page). There is no offline outbox for money actions: a financial command must not be queued on the phone, so the step-up token stays fresh.
- Desktop offline → commands wait in `relay_queue` until expiry. Reduce the expiry to 24 hours for financial commands and 10 minutes for overrides.

## A.3 Security (the admin app is the most privileged)
- **Keep:** pinned signing key, Keystore secrets, device revocation + wipe, cloud login rate limit (10 per device per 10 minutes) and per-user lockout of 15 minutes (`server/lib/src/service/admin_service.dart:82-98, 474-498`), constant-time token check (`:456`), branch scope enforced twice (`admin_commands.dart:73-86`, `admin_command_executor.dart:137-149`), and `mobile_admin_access` re-checked on the desktop (`:120-131`).
- **Add before any money command:**
  1. `/manage/step-up` (password; TOTP when enrolled) → token bound to `(deviceId, commandId, payloadHash)`, 5 minutes, single use.
  2. Server-side **TOTP verification** in `/manage/login`, which today drops `totp` at `admin_routes.dart:103`. At least enforce `require2fa` for users holding financial codes.
  3. `FLAG_SECURE` on the admin activity.
  4. Re-lock on resume plus a PIN before every financial command (already at 5 minutes idle).
  5. Replay protection: `commandId` + payload hash (cloud) + `remote_commands` (desktop) + `expectedVersion` for mutations of existing records. Create-type commands rely on `commandId` only, which is acceptable because the desktop dedups by id.
  6. Amount thresholds: a setting `mobile_admin_max_journal_amount`; above it, the command is accepted as a draft only (already the case for journals) and voids above it need a second approver.
  7. Branch: `branchId` is mandatory on every money command. All-branch users must still specify it.

## A.4 Screens
1. Items: search field (text) + scan button + manual barcode → results list → item detail (prices, stock per warehouse, cost if allowed).
2. Warehouses: searchable picker → warehouse summary → items in the warehouse.
3. Invoices: list (branch filter, date chips, search on number or customer within the snapshot) → detail → "Cancel" (permission-gated, reason, PIN + step-up) → command status.
4. Journal entry editor: date, branch, memo, balanced-lines editor (account and cost-center pickers from lookup snapshots), totals bar, "Save as draft for approval" → status. Journals then appear in Approvals for **another** user.
5. Reports: list of available fixed-period reports → viewer (asOf badge) → share (after RC1: PDF/Excel).
6. Approvals: enable actions in production. Add a detail sheet and a void-request kind later.
7. Settings: security (2FA enrol after RC1), connection status, cache clear.

## A.5 Test strategy
- **Widget:** each new screen in RTL and LTR × text scale 0.85, 1.0 and 1.3 × phone and tablet, no overflow (per `phone_apps_rc1_requirements.md` §5). Permission matrix: button hidden or disabled without the code. Stale/rejected/expired states. A signature-tamper case renders «تعذّر التحقق من البيانات».
- **Client package:** contract tests in `packages/picpos_api_client/test/manage_client_test.dart` (new kinds, step-up header, financial path).
- **Cloud:** extend `server/test/m3_admin_commands_test.dart` (allowlist, step-up required, expired step-up, branch scope, payload-hash conflict, financial expiry) and `server/test/m1_admin_test.dart` (permission-filtered new snapshot kinds).
- **Desktop executor:** unit/integration on a temporary DB. `journal.create` posts a draft only. Approval by the same user is rejected with `maker_checker`. Approval by another user is posted. `sales.void` yields the same GL/stock as desktop void (golden comparison). `period_closed`, `stale` and `permission_denied` cases.
- **HTTP E2E:** extend `server/test/e2e/admin_journey_e2e_test.dart` (docker cloud + desktop harness): pair → login → step-up → journal.create → second user approves → GL row exists; void round trip.
- **Real phone:** pairing by QR; camera scan of 3 barcode types; offline banner; SQL assertions on the desktop DB (`journal_entries`, `remote_commands`, `audit`) with screenshots.

## A.6 Phased plan (2-hour worker sessions)

| # | Item | Sessions | RC1 (17/12/2026)? |
|---|---|---|---|
| A-P0a | Enable approvals actions in production (remove the test-only gate, keep the permission check), widget and E2E tests | 1 | **Yes** (value immediately) |
| A-P0b | Encrypted snapshot cache + asOf/offline banner | 1 | **Yes** |
| A-P1 | Desktop builders `catalog.items`(chunked) + `inventory.warehouses` + cloud permission filter + tests | 3 | **Yes** |
| A-P2 | Shared searchable picker (`picpos_ui`) + Items screen (search/scan/manual) + Warehouses screen + widget tests | 3 | **Yes** |
| A-P3 | `sales.recent`/detail snapshots + Invoices list/detail screens | 3 | **Yes** |
| A-P4 | `/manage/step-up` + client financial path + `FLAG_SECURE` + TOTP verify at login | 3 | **Yes** (prerequisite for money actions) |
| A-P5 | `journal.create` (cloud allowlist, executor as draft, lookup snapshots, editor screen, E2E incl. maker-checker) | 5 | **Yes** |
| A-P6 | Fixed-period report snapshots (income statement month, trial balance month, aging AR/AP, inventory value) + viewer | 4 | Optional (stretch) |
| A-P7 | `sales.void` command + void-request approvals kind + golden test | 4 | After RC1 (RC1.1) unless capacity remains |
| A-P8 | Query relay M-2 (`/manage/queries`, `MobileGateway`, signed results) + full reports + PDF/Excel | 12–16 | After |
| A-P9 | LAN direct `/api/m1/admin/*` (admin device kind, TLS pinned, same executor) | 6–8 | After |
| A-P10 | Issue invoice from phone (credit invoices) | 6–8 | After |
| A-P11 | Notifications (M-4) | 6+ | After |
| — | Real-phone QA pass for the RC1 scope | 2 | **Yes** |

RC1 scope: P0a + P0b + P1 + P2 + P3 + P4 + P5 + QA ≈ **21 sessions** (+4 for P6). The order gives value fastest: approvals work at once, then read-only views (items, warehouses, invoices) with no new money risk, then the security base, then the first money action.

---

# PART B — Editions without changing the Drift schema

## B.0 What exists today (verified)

| Piece | Fact | Evidence |
|---|---|---|
| License key | `PP2-<b64url(JSON)>.<b64url(ed25519 sig)>`. The verifier requires `v==2`, `machineId==this machine` and `issuedAt`, and **ignores other fields**. The signature covers the whole payload bytes. | `lib/services/license_service.dart:21-49` |
| Issuer | CLI writes only `{v, machineId, issuedAt}` | `tool/license/issue_license.dart:24-31` |
| Activation | A successful verify stores the key (secure storage + DB) and sets `isActivatedCached=true` and `fullVersion`. **Activated means everything.** | `license_service.dart:294-316`; `activation_dialog.dart:46,58` |
| Boot | `license.txt` / `activation.key` / `license.key` beside the exe, then secure storage, then the DB migration fallback | `license_service.dart:139-200` |
| Trial | `TrialPolicy` (`encode()` `MODE|DAYS|INV|...|SCREENS`) stored **unsigned** in setting `trial_policy` | `lib/core/trial/trial_policy.dart:111-150`; `license_service.dart:221-247` |
| Trial screen lock | `TrialGuard`/`lockedScreens` exist but **`TrialGuard(` is never used** outside its own file (dead) | `lib/core/trial/trial_guard.dart:22`; grep shows no other use |
| Profiles | `BusinessProfile` {unified, restaurant, cafe, supermarket(+Pro/Plus), commercial, lite}. "Lite hides screens only, same binary, same schema." | `lib/core/config/business_profile.dart:4-20` |
| Feature flags | `FeatureKey` (22 keys, `feature.<module>.<flag>`), `FeatureDependencyGraph` (requires/implies/conflicts/locked core), `FeaturePolicy` (18 bools), validator | `lib/core/config/feature_key.dart:29-59`; `feature_dependency_graph.dart:30-85`; `feature_policy.dart:27-48` |
| Screen scope | `ScreenRegistry.forProfile(profile, features)` → `AppConfig.allowedScreenIds` → `userAllowedScreensProvider` (`flavorAllowed` filter applied **before** the permission check) → navigation `allowedIndices` | `lib/core/navigation/screen_registry.dart:545-587`; `lib/core/config/app_config.dart:198-210`; `lib/data/providers/auth_providers.dart:1217-1260`; `lib/app_main_screen_navigation.dart:32-35` |
| Who changes the profile | `ConfigService.changeProfile/setOverride` (developer session) writes plain settings `business_profile` and `feature.*` | `lib/core/config/business_profile_provider.dart:239-277` |
| **Bypass vector** | `POST /api/settings` blocks only device-local, secret and host-owned keys. The host-owned list has `license_key`, `trial_policy` and `install_date` but **not `business_profile` or `feature.*`**. Any `settings_edit` holder or LAN client sync can switch modules on. | `lib/services/api/data/api_data_system.dart:40-50`; `lib/services/sync/host_owned_setting_keys.dart:6-16` |
| API | **No API handler reads features or profile** (`AppConfig.features` is not referenced under `lib/services`). Routes: `api_handler.dart:186-196`. | grep `lib/services` |
| Permissions | 2041-line registry. `masterList` entries carry a `category` (pos 59, products 16, hr 15, sales 15, reports 15, purchases 14, settings 13, tables 12, bookings 11, dashboard 11, treasury 10, inventory 7, accounting 6, assets 3, einvoice 3, delivery 3, kitchen 3, manufacturing 2, loyalty 2, distribution 2, branches 1, ...). These are counts from the literal `'category':` strings; entries built another way may be missing. | `lib/core/permissions/permission_codes.dart:1119+`, `permission_master_entries_mid.dart` |
| Phone bootstrap | No capability/edition fields in `/api/m1/info` or the POS bootstrap (no match for `capabilit`/`features`/`edition` under `lib/services/api`) | grep |
| `mode_activator.dart` | Commits the **deployment mode** (server/client/mirror), not the license; unrelated to editions except that only the main server holds the license | `lib/services/deployment/mode_activator.dart:58-98` |

**Conclusion:** the module-scoping machinery (profiles, flags, dependency graph, screen registry) already exists. What is missing is **(a)** a signed entitlement that caps it, **(b)** enforcement outside the desktop navigation (API, permissions, cloud, phones), and **(c)** protection of the profile/flag settings.

## B.1 Carrying edition and modules in the license (signed)
Payload (same `PP2` envelope; `v` stays 2 so older builds still verify; new fields optional):
```json
{"v":2,"machineId":"…","issuedAt":"…",
 "edition":"lite|restaurant|trade|full",
 "modules":["restaurant","delivery",...],      // optional explicit add-ons beyond the edition
 "limits":{"branches":1,"warehouses":2,"users":5,"devices":{"pos":2,"warehouse":1,"admin":1}},
 "type":"perpetual|subscription|trial","expiresAt":null,"licenseId":"L-…"}
```
- **Backward compatibility:** a key without `edition` = `full` (existing customers keep everything).
- The issuer gains `--edition`, `--modules`, `--limits`, `--type` and `--expires`. Keep a ledger of `licenseId` values.
- **Entitlements** are computed **only** from the verified key at each boot (and on activation) and held in memory (`TrialState`-like `EditionState`). They are never trusted from a setting. A cached copy may be stored for display but is re-verified.
- **LAN clients / mirror:** the license is bound to the **main server** machine. Clients receive the entitlement through `/api/m1/info` and the sync bootstrap. Enforcement that matters is on the server (API), so a tampered client gains nothing it can write.

## B.2 FeatureGate design (one source, enforced everywhere)
1. **Registry** `lib/core/edition/module_registry.dart` (pure Dart, data only):
   - `ModuleId` enum.
   - `ScreenId → ModuleId`.
   - Permission `category`/code → `ModuleId`.
   - API path prefix → `ModuleId`.
   - Snapshot kind → `ModuleId`.
   - `FeatureKey → ModuleId`.
   - Structural tests: every `ScreenId` (`screen_id.dart:26-274`), every `masterList` code and every registered route prefix maps to a module or explicitly to `core`.
2. **Effective gate:** `FeatureGate.isOn(m) = entitled(m) && configured(m)`. `entitled` comes from the license, or the trial edition. `configured` comes from the existing `FeaturePolicy` (profile + overrides), which can only switch an entitled module off, never on. Clamp inside `FeatureValidator`/`featureFlagsProvider` so the 905+ `AppConfig.features.*` call sites inherit it (`app_config.dart:5-8`).
3. **Desktop navigation + route guard:** intersect in `selectAllowedScreenIndexes(... flavorAllowed:)` (`auth_providers.dart:1254-1260`). `_navigateToScreenImpl` already refuses indices outside `allowedIndices` (`app_main_screen_navigation.dart:32-35`). Also apply it to shortcuts and `onNavigate` (`:464-466`, uses the same list).
4. **Permissions (strongest single point):** `effectivePermissions = granted − codes(disabledModules)` in the permission resolution used by `ApiUserCtx.requirePermission` (`api_user_context.dart:48`) and the desktop `userHasPermission`. Every gated route and button then fails closed, and the cloud mirror (`/desktop/users` permissions) and the phone `MobileUser.permissions` inherit it automatically.
5. **API routes:** a router middleware before route dispatch (`api_handler.dart:186-196`) → `403 {code:'module_disabled', module}` by path prefix. It covers routes gated by core codes, e.g. `/api/floor-plan`, `/api/table-reservations`, `/api/bookings/*`, `/api/fixed-assets*`, `/api/manufacturing/*`, `/api/landed-costs/*`, `/api/commercial-papers*`, `/api/regions*`, `/api/m1/wh/*` (warehouse app), table guest routes (`routes/api_table_guest_routes.dart`). Reads of historical data used by core reports stay allowed.
6. **Reports:** report tabs keyed by `reports_*` codes (`permission_codes.dart:620-662`, e.g. `reports_delivery_recon`, `reports_order_type`) fall out via step 4; the report builder data-source list is filtered by module.
7. **Permission editor:** hide codes whose module is off (group by `category`). The role grant matrix keeps the stored rows untouched (no schema or data change).
8. **Cloud / admin app:** the desktop snapshot builder skips kinds of disabled modules (e.g. `approvals.leave`/`approvals.payroll` when HR is off, `admin_snapshot_builder.dart:213-224`). The executor rejects commands of disabled modules (`module_disabled`).
9. **Phone apps:** add `edition` + `modules[]` + `limits` to `/api/m1/info`, `/api/m1/pos/bootstrap`, `/api/m1/wh/session` and the cloud `company` block. Apps hide tabs; the server is still authoritative.
10. **Settings hardening:** add `business_profile` and `feature.*` to the host-owned/sync-blocked keys (`host_owned_setting_keys.dart`, `setting_sync_strategy.dart:107-113`), or accept them only if `FeatureGate` allows. Audit attempts (the pattern already exists at `api_data_system.dart:53-60`).
11. **Seats:** pairing refuses beyond `limits.devices.<kind>` (`lan_pairing_service.dart`, cloud `issuePairingCode`); branch and warehouse create refuse beyond limits.

## B.3 Module list (derived from code) and proposed matrix

| Module | Code footprint (ScreenId / FeatureKey / perms / API) | Lite | Restaurant | Trade/Distribution | Full |
|---|---|---|---|---|---|
| **core**: POS, sales invoices/returns, purchases/returns, inventory (1 warehouse), treasury, basic accounting (CoA, journals, GL, trial balance, financial statements), parties, reports, users/roles, settings, templates, activity log | ScreenId 0,1,4-6,8-12,17-19,27,29,32,36,44,45,48-50,56,62,64,67-69,73,76,77; `coreAccounting/Inventory/Sales/Treasury` locked (`feature_dependency_graph.dart:80-85`) | ✔ | ✔ | ✔ | ✔ |
| offers + pricing rules | 2, 55; `posOffers`; perms `offers` | ✔ | ✔ | ✔ | ✔ |
| scale / PLU | 21; `posScale`, `posWeightDialog` | ✔ | ✔ | ✔ | ✔ |
| restaurant (tables, kitchen, floor plan, modifiers, courses, guest QR bill) | 3, 14, 72; `posTables`(requires main + kitchen), `posKitchen`, `restaurantModifiers/Courses`; perms `tables` 12, `kitchen` 3; `/api/floor-plan`, `/api/table-reservations`, table guest routes | — | ✔ | — | ✔ |
| delivery | `posDelivery`; perms `delivery` 3; `reports_delivery_recon`; purpose `delivery_revenue` (`account_purpose_registry.dart:446`) | — | ✔ | ✔ | ✔ |
| bookings | 61; `posReservations`; perms `bookings` 11; `/api/bookings/apply-deposit` | — | ✔ | — | ✔ |
| loyalty | 23; perms `loyalty` 2; purposes `loyalty_*` (`account_purpose_registry.dart:351-378`) | — | ✔ | add-on | ✔ |
| multi-warehouse / WMS (locations, warehouse card, transfers, counts, warehouse phone app) | 20, 42, 89-92; `enterpriseWarehouses`; `/api/m1/wh/*` | 2 wh | ✔ | ✔ | ✔ |
| multi-branch + regions (+ mirror deployment) | 13, 39, 60; `enterpriseBranches`, `enterpriseRegions` | 1 | add-on | ✔ | ✔ |
| orders & quotations | 30, 37, 75 | — | — | ✔ | ✔ |
| distribution / reps (rep app, cloud field docs) | 24/78; perms `distribution` 2; cloud `field_*` | — | — | ✔ | ✔ |
| cheques / commercial papers + cheque books | 34, 70; `enterpriseCommercialPapers` | — | — | ✔ | ✔ |
| landed costs / import purchases | 41, 71 | — | — | ✔ | ✔ |
| cost centers + budgeting | 33, 46 | — | — | ✔ | ✔ |
| advanced treasury (bank reconciliation) | 53, 54 | — | — | ✔ | ✔ |
| fixed assets | 35, 65, 66; perms `assets` 3; `/api/fixed-assets*` | — | — | — | ✔ |
| manufacturing / recipes (BOM) | 25; `enterpriseManufacturing`; `/api/manufacturing/action`, `/api/sale-bom-consumptions`; purpose `wip` | — | recipes only* | — | ✔ |
| HR / payroll / attendance / commissions | 16, 51, 52, 79-86; `enterpriseHr`; perms `hr` 15; purpose `salary_expense` | — | add-on | add-on | ✔ |
| e-invoicing | 22; perms `einvoice` 3 | add-on | add-on | add-on | ✔ |
| analytics / report builder / indicators / finance performance | 15, 43, 87, 88 | — | — | ✔ | ✔ |
| mobile apps (seats) | admin / cashier / warehouse / rep device kinds | admin 1 | admin 1, pos 2 | admin 2, wh 2, reps N | by licence |

\*A restaurant needs recipe depletion on sale (BOM) without the full manufacturing screens. Split `manufacturing` into `recipes` (depletion engine, core-adjacent) and `manufacturing` (orders, WIP).

## B.4 Hidden dependencies that break when a module is off
1. **Loyalty → sales posting:** the `loyalty_liability` purpose applies to `sales_invoice` and `sales_return` (`account_purpose_registry.dart:351-356`). If loyalty is off, the sale must stop earning points, but existing liability and redemption must still post correctly on returns of old invoices.
2. **Recipes/BOM → sale cost:** auto-depletion on sale (`presentation/screens/widgets/manufacturing/bom_tab.dart:486-510`, `/api/sale-bom-consumptions` `api_routes_read.dart:67`). Turning manufacturing off must **not** change how existing recipe products cost and deplete (see the split above).
3. **Tables ⇄ POS and kitchen:** hard `requires` and a conflict with invoice mode (`feature_dependency_graph.dart:33, 75`). Open table orders and held sales live in core tables, so the downgrade must check for none open.
4. **Cheques → vouchers:** receipt vouchers and the receivable purpose include `cheque` documents (`account_purpose_registry.dart:149,164`). The cheque payment method must disappear from voucher and POS forms when the module is off.
5. **Multi-branch → everywhere:** `user_branch_access`, branch-scoped snapshots, LAN pairing by branch, mirror mode. Downgrading to 1 branch while more than one active branch has data → blocked.
6. **HR ⇄ distribution:** rep commissions (`hrCommissions`, 86) depend on both. The admin app approvals for leave and payroll depend on HR.
7. **Reports:** `reports_delivery_recon` and `reports_order_type` (`permission_codes.dart:659-662`) read restaurant/delivery data. The report builder may expose module tables.
8. **Permission codes and role seeds:** `screenActionCodes` (`screen_access_resolver.dart:45+`) and `role_grant_matrix.dart` grant module codes by default. They must be filtered, not deleted.
9. **Auto-created accounts:** `account_purpose_repair.dart:40-52` creates WIP and loyalty accounts regardless. This is harmless: they stay with zero balance and nothing needs to change.
10. **Cloud:** field-rep documents (`server/lib/src/service/field_*.dart`) keep flowing if a rep app stays paired, so pairing and cloud ingestion must refuse when distribution is off.

## B.5 Data of a disabled module
- **Kept and untouched** (no schema or data change). **Hidden** from navigation and the permission editor. **Writes blocked** (API 403, DAO-level guard for the critical posting paths). **Historical postings stay visible** in core accounting (GL, trial balance and financial statements are built from journal lines, so totals stay correct).
- Module-specific read screens are not reachable. Offer a read-only "archive" export (CSV/PDF) of module data before a downgrade.
- Re-enabling (upgrade) restores everything instantly, because nothing was deleted.

## B.6 Upgrade / downgrade
- **Upgrade:** activate the new key → entitlements widen → the module becomes `entitled`. The profile/feature config may still need switching on (wizard prompt). Permissions for new modules are not granted automatically except to system admin; offer "apply default grants for module X" through `role_grant_matrix`.
- **Downgrade:** activating a lower key first runs a **pre-flight checklist**: no open tables or kitchen orders, no unposted payroll, no in-progress manufacturing orders, at most N branches and warehouses with stock, no paired devices beyond seats, no pending cloud commands for the module. If any check fails, refuse with an Arabic list. If all pass, entitlements narrow and the data becomes dormant (B.5).
- The edition change is audit-logged as `AuditLevel.critical` (same as `profile_changed`, `business_profile_provider.dart:245-249`).

## B.7 Trial interaction
- Unactivated = trial of **Full** (to showcase) with the owner's limits: 50 journals, 50 invoices, 50 items (`rc1_additional_requirements.md` §3). Alternatively, the activation tool can issue `type:"trial"` keys with `edition` + `expiresAt` + `limits` (a "Restaurant trial").
- Limits come from the signed key when present. The unsigned `trial_policy` setting is only a default and is already API-blocked (`host_owned_setting_keys.dart:11`), but it remains editable in the local DB. Prefer compile-time defaults + key limits and treat the setting as display only.
- Remove or replace the dead `TrialGuard.lockedScreens` with `FeatureGate`, so there is one mechanism.

## B.8 Risks (Part B)
1. Profile and flags are plain settings writable via API and sync, so the editions are bypassable until B.2 step 10 is done.
2. Posting side-effects (loyalty, recipes, cheques) can make "module off" change accounting outcomes, so golden GL tests are needed per edition.
3. Coverage gaps: about 150 flat `/api/*` routes plus `/api/m1/*`. A missing prefix map leaves a module reachable by script; the structural test must fail on any unmapped route.
4. Machine-bound key vs. server reinstall or hardware change: support burden. Keep `licenseId` re-issue in the tool.
5. Two brands (UralCash vs PicPos) branch inside `ScreenRegistry` (`screen_registry.dart:550, 569, 582`). The edition matrix must not alter UralCash's byte-pinned lists.

## B.9 Tests
- Unit: verifier accepts old keys (→ full) and new keys; tampered edition → reject; `FeatureGate` clamp truth table; dependency-graph closure per edition.
- Structural: every ScreenId, permission code, route prefix and snapshot kind maps to a module.
- Desktop widget: navigation per edition (golden list of visible screens for each edition × brand).
- API: 403 matrix — for each edition × each module route, `module_disabled`; core routes 200.
- Permission: `effectivePermissions` strips disabled codes; the editor hides them.
- Golden GL: same scenario (sale with loyalty, recipe product, cheque receipt) under Full vs Lite gives the expected postings.
- Downgrade pre-flight: each blocker refuses, then passes after cleanup. Upgrade restores.
- Phones: bootstrap carries modules and tabs hide. The server still rejects direct calls.
- Settings hardening: `POST /api/settings {"business_profile":"unified"}` → blocked and audited.

## B.10 Phased plan (2-hour sessions)

| # | Item | Sessions | When |
|---|---|---|---|
| B-1 | License payload fields + issuer flags + verifier → `EditionState` (missing = full) + tests | 2 | **RC1** (so RC1 keys already carry `edition:"full"`; no re-issue later) |
| B-2 | Block `business_profile`/`feature.*` writes via API and sync (host-owned) + audit + test | 1 | **RC1** (closes an existing hole) |
| B-3 | Module registry + structural mapping tests (screens, permissions, routes, snapshot kinds) | 4 | After RC1 |
| B-4 | `FeatureGate` clamp in validator/providers + navigation intersection | 3 | After |
| B-5 | `effectivePermissions` filter + permission editor + role-grant filtering + reports | 3 | After |
| B-6 | API middleware (`module_disabled`) + 403 matrix tests | 4 | After |
| B-7 | Cloud snapshot and executor filtering + phone bootstrap capabilities + app tab hiding (3 apps) | 4 | After |
| B-8 | Device and branch seats limits | 2 | After |
| B-9 | Downgrade pre-flight + upgrade grant helper + activation dialog edition UI + archive export | 4 | After |
| B-10 | Trial per edition / limits from key (merged with §3 trial work) | 2 | After (§3 itself is RC1) |
| B-11 | Golden GL per edition + E2E per edition boot | 4 | After |

Total ≈ **33 sessions**; RC1 part = **3 sessions** (B-1, B-2).

---

# Final report

- **File:** `.agents/qa/admin_app_and_editions_study.md` (this file; size is reported in the agent's reply).
- **Part A — feasible: yes, on the existing cloud channel.**
  1. The cloud channel is already in place end to end: signed snapshots plus commands through `relay_queue`, executed on the desktop with permission re-checks and one execution guaranteed.
  2. Items, warehouses, invoices and fixed-period reports can be served as new signed snapshot kinds without a new transport. The camera and `ProductSearchIndex` already exist.
  3. Manual journals come as a `journal.create` command that is always a draft, approved by a different user; the DAO already enforces maker-checker.
  4. Money actions need `/manage/step-up`, server-side TOTP and `FLAG_SECURE` first. Approvals buttons are view-only in production today.
  5. Full parameterised reports, invoice issuing and LAN direct need the unbuilt query relay (M-2) and `/api/m1/admin/*`, so they come after RC1.
- **Part B — feasible: yes, without a schema change.**
  1. The `PP2` signed JSON accepts `edition`/`modules`/`limits`.
  2. Profile/feature/screen-registry machinery already exists.
  3. What is missing is a signed **entitlement cap**, enforced in one permission filter + API middleware + navigation + cloud + phone bootstrap.
  4. Data of a disabled module stays dormant and is restored on upgrade.
  5. A downgrade is refused while open module state exists.
- **5 biggest risks:**
  1. Edition bypass through the plain `business_profile`/`feature.*` settings (API- and sync-writable today).
  2. Money commands over the cloud without step-up/TOTP, with a 7-day command expiry.
  3. Hidden posting dependencies: loyalty, recipe/BOM depletion, cheques, multi-branch.
  4. RC1 schedule (17/12/2026) versus about 21 admin sessions plus the other RC1 items. Approvals being view-only in production shows how much is untested on a real phone.
  5. Snapshot size and staleness for the item catalog (chunking, 5–15 minute freshness, desktop offline).
- **Recommended order:**
  1. A-P0a and A-P0b (2 sessions).
  2. B-1 and B-2 (3 sessions).
  3. A-P1 and A-P2 (6).
  4. A-P3 (3).
  5. A-P4 (3).
  6. A-P5 (5).
  7. RC1 phone QA (2).

  That is about **24 sessions for RC1**. A-P6 (4) is a stretch goal. After RC1: A-P7 → A-P8 → B-3…B-11 → A-P9/A-P10/A-P11.
- **Limits of this study:**
  - Nothing was executed (no tests, builds or HTTP).
  - Permission category counts are regex counts of literal entries.
  - The exact internals of `postVoidSale` and `createJournalEntry` reuse from the executor were not traced line by line.
  - Snapshot payload size for large catalogs is an estimate.
