# Home ↔ Financial Performance split: gap analysis and implementation plan

- **Source notes:** «ملف ملاحظات التطوير رقم 02 — الشاشة الرئيسية وشاشة الأداء المالي» (11 Nov 2026). Inputs: `D:\qa\design-pdfs\doc1_p1.png`, `doc1_p2.png` and the extracted `.txt` files.
- **Repo state:** `D:\PICPOS-ERP`, branch `feat/invoice-designer-phase1-20261108`, HEAD `6bcce982`.
- **Mode:** read-only analysis. No repo source was edited, and nothing was built, run or tested. Line numbers are from HEAD.
- **Scope:** PicPos brand only (`Brand.isPicPos`). The UralCash `lib/presentation/screens/dashboard_screen.dart` is untouched, per the note «عدم تغيير الشاشات الأخرى».
- **Image detail limit:** reference images (2) and (3) are small in the rendered PNGs. Exact KPI labels and numbers in them can't be read reliably, so the layout below follows their structure, not their literal values. The notes themselves say they show layout only.

---

## 0. TL;DR

1. Today there is **one** PicPos home: `DashboardPicposScreen` (index 0, `dashboard_access`). It mixes general content (low-stock banner, quick actions) with sensitive money figures: net revenue, net profit, cash+bank, a profit-margin gauge and a revenue donut.
2. Sensitive values are hidden **only in the UI**, by `PermissionGuard`. `dashboardKpiProvider` and `dashboardCashBalanceProvider` run their queries for **every** user who opens the home, whether or not they hold the permission. That directly breaks note 05.
3. Three of the money cards use `allowManagerOverride: true`, so a manager can type a password and unlock the value for 2 minutes. This conflicts with note 05 «لا تُعرض … دون صلاحية».
4. There is **no HTTP API for any report or dashboard aggregate**:
   - The server-host desktop queries PostgreSQL in-process.
   - Client desktops query their **local SQLite**, filled by `/api/sync/pull`. That pull is branch-scoped but **not permission-scoped**, so `journal_entries`, `sales_invoices`, `safes` and the rest are on the device anyway.
   - The browser reads through `/webdb`, which is filtered per table by `WebTablePolicy`.

   So "server/query-level" enforcement means: (a) a guarded query service that checks the permission against the DB before any SQL runs (this works on all three runtimes), plus optionally (b) new API endpoints with `requirePermission` for client devices (Phase 3).
5. Most of the raw data already exists: the income statement keys (`grossProfit`, `expenseDetails`, `outputVatNet`, …), the monthly series, AR/AP aging, safes with cash/bank via `safeType`, cheques due, pending approvals and notifications. What is missing:
   - an AR/AP **total** that is branch-scoped (`getTotalReceivables` exists but ignores branches and is unused)
   - a unified "latest movements" query
   - a two-series bar chart; it needs checking whether `PicPosReportChart` can draw one
6. **Proposal:**
   - New permission `dashboard_finance_view`, plus an optional second one, `dashboard_party_balances_view`.
   - New screen `ScreenId.financePerformance(88)` «الأداء المالي» under the `home` sidebar group.
   - The home is rebuilt as a general screen. Its money cards are hidden **and not fetched** without the permission.
7. **Biggest mechanical risk:** `lib/data/providers/auth_providers.dart` has only **113 bytes** of file-size-ratchet headroom (83118 / 83231), and that is where the sidebar entry and `screenPermissionMap` live. See §6.

---

## A. What the app has today

### A.1 Home screen (PicPos)

| Item | Where | Notes |
|---|---|---|
| Screen builder | `lib/app_main_screen_catalog.dart:6-15` | `Brand.isPicPos ? DashboardPicposScreen(onNavigate) : DashboardScreen(onNavigate)` |
| Screen | `lib/presentation/dashboard_picpos/screens/dashboard_picpos_screen.dart` (1131 lines, 45,420 B; ratchet baseline 49,542 B) | Header «لوحة القيادة» / «نظرة سريعة على المبيعات والمخزون والصناديق» (`:362-364`) |
| Filter bar | same file `_DashboardFilterBar` `:801-1029` | Date range + chips اليوم/أمس/الشهر/السنة + branch dropdown. Writes `dashboardFilterProvider`. ⚠️ The branch list comes from `branchRepositoryProvider.getBranches()` (`:968`), **all branches, not scope-filtered**. The DAO still ANDs the auth scope (`accounting_reports_dao.dart:80-88`), so a restricted user who picks a foreign branch gets 0, not a leak. The UI is still wrong for note 04 «بحسب صلاحيات المستخدم». `FinancialFilterBar` (`lib/presentation/analytics_picpos/fin_filter_bar.dart`) already filters branches by `branchScopeProvider`. |
| Low-stock banner | `:91-139` | `PermissionGuard(dashboardAlerts)`, no override. Source `lowStockProductsProvider` (`inventory_providers.dart:251`) → `product_crud_dao.dart:987-992`: global `current_stock`, **no branch scope, no permission check**. |
| KPI grid | `_PicPosKpiGrid` `:378-508` | صافي الإيراد (`dashboard_sales_today`, **override**), عدد الفواتير (**ungated**), إجمالي الصناديق والبنوك (`treasury_balance_view`, **override**), صافي الربح (`dashboard_profit`, **override**) |
| Profit-margin gauge + revenue donut | `:142-198`, `:606-722` | `PermissionGuard(dashboardChart)`, fallback hidden. Widgets: `dashboard_picpos/widgets/picpos_gauge.dart`, `picpos_donut.dart` (custom painters, no fl_chart) |
| Deferred-metrics notice | `:760-794` | «نسبة التحصيل، توزيع طرق الدفع، تحقيق الهدف الشهري» shown as "not available" |
| Getting-started checklist | `:206` | `GettingStartedChecklist` |
| Quick actions | `:209-315` + `_QuickActionCard` `:1034-1131` | 8 fixed tiles calling `onNavigate(17\|1, 4, 9, 11, 44, 45, 8, 25)`. **No permission check on the tiles.** Navigation silently ignores disallowed indexes (`app_main_screen_navigation.dart:32-41`), so a tile can be a dead button. |

**Data providers behind the home** (`lib/data/providers/dashboard_filter_provider.dart`):
- `dashboardFilterProvider` (`:63`) defaults to today. It is also written by `AnalyticsDashboardScreen` (`analytics_dashboard_screen.dart:95`).
- `dashboardKpiProvider` (`:110-155`) runs `getIncomeStatement` and `getSalesAnalytics` with `allowedBranchIds` from `branchScopeProvider`.
  - It has **no permission check**.
  - It is invalidated on every write to `journal_entries`, `journal_entry_lines` and `sales_invoices` (`dashboardDataChangeProvider` `:101`).
- `dashboardCashBalanceProvider`: `treasury_providers.dart:114-123`. It is branch-scoped through `scopedSafesProvider` (`:43-56`) and has **no permission check**.

**Other consumers:**
- `dashboardKpiProvider` is also read by the UralCash `dashboard_screen.dart:30`.
- Tests that read it: `test/phase7/live_dashboard_reconciliation_defects_test.dart:130`, `test/audit_repro/financial_statements/fs_01_cycle_reconciliation_test.dart:150,195`, `fs_03_journal_dashboard_test.dart:117`, `test/widget/screens_contrast_audit_test.dart:281`.
- **Consequence:** do not add a permission check *inside* `dashboardKpiProvider`. Wrap it instead (§B.5).

### A.2 Existing finance and analytics screens

| Screen | Index / permission | What it shows |
|---|---|---|
| `AnalyticsPicposScreen` (`lib/presentation/analytics_picpos/screens/analytics_picpos_screen.dart`, 1072 lines, baseline 40,620) | `ScreenId.analytics` (15) → `analytics_view` (`auth_providers.dart:1144`) | 12-month trend/regression/seasonality; KPIs صافي المبيعات / هامش الربح الإجمالي / متوسط الفاتورة / عدد الفواتير / المصروفات التشغيلية |
| `FinancialIndicatorsPicPosScreen` (`lib/presentation/analytics_picpos/financial_indicators_picpos_screen.dart`) | `ScreenId.financialIndicators` (87) → `reports_view` (`auth_providers.dart:1193`); added to the profile list only through `ScreenRegistry.withPicposFinancialIndicators` (`screen_registry.dart:461-470`) | Ratio groups and a risk panel. Its scope-first rendering pattern (`:61-83`) is the template for the new screen. |
| Financial statements / trial balance | `reports_view` (`auth_providers.dart:1192,1199`) | |
| AR aging | `reports_picpos/screens/ar_aging_report_picpos_screen.dart:121-122` | Uses `arAgingReportProvider` (`report_providers.dart:34`), branch-scoped. `customersOnly: true` gives AR, `false` gives AP. |

There is **no "financial manager dashboard" screen**. «مدير مالي» exists only as a role name (`database_seeder_permissions.dart:722`, `user_dao.dart:565-571` for full branch access, `admin_home_settings_picpos.dart:296`).

### A.3 Data sources usable by the new screens

| Need | Existing source | Branch-scoped? | Gap |
|---|---|---|---|
| Net sales / gross profit / net profit / expenses / output VAT | `getIncomeStatement` (`reporting_repository_impl.dart:497` → `accounting_reports_dao.dart:231`). Keys: `totalRevenue, salesReturns, outputVatNet, netRevenueInclVat, totalCOGS, grossProfit, totalExpenses, totalDepreciation, operatingProfit, netProfit, otherIncome, otherExpense` + `revenueDetails, cogsDetails, expenseDetails, depreciationDetails, otherIncomeDetails, otherExpenseDetails` (`reporting_repository_impl.dart:425-449`) | yes (`allowedBranchIds`) | none |
| Invoice count | `getSalesAnalytics` (`reporting_repository_impl.dart:94`) | yes, via `warehouseIds` + `allowedBranchIds` | none |
| Monthly sales/profit bars | `getMonthlyPerformanceSeries` (`sales_analytics_dao.dart:480`, repo `:27`): sales, cost, expense per `YYYY-MM` | yes | ⚠️ Built from sales documents, **not the GL**. The bars can disagree with the GL-based KPI cards. Decide (Q7). |
| Expense composition donut | `expenseDetails` (GL, per account) or `monthlyExpenseSummaryProvider` (`providers.dart:469` → `operational_expenses_dao.dart:635`) | GL: yes | Top-N + «أخرى» grouping is new (pure function) |
| Cash and banks | `scopedSafesProvider` / `SafeData.safeType == 'bank'` (convention at `commercial_papers_dialogs.dart:14`) | yes | Cash vs bank split is new (pure function). It is a **live snapshot**, not a period figure. |
| VAT | `outputVatNet` (period); `vatReconciliationProvider(({year, month}))` (`report_providers.dart:17` → `accounting_reports_dao.dart:1475`) | needs checking | Month-based only; field set not read here |
| AR / AP totals | (a) `getTotalReceivables/Payables` (`party_balances_dao.dart:96-119`: `SUM(parties.balance)`, **not branch-scoped**, unused by UI); (b) `arAgingReportProvider` (per-party rows, branch-scoped, heavy); (c) GL control-account balances (balance-sheet path) | (a) no / (b) yes / (c) yes | Need a cheap, branch-scoped **total** (Q2) |
| Overdue AR | `ArAgingRow` buckets; `projections.dart:488` `overdue` | yes | Count/total helper is new |
| Cheques due | `getPapersDueSoon({withinDays=7})` (`commercial_papers_dao.dart:977`) | needs checking | No provider yet |
| Pending approvals | `getPendingApprovalsForUser` (`approval_workflow_dao.dart:161`), `getPendingApprovalEntries` (`accounting_dao_reads.dart:1115`) | — | No provider yet |
| Notifications | `latestNotificationsProvider`, `unreadNotificationsCountProvider` (`presentation/widgets/notifications/providers/notification_provider.dart:26,34`) | — | none |
| Latest sales documents | `getSalesInvoicesPaged` (`sales_dao.dart:202`), `getSalesInvoicesBySaleType` (`sales_analytics_dao.dart:796`) | check whether `allowedBranchIds` is supported | maybe a thin scoped wrapper |
| Latest movements across doc types (image 3) | Only treasury (`treasury_transactions_dao.dart:123/145`, `scopedRecentTransactionsProvider` `treasury_providers.dart:62`) and stock (`inventory_dao.dart:34`) | treasury yes | **Missing:** a UNION query over sales/purchase invoices, returns, receipt/payment vouchers and manual journals |

**Charts:**
- `fl_chart: ^1.1.1` is in `pubspec.yaml:57`, but only `analytics_dashboard_screen.dart` (UralCash) and `expenses_report_screen.dart` use it.
- The PicPos kit has `picpos_shell/picpos_report_chart.dart` (vertical bars), `picpos_bar_list.dart` (horizontal bars), and the dashboard's `PicPosDonut` and `PicPosGauge`.
- Recommendation: stay on the PicPos kit for visual identity. If `PicPosReportChart` can't draw two series per month (not verified), add a new `picpos_grouped_bar_chart.dart` instead of growing the shared one.

### A.4 Navigation, screens and the sidebar

- **Screen indexes:** each one is declared twice, in `lib/core/navigation/screen_id.dart` (`ScreenId`, highest `financialIndicators(87)` `:259`) and `lib/core/enums/app_screen.dart` (`:137-138`). The two must match.
- **Sidebar groups** (PicPos): `auth_providers.dart:647-668`. `home` = 'Dashboard' `:648`, `accounting` = 'الإدارة المالية' `:660`, `reports` `:666`.
- **Sidebar items:**
  - `Dashboard` NavItemDef is at `auth_providers.dart:783` (`index: 0`, `PermissionCodes.dashboardAccess`, `group: 'home'`).
  - The الإدارة المالية items are at `:889-901`.
  - Items are hidden by `selectMenuItems` (`screen_access_selectors.dart:16-57`), and cashiers who aren't admin get `hideDashboard` (`auth_providers.dart:1111`).
- **Screen gating:** `screenPermissionMap` (`auth_providers.dart:1127+`) → `userAllowedScreensProvider` (`:1230-1274`). Navigation ignores disallowed indexes.
- **Profile/flavor lists:** `lib/core/navigation/screen_registry.dart` (per-profile lists; PicPos add-ons via `withPicpos*` in `forProfile` `:518-529`).
- **Default landing screen:** `resolveDefaultScreenIndex` (`lib/core/navigation/default_screen_resolver.dart:31-46`) is permission-aware, with an admin picker in `admin_home_settings_picpos.dart:196`.
- **Web:** `lib/web/web_screen_registry.dart:74-75` (dashboard → `DashboardPicposScreen`), `web_screen_scope.dart:20,73,93`, `web_dashboard_preview.dart:9-21`.
- **Unrelated issue (reported, not fixed):** the omnibox screen list `lib/presentation/widgets/omnibox/global_search_omnibox.dart:116-136` uses indexes that look shifted by one against `AppScreen` (sales 16 vs 17, purchases 8 vs 9, treasury 9 vs 10, reports 10 vs 11, and 7 is reserved).

### A.5 Permissions: how they work today

- **Constants:** `lib/core/permissions/permission_codes.dart`.
  - Dashboard codes are at `:205-236`: `dashboard_access, mobile_admin_access, dashboard_sales_today, dashboard_sales_total, dashboard_profit, dashboard_customers, dashboard_chart, dashboard_top_products, dashboard_alerts, dashboard_pending_orders`.
  - `treasury_balance_view` is at `:552`.
  - `reports_*` codes are at `:618-660`.
- **`masterList`** (`:1115-1995`; dashboard entries at `:1256-1306`) is the runtime source for the permissions table.
- **`categoryNames`** (`:1998-2030`; `'dashboard': 'لوحة التحكم'`) supplies the roles-editor labels.
- **`nonToggleable`** (`:1029-1107`) lists codes that have no enforcement point and are hidden from the editor. Note that `test/unit/permission_enforcement_coverage_test.dart` requires every toggleable code to be enforced somewhere.
- **Fresh-install seeding:** `lib/data/database/database_seeder_permissions.dart` (58,955 B; baseline 62,492).
  - Roles are looked up by Arabic name (`:710-746`).
  - Admin gets everything except `criticalFinancialOps` (`:761-774`).
  - Financial manager = accountant list (`:886-939`) + `financialManagerExtraPerms` (`:944-964`).
  - **Owner policy already in the code** (`:814-819` and `role_grant_matrix.dart:164-173`): `dashboard_sales_today`, `dashboard_chart`, `dashboard_profit` and `treasury_balance_view` are "money data" and are deliberately granted to **no** operational role, only admin.
- **Existing installs:**
  - `PermissionsDao.syncAllPermissions()` (`permissions_dao.dart:455-526`) inserts missing `masterList` codes at every boot and auto-grants them to **admin only**.
  - Other roles depend on `RoleGrantMatrix.defaultGrants` (`lib/core/permissions/role_grant_matrix.dart:54`; 26,998 B, not baselined, so the cap is 30,720) and the manual «منح الصلاحيات الافتراضية» button (`grantMissingDefaults`).
  - `test/unit/role_grant_matrix_test.dart` fails if the seeder and the matrix disagree.
  - Schema migrations were used for permission moves before (v154). The current schema is `database.dart:668` → 199, and the next step would go into `migrations/epoch_3_v196_v205.dart` as v200.
- **UI guard:** `lib/presentation/widgets/permission_guard.dart`.
  - `PermissionGuard(permission, fallback, allowManagerOverride, actionName, …)` (`:142-244`) fails closed while permissions load and lets admin bypass except for critical codes.
  - Manager override opens a 2-minute section unlock (`:470`). The file's own comments (`:117-140`) say not to use override on displayed amounts.
  - `PermissionMaskedText` (`:22-47`, placeholder `'••••'`).
- **Non-widget checks:** `hasPermissionProvider` (`auth_providers.dart:576-586`, uses the originally logged-in user and DB `userHasPermission`, admin bypass included) and `currentUserPermissionsProvider` (`:561`).
- **Branch scope:** `branchScopeProvider` (`lib/data/providers/branch_scope_provider.dart:157-292`). `allowedBranchIds == null` means full access, which is granted by **role name** (`'مدير النظام'`, `'مدير مالي'`, user 1; `user_dao.dart:565-571`), not by a permission code. `isEmptyScope` fails closed.
- **"Hide balances" feature:** none exists. A grep for `hideBalance`, `إخفاء الأرصدة` and `sensitiveValue` found nothing.

### A.6 Server mode: where the numbers actually come from

- `reportingRepositoryProvider` (`repository_providers.dart:157-160`) is always the local `ReportingRepositoryImpl(databaseProvider)`.
- **Server host:** `AppDatabase.withExecutor(openPostgresConnection…)` (`main.dart:224-236`). Queries run in-process against PostgreSQL.
- **Client desktop:** local SQLite + HTTP sync (`main.dart:245-252`). Reports run on local rows pulled by `/api/sync/pull` (`api_routes_auth_public.dart:31`, `api_get_sync_pull.dart`). The allow-list includes `sales_invoices`, `journal_entries`, `safe_transactions`, `safes` and `commercial_papers` (`api_sync_pull_tables.dart:20,36-38`). Rows are **branch-scoped** (`:156-171`) but **not filtered by user permission**, so a client device already holds the GL rows of its branch.
- **Browser:** Drift remote DB over `/webdb`. Every table is filtered by `WebTablePolicy` (`lib/core/permissions/web_table_policy.dart:45-404`) via `web_read_policy_interceptor.dart`; GET routes go through `WebHttpReadGate` (`web_session_guard.dart:142-213`).
- **HTTP API:** routes are in `api_handler.dart:174-186` and `routes/api_routes_*.dart`. Handlers gate with `ApiUserCtx.requirePermission(request, db, code)` (`api_user_context.dart:48-100`, 401 when there is no live user, 403 with `{"error":"User #id lacks permission: code"}`). **No dashboard or report aggregate endpoint exists.**
- **Test templates for 403 checks:** `test/unit/api_user_context_test.dart`, `test/unit/api_data_handler_perm_gates_test.dart`, `test/integration/web_users_leak_test.dart`, `test/unit/api_web_session_test.dart:178`.

---

## B. Gap analysis, note by note

### Note 01: split the two screens; the financial screen gets its own permission

**Exists:** a single home (index 0) that holds both general and financial content. The analytics (15) and financial-indicators (87) screens exist, but neither is the requested "financial performance" dashboard, and they use other codes (`analytics_view`, `reports_view`).

**Missing:** a separate screen, a separate permission, and a sidebar/route entry.

**Proposed:**
- New permission `PermissionCodes.dashboardFinanceView = 'dashboard_finance_view'`.
  - Label `tr('عرض لوحة الأداء المالي')`, category `'dashboard'`.
  - Add the constant next to `:236` and the `masterList` entry after `:1306`, about 230 B. permission_codes headroom is about 2,050 B.
- New screen id `financePerformance(88)` in `ScreenId` and `AppScreen`.
- `screenPermissionMap[ScreenId.financePerformance] = PermissionCodes.dashboardFinanceView`.
- `NavItemDef(icon: PhosphorIconsBold.chartLineUp, label: 'الأداء المالي', permission: PermissionCodes.dashboardFinanceView, index: 88, group: 'home')`, placed directly after `:783`.
  - Because group order comes from the first item in each group, it lands under the 'Dashboard' header.
  - Add 88 to `kPicPosOnlyNavIndexes` so UralCash never shows it.
- `ScreenConfig(appScreen: AppScreen.financePerformance, …)` in `app_main_screen_catalog.dart`, building `FinancePerformancePicposScreen`. For a non-PicPos build, use a placeholder like the one at `:510-515`.
- `ScreenRegistry.withPicposFinancePerformance` (pattern from `:461-470`): insert `financePerformance` right after `ScreenId.dashboard` in every profile list that contains the dashboard. Chain it in `forProfile` (`:524-528`).
- Optional: add it to `admin_home_settings_picpos.dart:196` (home picker label) and to `web_screen_scope.dart` / `web_screen_registry.dart` (see Q9).

### Note 02: general home contents

| Required | Exists today | Gap / change |
|---|---|---|
| الذمم المدينة (receivables) | no | New card «الذمم المدينة», branch-scoped total + overdue sub-line. Source per Q2. |
| الذمم الدائنة (payables) | no | New card «الذمم الدائنة». Same source decision. |
| إجمالي النقدية (cash total) | yes, «إجمالي الصناديق والبنوك» | Keep, but change the guard: no override and no fetch without permission (note 05). Optional split النقد / البنوك. |
| التنبيهات (alerts) | low-stock banner only | New «التنبيهات» panel (list): low stock (`dashboard_alerts`), cheques due within 7 days (needs `treasury_view` or `commercial_papers_manage`), pending approvals for this user (no extra permission; they are the user's own), overdue receivables **count** (needs the AR permission), unread notifications (`latestNotificationsProvider`). Each row: icon, text, count, link to its screen. |
| الإجراءات السريعة والاختصارات | yes, 8 fixed tiles | Keep the tiles but **filter by `userAllowedScreensProvider`** so no dead buttons. Optional "pinned shortcuts" (Q8). |
| — | KPI صافي الإيراد / صافي الربح, gauge, revenue donut, deferred notice | **Move to the financial screen**, then remove from the home. `عدد الفواتير` (a count, not money) can stay on the home as a non-sensitive operational KPI. |

### Note 03: performance indicators (financial dashboard)

**Exists:** pieces spread across the home (revenue, net profit, cash, margin gauge, revenue donut) and Analytics.

**Missing:** a dedicated layout with:
- KPI cards: إجمالي/صافي المبيعات, الربح الإجمالي (`grossProfit`, missing everywhere in the UI today), أرصدة النقدية والبنوك (split), الضريبة (VAT) — Q6, صافي الربح.
- A monthly sales-vs-profit bar chart.
- An expense-composition donut.
- A «مؤشرات المتابعة» list.

All values come from existing queries. New code is aggregation/presentation only, except AR/AP totals (§A.3).

### Note 04: latest movements and filters (period / company / branch, per the user's permissions)

**Exists:** period chips and a branch dropdown on the home (branch list not scope-filtered). Treasury-only recent transactions. A "company" dimension does not exist: the system is single-company with branches, cost centers and regions.

**Missing:**
- A «آخر مستندات المبيعات» table (doc no., customer, date, type/source, amount).
- A «الحركات والمتابعة المالية» movements list across doc types, with type/period/branch filters.
- A scope-filtered branch picker.

**Proposed:**
- Reuse `FinancialFilterBar` (`analytics_picpos/fin_filter_bar.dart`, already scope-filtered) or a PicPos copy that also has period chips.
- New query `recentFinancialMovements({from, to, branchId, allowedBranchIds, types, limit})`: a UNION over `sales_invoices`, sales returns, `purchase_invoices`, purchase returns, receipt/payment vouchers (`safe_transactions` / `payments`) and manual `journal_entries`, mapped to `(docType, docNo, date, partyName, amount, branchId, sourceId)`.
- Treat "company" as "not applicable" unless the owner says otherwise (Q5).

### Note 05: permissions and protection (the core of this batch)

| Requirement | Today | Gap |
|---|---|---|
| The financial dashboard appears only to authorised users | n/a (no screen) | Covered by note 01: `screenPermissionMap` + nav item + `_navigateToScreenImpl` refusing the index |
| Sensitive values not shown without permission, **even when the card is on the general screen** | UI hides them, but three cards allow **manager-override 2-minute unlock** (`dashboard_picpos_screen.dart:410,454,480`) | Remove `allowManagerOverride` from all value displays. The fallback is a neutral locked card (§C.1). Updates `test/widget/task_11_dashboard_permission_gates_test.dart:70` (Q3). |
| Data blocked at the server/query level, not just hidden | `dashboardKpiProvider`, `dashboardCashBalanceProvider` and `lowStockProductsProvider` **always run** for anyone with `dashboard_access`. There is no API endpoint for these aggregates. Client devices hold the synced rows locally. | See §B.5 |

### B.5 Enforcement design (layered)

**L1. Guarded query service, used by all runtimes.** This is the actual "query-level" barrier for in-process reads.

- New `lib/data/services/finance_dashboard_service.dart`, `FinanceDashboardService(AppDatabase db, ReportingRepository repo)`. Every public method takes `userId` and first calls `db.userHasPermission(userId, code)`. That is the same DB check the API uses (`api_user_context.dart:87`), and it reads `role_permissions`, not UI state. It throws `FinanceAccessDenied(code)` **before** any SQL runs.
- Methods and their codes:

| Method | Required code | Wraps |
|---|---|---|
| `summary(range, branchId)` | `dashboard_finance_view` | `getIncomeStatement`, `getSalesAnalytics`, safes |
| `monthlySeries(range, branchId)` | `dashboard_finance_view` | `getMonthlyPerformanceSeries` or GL monthly |
| `expenseComposition(range, branchId)` | `dashboard_finance_view` | `expenseDetails`, top 5 + أخرى |
| `followUpIndicators(range, branchId)` | `dashboard_finance_view` | AR outstanding / overdue, cheques due, unposted / pending JEs |
| `recentSalesDocuments(range, branchId, limit)` | `dashboard_finance_view` (also implies `sales_view`?) — Q4 | sales invoices |
| `recentMovements(filter)` | `dashboard_finance_view` | new UNION query |
| `homePartyBalances(branchId)` | `dashboard_party_balances_view` (or `dashboard_finance_view` — Q1) | AR/AP totals |
| `homeCashTotal(branchId)` | `treasury_balance_view` (existing) | safes |

- `allowedBranchIds` is always passed from `branchScopeProvider`. An empty scope returns empty, as today.

**L2. Providers never run the query without the permission.**

- In new `lib/data/providers/finance_dashboard_providers.dart`, each provider first does `final ok = await ref.watch(hasPermissionProvider(code).future); if (!ok) return const FinanceLocked();`.
  - It returns a sealed `Locked | Data` value rather than throwing, so widgets render the locked card.
  - Then it calls the service, which checks again (defence in depth, and it covers non-UI callers).
- `dashboardKpiProvider` and `dashboardCashBalanceProvider` stay unchanged as raw providers, for the UralCash screen and existing tests.
- **The PicPos home and the finance screen must not watch them directly.** A new structural test (`test/structural/picpos_finance_reads_are_guarded_test.dart`) fails if any file under `lib/presentation/dashboard_picpos/**` or `lib/presentation/finance_performance_picpos/**` references `dashboardKpiProvider`, `dashboardCashBalanceProvider`, `getIncomeStatement` or `getTotalReceivables` directly.

**L3. HTTP API for client devices and the web. Phase 3, optional; needs an owner decision (Q10).**

- New `lib/services/api/routes/api_routes_dashboard_finance.dart` (registered in `api_handler.dart:174-186`):
  - `GET /api/dashboard/finance/summary?from&to&branch_id`
  - `GET /api/dashboard/finance/monthly?…`
  - `GET /api/dashboard/finance/expenses?…`
  - `GET /api/dashboard/finance/follow-up?…`
  - `GET /api/dashboard/finance/recent-sales?…&limit`
  - `GET /api/dashboard/finance/movements?…&types`
  - `GET /api/dashboard/home/balances?branch_id` (AR, AP, cash)
- Each handler: `final denied = await ApiUserCtx.requirePermission(request, db, code); if (denied != null) return denied;` → 403. Branch scope comes from `_resolveBranchScope` (`api_branch_scope.dart`). Then it calls the **same** `FinanceDashboardService`, so there is one implementation.
- Add the prefixes to `WebHttpReadGate.tablesByPrefix` (`web_session_guard.dart:145-192`) with the tables they read, and to `LanDeviceRoutePolicy` if device-scoped tokens apply.
- In client mode, `financeDashboardRepositoryProvider` picks a `RemoteFinanceDashboardRepository` (HTTP) instead of local SQL. That makes the server the authority for client devices.
- **Residual risk, stated plainly:** even with L3, `/api/sync/pull` still ships `journal_entries`, `sales_invoices` and `safes` to every authenticated client of a branch, regardless of permission. Closing that needs per-permission sync scoping, which affects every screen and is out of this batch (Q10).

**L4. Web.**
- `WebTablePolicy` already gates the tables (`journal_*` need the accounting/report codes).
- If the finance screen is exposed on web: add `ScreenId.financePerformance` to `kWebScreenIds` and the builder map. The L2 provider check still applies because it runs in the browser's Dart; L3 endpoints are the stronger option there.

**Behaviour of the general home without the permission:**
- The card frame stays with its title (the user can tell what exists), and the value area shows a lock icon plus «غير مصرّح» (`tr('لا تملك صلاحية عرض هذه القيمة')` as tooltip).
- No number, no '---', no `'••••'` that implies a value exists. No click-to-unlock, and **the provider returns `Locked` without querying**.
- Option (Q3): hide the card entirely. The note «حتى لو كانت بطاقاتها موجودة» suggests the card may stay visible.
- Quick actions and the alerts list rows without permission are **omitted**, not locked.

### B.6 Default grants and the back-fill

| Role (Arabic name) | `dashboard_finance_view` | `dashboard_party_balances_view` | Rationale |
|---|---|---|---|
| مدير النظام | ✅ (auto via `syncAllPermissions` + matrix safety net) | ✅ | admin |
| مدير مالي | ✅ (`financialManagerExtraPerms` `:944`) | ✅ | the screen is literally «لوحة المدير المالي» |
| محاسب / محاسب متقدم | ❓ Q1 (recommend ✅ for محاسب متقدم only, or ❌ to follow the existing "money codes to no role" policy at `:814-819`) | ❓ | they already hold `reports_view` and see the income statement |
| مدير فرع | ❓ Q1 (recommend ❌ finance, ✅ party balances) | ❓ | branch-scoped anyway |
| كاشير / كاشير متقدم / مخزني / مدير مخزون / موظف مخزن / مشرف مخزن | ❌ | ❌ | |

**Files to change for grants:**
- `database_seeder_permissions.dart`: insert into `permissions` (the same block where `commercial_papers_manage` was added, `:596`) and the role lists. About 300 B; headroom is about 3.5 KB.
- `role_grant_matrix.dart`: entries for 'مدير النظام' (safety net), 'مدير مالي' (`:298+`) and any role chosen in Q1.

**Existing installs:**
- `syncAllPermissions` covers admin automatically.
- For «مدير مالي», choose one:
  - (a) **No migration.** The operator presses «منح الصلاحيات الافتراضية» (`grantMissingDefaults`). Zero schema risk. Recommended if acceptable.
  - (b) A data-only v200 step in `migrations/epoch_3_v196_v205.dart` (+ `database.dart:668` → 200) that INSERT-OR-IGNOREs the grant for the role named `'مدير مالي'`, on both SQLite and PostgreSQL. Risk: other branches may also claim v200.

**Note on the existing money codes after the split:** `dashboard_sales_today`, `dashboard_profit` and `dashboard_chart` no longer have a surface on the PicPos home. They still guard the UralCash dashboard, so they stay toggleable. For PicPos they are superseded by `dashboard_finance_view`; nothing to migrate.

### B.7 i18n keys to add

All of these go in `assets/i18n/en.json`; `test/structural/i18n_coverage_test.dart` enforces it.

`الرئيسية` (if renamed, Q11), `الأداء المالي`, `لوحة الأداء المالي`, `مؤشرات المبيعات والربحية والنقدية حسب صلاحياتك`, `عرض لوحة الأداء المالي`, `عرض أرصدة الذمم في الرئيسية`, `الذمم المدينة`, `الذمم الدائنة`, `متأخرة السداد: {p0}`, `النقدية`, `البنوك`, `إجمالي النقدية والبنوك`, `التنبيهات`, `لا توجد تنبيهات`, `شيكات مستحقة خلال {p0} أيام`, `موافقات بانتظارك`, `إشعارات غير مقروءة`, `ذمم متأخرة`, `غير مصرّح`, `لا تملك صلاحية عرض هذه القيمة`, `صافي المبيعات`, `الربح الإجمالي`, `هامش الربح الإجمالي {p0}`, `الضريبة المستحقة`, `صافي الربح`, `الأداء المالي حسب الفترة`, `المبيعات`, `الربح الإجمالي` (legend), `تركيب المصروفات`, `أخرى`, `مؤشرات المتابعة`, `يحتاج مراجعة`, `قيود بانتظار الاعتماد`, `آخر مستندات المبيعات`, `المستند / العميل`, `النوع والمصدر`, `المبلغ`, `عرض الكل`, `الحركات والمتابعة المالية`, `نوع الحركة`, `كل الأنواع`, `فاتورة مبيعات`, `مرتجع مبيعات`, `فاتورة مشتريات`, `مرتجع مشتريات`, `سند قبض`, `سند صرف`, `قيد يومية`, `لا حركات في الفترة المحددة`, `فترة مخصصة`, `تعذّر تحميل المؤشرات المالية`.

Many already exist (`اليوم`, `أمس`, `الشهر`, `السنة`, `كل الفروع`, `الفرع`, `إجراءات سريعة`, …). Diff against en.json first.

---

## C. Design spec (RTL, PicPos tokens)

**Tokens and widgets to use:**
- Colours/surfaces: `context.picposCard`, `picposHairline`, `picposMuted`, `picposText`, `picposField`, `picposIsDark` (`presentation/picpos_shell/picpos_surface.dart`); `readableOn(...)` (`core/theme/readable_colors.dart`); `AppColors.primary/success/info/warning/error/secondary`.
- Shape: radius 14 for cards and 12 for tiles; hairline border, no elevation; 12–16 gaps.
- Headers: `PicPosPageHeader` (home, as today) and `PicPosScreenScaffold` with `toolbar` (finance screen, same as `FinancialIndicatorsPicPosScreen`).
- Building blocks: `PicPosKpiRow` / `PicPosHubKpi` / `PicPosStatTile`, `PicPosDataTable`, `PicPosReportChart`, `PicPosBarList`, `PicPosDonut`, `PicPosFilterStrip`, `PicPosSectionHeader`, `PicPosContentCard`, `PicPosEmptyState`.
- Icons: `PhosphorIconsBold.*`.
- Currency: `AppConstants.currencySymbolEn` as today. Do not change currency logic (per the note).

**Breakpoints** are based on the content width from `LayoutBuilder`, not the window. With the expanded PicPos sidebar (~240 px): 1024 → ~760 content, 1366 → ~1100, 1920 → ~1650.
- `narrow` < 900 (the 1024 window)
- `medium` 900–1399 (1366)
- `wide` ≥ 1400 (1920)

### C.1 General home («Dashboard» / «الرئيسية»)

```
┌──────────────────────────────────────────────── (RTL: start = right) ─┐
│ [🏠] لوحة القيادة                                                      │  PicPosPageHeader
│      نظرة عامة على العمليات والتنبيهات والاختصارات                       │  (new subtitle)
├────────────────────────────────────────────────────────────────────────┤
│ ┌ filter strip ─────────────────────────────────────────────────────┐ │
│ │ [📅 2026/11/11 - 2026/11/11] (اليوم)(أمس)(الشهر)(السنة)  [الفرع ▾] │ │  branch list = scope-filtered
│ └───────────────────────────────────────────────────────────────────┘ │
│ 📅 اليوم • 2026/11/11                                                   │
│                                                                        │
│ ┌ KPI strip (4) ────────────────────────────────────────────────────┐ │
│ │ [الذمم المدينة ]  [الذمم الدائنة ]  [إجمالي النقدية]  [عدد الفواتير]│ │
│ │  12,400 JOD       3,150 JOD         48,700 JOD        37 فاتورة    │ │
│ │  متأخرة: 2,100     —                 نقد 9,1 | بنوك 39,6            │ │
│ │  (locked form:)  [🔒 الذمم المدينة — غير مصرّح]                     │ │
│ └───────────────────────────────────────────────────────────────────┘ │
│ ┌ التنبيهات (flex 3) ──────────────────────┐ ┌ إجراءات سريعة (flex 4)┐ │
│ │ ⚠ 6 أصناف وصلت للحد الأدنى    [عرض]      │ │ [فاتورة مبيعات][إضافة صنف]│
│ │ 🧾 3 شيكات مستحقة خلال 7 أيام  [عرض]      │ │ [فاتورة مشتريات][التقارير]│
│ │ ✔ 2 موافقات بانتظارك           [عرض]      │ │ [مرتجع مبيعات][مرتجع مشتريات]│
│ │ 🔔 4 إشعارات غير مقروءة        [عرض]      │ │ [المخزون][التصنيع]       │
│ │ (empty → «لا توجد تنبيهات»)               │ │ tiles filtered by allowed│
│ └──────────────────────────────────────────┘ └─────────────────────────┘ │
│ GettingStartedChecklist (unchanged, shown only while incomplete)         │
│ [↗ الأداء المالي] link card, shown only with dashboard_finance_view      │
└────────────────────────────────────────────────────────────────────────┘
```

- **KPI strip:**
  - The period applies to `عدد الفواتير` and overdue counts. AR, AP and cash are "as of now" snapshots. Each card's caption says «الرصيد الحالي» to avoid the period confusion.
  - Locked state: the same tile with a `PhosphorIconsBold.lock` icon in the value slot, muted text «غير مصرّح», no tap action, tooltip «لا تملك صلاحية عرض هذه القيمة».
- **Alerts:** each row is gated by its own permission. A row the user can't see is omitted; the panel shows the empty state when nothing remains.
- **Quick actions:** the same 8 tiles and `_QuickActionCard` look, filtered by `userAllowedScreensProvider`. Laid out with a `Wrap`/grid instead of fixed `SizedBox(height: 80) Row`s so the count can vary.
- **Responsive:**
  - wide: KPI 4 across; alerts | quick actions side by side (3:4); quick actions in a 4×2 grid.
  - medium: KPI 4 across (tiles shrink, ellipsis); alerts | quick actions 1:1; quick actions 2×4.
  - narrow: KPI 2×2; alerts above quick actions; quick actions 4×2 at ~170 px each.
- **Removed from the home:** the revenue/profit cards, the gauge, the revenue donut and the deferred-metrics notice. They move to C.2 or are dropped.

### C.2 Financial Performance («الأداء المالي»), index 88, `dashboard_finance_view`

```
┌────────────────────────────────────────────────────────────────────────┐
│ [📈] الأداء المالي                                         [↻ تحديث]   │ PicPosScreenScaffold
│      مؤشرات المبيعات والربحية والنقدية حسب صلاحياتك                      │
│ ┌ toolbar / filter strip ────────────────────────────────────────────┐ │
│ │ (اليوم)(أمس)(الشهر)(السنة)(فترة مخصصة📅 من–إلى)   [الفرع: كل الفروع ▾]│ │ scope-filtered branches
│ └────────────────────────────────────────────────────────────────────┘ │
│ ⓘ الأرقام من القيود المرحّلة؛ أرصدة النقدية والذمم لحظية.               │ info strip (muted)
│ ┌ KPI cards (PicPosHubKpi: side accent + compare line) ─────────────┐ │
│ │[صافي المبيعات][الربح الإجمالي][النقدية والبنوك][الضريبة المستحقة][صافي الربح]│
│ │ 22,800 JOD    7,000 JOD       48,700 JOD       3,420 JOD       5,100 │ │
│ │ 37 فاتورة     هامش 30.7%      نقد 9,100·بنوك 39,600  ضريبة مخرجات   ↑/↓ │ │
│ └───────────────────────────────────────────────────────────────────┘ │
│ ┌ الأداء المالي حسب الفترة (flex 3) ───────┐ ┌ تركيب المصروفات (flex 2)┐ │
│ │ ■ المبيعات  ■ الربح الإجمالي             │ │      ( 1,000 )          │ │
│ │  ▇▅    ▇▃    ▅▂   (last 6–12 months)    │ │   ● إيجار 800  80%      │ │
│ │ 2026-09 2026-10 2026-11                  │ │   ● كهرباء 200 20%      │ │
│ │ footer: أعلى شهر · الإجمالي              │ │   ● أخرى …              │ │
│ └──────────────────────────────────────────┘ └─────────────────────────┘ │
│ ┌ آخر مستندات المبيعات (flex 3) ───────────┐ ┌ مؤشرات المتابعة (flex 2)┐ │
│ │ المستند/العميل │ التاريخ │ النوع والمصدر │ المبلغ │ الذمم المدينة القائمة 12,400│
│ │ SV-1092 شركة… │ 2026-10-16│ فاتورة بيع·نقطة│ 3,200 │ ذمم متأخرة > 30 يوم 2,100  │
│ │ … 8 rows      │           │               │ [عرض الكل]│ شيكات مستحقة 7 أيام 3      │
│ └──────────────────────────────────────────┘ │ قيود بانتظار الاعتماد 2   │
│                                              │ يحتاج مراجعة: …           │
│                                              └─────────────────────────┘ │
│ ┌ الحركات والمتابعة المالية (full width) ───────────────────────────┐ │
│ │ [نوع الحركة: كل الأنواع ▾] (inherits period/branch)                │ │
│ │ النوع │ المستند │ التاريخ │ الطرف │ الفرع │ المبلغ (+/−)           │ │
│ │ PicPosDataTable, 20 rows, paging "عرض المزيد"                      │ │
│ └───────────────────────────────────────────────────────────────────┘ │
└────────────────────────────────────────────────────────────────────────┘
```

**Behaviour:**
- **Scope first:** resolve `branchScopeProvider` before any filter or data. While loading, show a spinner. An empty scope shows `PicPosEmptyState` «لا فروعَ مُسنَدةٌ لحسابك». This is the pattern in `financial_indicators_picpos_screen.dart:61-83`.
- **Without the permission:** the screen is unreachable (not in the sidebar, index ignored). Deep links and tests still render a `PicPosEmptyState(icon: lock, title: 'غير مصرّح')`, and the providers return `Locked`.
- **Filter state:** owned by the screen (like `FinancialIndicatorsPicPosScreen`), **not** the shared `dashboardFilterProvider`, so the home's "today" view and the finance "month" view don't fight. Default period: الشهر.
- **Each section** has its own `AsyncValueWidget` (loading / error + retry / empty), so one failing query doesn't blank the screen.
- **Rows in «آخر مستندات المبيعات» and the movements list** open the document via the existing navigation (Q12; read-only links only).

**Responsive:**
- wide: 5 KPI across. Chart | donut 3:2. Sales docs | follow-up 3:2. Movements full width.
- medium: KPIs in a 3+2 wrap. Chart | donut 3:2 (donut 150 px). Sales docs | follow-up stacked 1:1, or follow-up below.
- narrow: KPIs 2 per row (`Wrap`). Every section full-width and stacked: chart, donut, follow-up, sales docs, movements. Tables keep 4 columns; the «النوع والمصدر» column is merged under the document in a second line.

### C.3 Image (3) «الحركات والمتابعة المالية»

Implemented as the bottom section of C.2 together with the follow-up list, not as a third screen. If the owner wants a separate screen (Q13), the same widgets move under a third index (89) with the same permission.

---

## D. Implementation plan

### D.1 Phases and worker tasks

File scopes don't overlap; the dependency order is W1 → W2, W3 → W4, W5 → W6 (optional) → W7.

**Phase 0: owner decisions.** Answer Q1–Q4 at least. Q1 (grants) and Q2 (AR/AP source) block W1 and W2.

**W1. Permissions, grants and i18n catalogue.** Phase 1.
- Files:
  - `lib/core/permissions/permission_codes.dart` (constants + `masterList` + no `nonToggleable` entry)
  - `lib/data/database/database_seeder_permissions.dart`
  - `lib/core/permissions/role_grant_matrix.dart`
  - optional `lib/data/database/migrations/epoch_3_v196_v205.dart` + `lib/data/database/database.dart:668` (only if Q1(b))
  - `assets/i18n/en.json` (**all** keys from §B.7, added once here to avoid JSON merge conflicts)
- Tests:
  - update `test/unit/role_grant_matrix_test.dart` (should pass automatically if seeder and matrix agree)
  - new `test/unit/finance_dashboard_permission_seed_test.dart`: fresh in-memory DB → admin and مدير مالي have the code; cashier doesn't; `syncAllPermissions` adds it on an old DB
- Watch out: `permission_enforcement_coverage_test` will fail until W2/W4 reference the code. Either land W1+W2 together or temporarily list the code with its reason. Prefer landing them together.

**W2. Guarded data layer.** Phase 1.
- New files:
  - `lib/data/services/finance_dashboard_service.dart` (permission check + aggregation)
  - `lib/data/database/queries/finance_dashboard_queries.dart` (`extension … on AppDatabase`: `recentFinancialMovements`, `scopedPartyBalanceTotals`, `recentSalesDocuments` if the existing DAO lacks scope)
  - `lib/data/providers/finance_dashboard_providers.dart` (state classes `FinanceLocked/FinanceData<T>`, period/branch filter `NotifierProvider`, providers per section)
  - `lib/domain/models/finance_dashboard_models.dart` (DTOs; pure `splitCashAndBank`, `topNExpenses`, `grossMargin`)
- No edits to `dashboard_filter_provider.dart` or `treasury_providers.dart`; they are reused read-only.
- Tests: unit tests for the pure functions; a service test on in-memory Drift (seeded GL) giving figures for a permitted user and `FinanceAccessDenied` **with zero SQL executed** for a denied user (assert via a spy executor or a DB whose finance tables throw); provider tests showing a denied user gets `Locked` and the service is never called (override with a fake that counts calls).

**W3. Navigation wiring.** Phase 1.
- Files:
  - `lib/core/navigation/screen_id.dart`, `lib/core/enums/app_screen.dart` (+88)
  - `lib/core/navigation/screen_registry.dart` (`withPicposFinancePerformance`)
  - `lib/app_main_screen_catalog.dart` (ScreenConfig)
  - `lib/data/providers/auth_providers.dart` (NavItemDef + `screenPermissionMap` + `kPicPosOnlyNavIndexes`)
  - `lib/presentation/settings_picpos/screens/admin_home_settings_picpos.dart` (picker label)
- ⚠️ **Ratchet:** `auth_providers.dart` has 113 B headroom. Two one-liners are about 300 B. Options:
  - (a) Move the new nav entry and map entry into a new small file (e.g. `lib/data/providers/nav_items_picpos_finance.dart`, spread into `kAllNavItemDefs` and the map). Still needs about 80 B in `auth_providers.dart` for the spread.
  - (b) Trim stale comments in `auth_providers.dart` by about 400 B. Comments belong to other authors, so this needs approval.
  - (c) Raise the baseline. That's against the test's stated rule.
  - Recommend (a)+(b), approved by the owner.
- Screen placeholder: W3 can register a stub `FinancePerformancePicposScreen` that W4 replaces. Agree on the class name and path `lib/presentation/finance_performance_picpos/finance_performance_picpos_screen.dart` up front so W3 only imports it.
- Tests: new `test/unit/finance_performance_screen_wiring_test.dart`, modelled on `test/unit/financial_statements_screen_wiring_test.dart` / `bookings_screen_wiring_test.dart`, checking all six places: ScreenId, AppScreen, map, profile lists, ScreenConfig, NavItemDef. Must also pass `test/structural/allowed_screens_can_render_test.dart`, `nav_search_scoped_to_allowed_items_test.dart` and `test/unit/brand_isolation_test.dart` (88 must never show in UralCash).

**W4. Financial Performance UI.** Phase 2. Depends on W2 and W3.
- New dir only: `lib/presentation/finance_performance_picpos/`
  - `finance_performance_picpos_screen.dart`
  - `widgets/fp_filter_bar.dart`
  - `widgets/fp_kpi_strip.dart`
  - `widgets/fp_monthly_chart_card.dart`
  - `widgets/fp_expense_donut_card.dart`
  - `widgets/fp_follow_up_card.dart`
  - `widgets/fp_recent_sales_card.dart`
  - `widgets/fp_movements_card.dart`
  - `widgets/fp_locked_value.dart` (shared locked tile; W5 imports it read-only)
- Reuse `PicPosDonut` by import from `dashboard_picpos/widgets` without editing it. If grouped bars are needed: `lib/presentation/picpos_shell/picpos_grouped_bar_chart.dart` (new file; W4 owns it).
- Every file stays under 30 KB; the ratchet fails new files over the cap.
- Tests: widget tests at 1024/1366/1920 surface sizes (no overflow); permitted user sees values; denied user sees the lock empty-state and the fake service records **0 calls**; English sweep is covered by `test/widget/i18n_all_screens_english_sweep_test.dart` (add the screen if it lists screens explicitly); contrast audit: add to `test/widget/screens_contrast_audit_test.dart` (light and dark).

**W5. General home rework.** Phase 2. Depends on W2.
- Files:
  - `lib/presentation/dashboard_picpos/screens/dashboard_picpos_screen.dart` (remove the KPI grid, gauge, donut card and deferred notice; replace with new widgets; the file **shrinks**, ratchet-safe)
  - new `lib/presentation/dashboard_picpos/widgets/home_kpi_strip.dart`, `home_alerts_panel.dart`, `home_quick_actions.dart`
  - `lib/presentation/dashboard_picpos/dashboard_profit_margin.dart` stays (the finance screen imports it)
- Also: the branch dropdown in `_DashboardFilterBar` switches to the scope-filtered list (`branchScopeProvider.isAllowed`), the same rule as `fin_filter_bar.dart`.
- Tests:
  - rewrite `test/widget/task_11_dashboard_permission_gates_test.dart`: `dashboard_sales_today` and `dashboard_chart` groups move or are deleted for PicPos; the "manager approval on tap" case `:70` is inverted to "no dialog, no value"; `dashboard_alerts` stays
  - new `test/widget/picpos_home_sensitive_values_test.dart`: without `treasury_balance_view` / party code, cards are locked and the providers' fakes record 0 calls; with them, values render
  - quick actions hide tiles for disallowed screens
  - update `test/widget/screens_contrast_audit_test.dart:281` (it overrides `dashboardKpiProvider`; switch to the new provider overrides)
  - keep `test/structural/web_entry_scope_test.dart:104` path valid (same file name)
  - `test/widget/picpos_dashboard_gauge_test.dart` is unaffected (widget-level)

**W6. Server endpoints. Phase 3, optional per Q10.**
- Files:
  - new `lib/services/api/routes/api_routes_dashboard_finance.dart`
  - registration line in `lib/services/api/api_handler.dart`
  - `lib/services/api/web_session_guard.dart` `tablesByPrefix`
  - new `lib/data/repositories/remote_finance_dashboard_repository.dart`
  - provider switch inside W2's `finance_dashboard_providers.dart`. This is a W2 file, so W6 must wait for W2 to merge; sequence them.
- Tests: new `test/unit/api_dashboard_finance_perm_gates_test.dart` (template `api_data_handler_perm_gates_test.dart`): user without `dashboard_finance_view` → **403** with `lacks permission: dashboard_finance_view`; permitted user → 200 with a branch-scoped payload; restricted-branch user asking `branch_id` of another branch → empty/zero, never another branch's numbers; no session → 401. Plus an integration case in the style of `test/integration/web_users_leak_test.dart` for the web session gate.

**W7. QA pass.** Phase 4.
- Run in full: `flutter analyze`, `flutter test test/structural`, `flutter test test/unit test/widget`, and the phase7/audit_repro dashboard tests listed in §A.1.
- Manual run on Windows desktop as admin, مدير مالي, محاسب and كاشير متقدم, in server-host and client mode (Arabic and English, light and dark).
- None of these were run for this report.

### D.2 Test matrix (summary)

| Layer | Test | Asserts |
|---|---|---|
| Unit | pure helpers | cash/bank split, top-N + أخرى, margin with revenue 0 |
| Unit | service | denied → throws **before** SQL; allowed → GL figures match `getIncomeStatement`; branch scope applied |
| Unit | providers | denied → `Locked` and fake service call count is 0 |
| Unit | seed/matrix | admin + مدير مالي have the code; others per Q1; `role_grant_matrix_test` green |
| Structural | wiring 6-places, allowed-screens-render, brand isolation, file-size ratchet, i18n coverage, guarded-reads lint (new) | |
| Widget | home locked vs granted; quick-action filtering; finance screen at 1024/1366/1920; EN sweep; contrast light/dark | |
| API (Phase 3) | 401 / 403 / 200 / foreign-branch | |
| Golden | none exist in the repo (`matchesGoldenFile` has no hits); don't introduce them unless asked | |

### D.3 Risks

1. **Ratchet budgets** (bytes, CR removed; `test/structural/file_size_ratchet_test.dart`):

   | File | Size / baseline | Headroom |
   |---|---|---|
   | `auth_providers.dart` | 83,118 / 83,231 | **113 B** (blocking, see W3) |
   | `permission_codes.dart` | 91,621 / 93,672 | ~2.0 KB |
   | `database_seeder_permissions.dart` | 58,955 / 62,492 | ~3.5 KB |
   | `dashboard_picpos_screen.dart` | 45,420 / 49,542 | shrinks |
   | `role_grant_matrix.dart` | 26,998, not baselined, 30,720 cap | ~3.7 KB |
   | `screen_registry.dart` | 26,023 | ~4.6 KB |
   | `app_main_screen_catalog.dart` | 22,252 | fine |

2. **Behaviour change for current users:** admins lose nothing. Non-admin roles currently see '---' cards with a manager-unlock option, and after the change they'll see locked cards with no unlock. Any site that relies on the override flow to show revenue to a supervisor loses it (Q3).
3. **Number consistency:** KPI cards come from the GL; the monthly bars from `getMonthlyPerformanceSeries` come from documents. Different sources → visible mismatches (Q7). AR/AP from `parties.balance` vs aging vs GL control accounts can also differ (Q2).
4. **Client devices:** without W6, a client desktop computes finance figures from locally synced rows. The permission gate is enforced in-process (L1/L2), but the raw rows are on disk (sync is not permission-scoped). This needs to be stated to the owner (Q10).
5. **Schema version:** a v200 migration may collide with other in-flight branches; prefer no migration (B.6 a).
6. **Shared filter coupling:** `dashboardFilterProvider` is written by the UralCash analytics screen. The new finance screen must use its own filter state to avoid cross-screen surprises.
7. **Tests pinned to the current home:** `task_11_dashboard_permission_gates_test.dart`, `screens_contrast_audit_test.dart:281`, `screens_picpos_theme_contrast_round2_test.dart:20`, `screens_theme_contrast_round7b_test.dart:32-33`, `test/static/picpos_light_surface_guard_test.dart:34` (source scans of the dashboard file; new widget files may need adding to their lists), `web_entry_scope_test.dart:104`, `web_client_e2e_test.dart:72`, `spec_150_dashboard_cash_scope_test.dart` (provider-level, unaffected).
8. **Concurrent edits:** the working tree has untracked dirs (`.agents/`, `design-mockups/`, …) from others. None overlap the files above as of this report.

### D.4 Open questions for the owner

- **Q1. Default grants.** Who gets `dashboard_finance_view` by default besides admin and «مدير مالي»: «محاسب», «محاسب متقدم», «مدير فرع»? The code already says money cards go to no operational role (`database_seeder_permissions.dart:814-819`). For existing installs, is pressing «منح الصلاحيات الافتراضية» acceptable, or must a migration grant «مدير مالي» automatically?
- **Q2. AR/AP source.** Which numbers count as «الذمم المدينة/الدائنة» on the home?
  - (a) `parties.balance` totals: cheap, **not branch-scoped**
  - (b) the AR/AP aging sum: branch-scoped, matches the aging report
  - (c) GL control-account balances: matches the balance sheet

  Recommend (b) or (c) for branch users. Also: show net per party or gross positives only?
- **Q3. Locked cards.** On the home without permission: keep the card frame with a lock, or hide the card entirely? Should the existing "manager password unlocks for 2 minutes" behaviour be removed for amounts? (Recommend: remove.)
- **Q4. Separate code for home balances.** One permission for everything sensitive (`dashboard_finance_view`), or a second `dashboard_party_balances_view` for AR/AP on the home (cash stays on `treasury_balance_view`)?
- **Q5. Company filter.** The note mentions «الشركة». The system is single-company with branches. Confirm "company" isn't needed. Should cost-center or region filters be added?
- **Q6. Fourth KPI.** Which tax figure: output VAT for the period (`outputVatNet`), or net VAT payable (output − input from `vatReconciliationProvider`, monthly only)? «الرسوم» (fees): which accounts?
- **Q7. Monthly chart source.** GL-based (consistent with the cards, needs a new monthly GL query) or document-based (`getMonthlyPerformanceSeries`, exists today)? How many months: 6 or 12?
- **Q8. Quick actions.** Keep the current 8 fixed tiles (filtered by permission), or let each user pin shortcuts (new settings storage)?
- **Q9. Naming and web.** Rename «لوحة القيادة» to «الرئيسية»? Name for the new screen: «الأداء المالي» or «لوحة المدير المالي»? Should it appear on the web client and in the default-home picker?
- **Q10. Server-side endpoints.** Is in-process guarded querying enough for client desktops, or do you want the server-computed endpoints (Phase 3)? Note that the synced rows remain on client disks either way unless sync becomes permission-scoped, which is a much larger change.
- **Q11. Old route.** Keep index 0 as the general home (recommended, so deep links and the default-screen setting keep working), or retire it?
- **Q12. Row clicks.** Should rows in the sales-documents and movements tables open the document? This needs the user to also have that screen's permission.
- **Q13. Image (3).** Should «الحركات والمتابعة المالية» be its own screen, or a section of the financial screen (recommended)?
- **Q14. Alert set.** Which alerts on the home: low stock, cheques due (how many days ahead?), pending approvals, overdue receivables, notifications? Any others, such as expiring products or unposted entries?
