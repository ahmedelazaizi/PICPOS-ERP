# المخزون والمستودعات: gap analysis and implementation plan

- **Source:** the owner's notes «ملاحظات تطوير النظام — قسم المخزون والمستودعات» (`D:\qa\design-pdfs\doc2.pdf`, pages rendered to `doc2_p1.png` / `doc2_p2.png`), 10 notes.
- **Repo state:** `D:\PICPOS-ERP`, branch `feat/invoice-designer-phase1-20261108`, HEAD `6bcce982`. Working tree has only untracked folders (`.agents/`, `design-mockups/`, …); no tracked file is modified.
- **Method:** read-only study. No repo source was edited and no tests were run. Every byte count below was measured with LF endings, the way the ratchet test counts.

---

## 0. Three findings that change the brief

1. **Note 02 is the reverse of the brief's summary.** The PDF text reads: «تسمية خيار السند الحالي «سند إدخال» بدل «أرصدة المخزون»…». The code confirms this reading. The sidebar entry labelled **«أرصدة المخزون»** (`ScreenId.inventoryBonds` = 19) actually opens the stock-voucher form `InventoryBondsPicposScreen` (bond types opening/in). The real balances screen is the entry labelled **«المخزون»** (`ScreenId.inventory` = 8, `InventoryPicposScreen`). So the owner wants two changes:
   - index 19 «أرصدة المخزون» → **«سند إدخال»**, with a new **«سند إخراج»** directly below it;
   - index 8 «المخزون» → **«أرصدة المخزون»** (note 06), kept as a separate screen.

   After this, the label «أرصدة المخزون» moves from index 19 to index 8.
2. **Storage locations (bins) already exist.** They were added at v195 as raw-SQL tables: `warehouse_locations` (aisle/rack/shelf/bin_code/barcode/is_default/is_active) and `location_stock` (product × warehouse × location × batch). The schema also adds `stock_movements.location_id`/`batch_id`. Every warehouse gets a `DEFAULT` bin, and the feature is switched on by the setting `warehouse_bins_enabled`. There is a plain-Material screen `WarehouseLocationsScreen`, and the phone warehouse app can look up a bin by barcode. **We should not add a second `storage_locations` table.** The plan extends `warehouse_locations` so there is one location definition everywhere, as the owner's «توحيد تعريف الموقع» note asks.
3. **Ratchet headroom is nearly gone in the hub files.** Budgets are in `test/structural/file_size_baseline.txt`; the cap is 30 KB per new file.

| file | now (bytes) | ceiling | headroom |
|---|---|---|---|
| `lib/data/database/database.dart` | 40 421 | 40 457 | **36** |
| `lib/data/providers/auth_providers.dart` (nav and permission map) | 83 118 | 83 231 | **113** |
| `lib/presentation/inventory_picpos/screens/inventory_picpos_screen.dart` | 30 589 | 30 720 (not in baseline; 30 KB cap) | **131** |
| `lib/presentation/screens/products/widgets/product_edit_dialog.dart` | 72 355 | 72 640 | 285 |
| `lib/presentation/widgets/dialogs/add_product_dialog.dart` | 91 929 | 92 199 | 270 |
| `lib/presentation/inventory_picpos/widgets/stock_balances_table_picpos.dart` | 29 069 | 30 720 | 1 651 |
| `lib/presentation/settings_picpos/screens/branches_picpos_screen.dart` | 28 252 | 30 720 | 2 468 |
| `lib/services/delta_pull_service.dart` | 76 111 | 76 374 | 263 |
| `lib/data/database/daos/inventory_dao.dart` | 78 534 | 80 300 | 1 766 |
| `lib/core/permissions/permission_codes.dart` | 91 621 | 93 672 | 2 051 |
| `lib/data/database/daos/product_crud_dao.dart` | 41 835 | 43 838 | 2 003 |
| `lib/data/services/excel_service.dart` | 67 193 | 83 563 | 16 370 |
| `lib/data/services/excel_product_import.dart` | 21 066 | 30 720 | ~9 600 |
| `lib/core/navigation/screen_registry.dart` | 26 023 | 30 720 | ~4 700 |
| `lib/app_main_screen_catalog.dart` | 22 252 | 30 720 | ~8 400 |

What the headroom means for the plan:
- **`database.dart` can't take even one new `part '…';` line** (about 38 bytes). New DDL and migration code has to go into parts that already exist (`warehouse_locations_schema.dart`, `migrations/epoch_3_v196_v205.dart`, `daos/warehouse_locations_ops.dart`). Changing `schemaVersion => 199` to `200` costs 0 bytes.
- **`auth_providers.dart` can't take four new `NavItemDef`s.** The inventory nav items and their permission entries have to move into a new file and be spread back in, which shrinks this file (see D-P3).
- **`inventory_picpos_screen.dart` can only take the title rename.** All of the location-column logic goes into new files.
- **The two product dialogs can't grow.** The item card has to be new files that reuse their logic rather than extend them.

---

## A. The current app

### A.1 Navigation for «الاصناف والمخزون»
The group label is spelled without a hamza in code: `'الاصناف والمخزون'`.

- **Group definitions:** `NavGroupDef('inventory', 'الاصناف والمخزون', PhosphorIconsBold.package)` appears twice in `lib/data/providers/auth_providers.dart`, once for PicPos (:653) and once for UralCash (:677). The first item carries `section: 'الاصناف والمخزون'` (:831).
- **English text:** `assets/i18n/en.json:2234` `"الاصناف والمخزون": "Products & Inventory"`.
- **Same words in comments only:** `lib/web/web_screen_scope.dart:33`, `lib/web/web_screen_registry.dart:88`.
- **Same words in an unrelated setting:** `lib/domain/models/quick_sale_policy.dart:270` `title: 'الأصناف والمخزون'` is a quick-sale settings section, not the nav group.

Items in `kAllNavItemDefs` (`auth_providers.dart:831-842`). The permission map is `screenPermissionMap` (:1127-1210) and the widgets are built in `lib/app_main_screen_catalog.dart`.

| # | label today | ScreenId | permission | widget (PicPos) | what it really is |
|---|---|---|---|---|---|
| 1 | الأصناف | products 4 | products_add | `ProductsPicposScreen` (catalog :38-41) | product list |
| 2 | التصنيفات | categories 5 | products_add | `CategoriesPicposScreen` | categories |
| 3 | **المخزون** | inventory 8 | inventory_view | `SecurityScreenGate(title: tr('المخازن'))` → `InventoryPicposScreen` (catalog :79-90) | **balances**: tabs «أرصدة المستودع» and «حركة الأصناف» |
| 4 | **أرصدة المخزون** | inventoryBonds 19 | inventory_view | `InventoryBondsPicposScreen` (catalog :275-282) | **voucher form** «سندات المخزون», types `opening`/`in` |
| 5 | سند تحويل اصناف | stockTransfer 20 | inventory_transfer | `StockTransferPicposScreen` (catalog :283-290) | immediate transfer |
| 6 | حركة المخزون | stockMovements 29 | inventory_view | `StockMovementsScreen` (legacy) | movements |
| 7-9 | طلبات الصرف (38), التكاليف المحملة (41), الجرد الدوري (42) | — | — | — | retired in PicPos (`kPicPosRetiredNavIndexes`, :1029-1033) |

- **Highest ScreenId in use:** 87 (`financialIndicators`), declared in `lib/core/navigation/screen_id.dart:259`. Index 63 is retired. A parallel `AppScreen` enum has to be kept in step (`lib/core/enums/app_screen.dart:138`).
- **i18n:** `tr('<arabic>')` uses the Arabic text as the key and looks it up in `assets/i18n/en.json` (`lib/core/i18n/tr.dart:92`). Nav labels are rendered with `tr(item.label)` (`lib/presentation/shell/nav_widgets.dart:346,388`). Existing keys: `"أرصدة المخزون": "Inventory Balances"` (:624), `"المخزون": "Inventory"` (:3328), `"سند تحويل اصناف"` (:6549), `"سندات المخزون"` (:6561), `"رمز الموقع"` (:160), `"مواقع التخزين"` (:172).
- **Other places that show «أرصدة المخزون» for index 19:** admin-home labels in `lib/presentation/settings_picpos/screens/admin_home_settings_picpos.dart:215` and `lib/presentation/screens/settings/admin_home_settings.dart:222`; the legacy AppBar in `lib/presentation/screens/inventory/inventory_bonds_screen.dart:149`. Data-wipe keys (`lib/services/admin/data_wipe_service.dart:258,419`) and report titles (`report_generator.dart:51`, `report_pdf_generator.dart:513`) also use the words, but they refer to the balances data, so they stay as they are.
- **«سند إدخال», «سند إخراج», «بطاقة الصنف», «بطاقة المستودع»:** none of these exist as UI labels. The only hits are comments (`screen_registry.dart:313`, `picpos_pos_checkout.dart:443`).

### A.2 Product / item card
- **No item card or Kardex screen exists.**
- **Product editor:** a tabbed **dialog**, `lib/presentation/screens/products/widgets/product_edit_dialog.dart` (1 817 lines), opened from `products_table_picpos.dart:1040-1043`. Its `TabBar` (:324-345) has five tabs:
  - **أساسي** (:406): name (one field, no English name), code, barcode, category, supplier, productType, default warehouse.
  - **الأسعار** (:499): sale, cost, minStock, tax, platform prices (طلبات/كريم/أشيائي/wholesale), and **warehouse prices** (`warehouse_prices`, :1349-1545).
  - **المخزون** (:598): expiry tracking, sold by weight / scaleType / PLU / price per kg (:920), allowNegativeSale.
  - **التعبئة** (:1559): up to 5 `product_units` rows (unit, barcode, conversion factor `quantityInBase`, price).
  - **الوسائط**: image.
- **Create dialog:** `lib/presentation/widgets/dialogs/add_product_dialog.dart` (2 058 lines). One long form with no tabs; it adds an opening balance (:270) and BOM components (:1795).
- **Schema** (`lib/data/database/tables/product_tables.dart`):
  - `products` (:68-169) has `minStock` but **no reorder point**, **no brand**, **no English name**, and **no costing method per item**. Costing method is a single global setting (`lib/services/costing_method_service.dart:33-49`, weighted average).
  - `product_units` (:189-215) holds the conversion factor `quantityInBase`.
  - `product_barcodes` (:173-183) holds extra barcodes.
  - `warehouse_prices` (:252-266) holds prices per warehouse. **POS never reads it**: `CartController.resolveProductPrice` (`lib/presentation/pos/providers/cart_controller.dart:372-396`) uses only price levels.
  - `PriceLists`/`PriceListItems` (`commercial_finance_tables.dart:150-185`) are not used at POS either.
  - **There is no branch price table.**
  - Scale items are `products.scaleType` (`count|weight|weightByPiece|display`), `scalePluNumber`, `pricePerUnit`, `weightUnit`, `isSoldByWeight`. The scale PLU screen is `lib/presentation/scale_plu_picpos/` («أصناف الميزان» tab :188), with protocols under `lib/services/scale_protocols/`.
- **Movements:** the «حركة الأصناف» tab of `InventoryPicposScreen` (:416) uses `productMovementsProvider` (`lib/data/providers/inventory_providers.dart:368`) and the table `stock_movements_table_picpos.dart`.

### A.3 Balances screen («المخزون», index 8)
- **File:** `lib/presentation/inventory_picpos/screens/inventory_picpos_screen.dart` (758 lines; title `tr('المخزون')` at :122).
- **Filters:** search, warehouse (`allWarehousesProvider` :236), category, low stock.
- **Data:** `getInventoryProductsPage` (`lib/data/database/daos/product_crud_dao.dart:156`) plus `warehouseStockMapProvider` → `getWarehouseStockMap` (`lib/data/database/database_misc_dao_methods.dart:229`).
- **Table:** `lib/presentation/inventory_picpos/widgets/stock_balances_table_picpos.dart` (823 lines). Columns (:441-449): كود, الباركود, الصنف, التصنيف, الوحدة, المخزون, الحالة, الصلاحية, إجراءات. **There is no «الموقع» column and no export.**
- **Adjustments:** single-product adjustments (add/remove/waste/damage/opening) open from this screen (`_showAdjustmentDialog` :642-746). Waste and damage need dual approval.

### A.4 Stock vouchers (index 19)
- **Screen:** `lib/presentation/inventory_bonds_picpos/screens/inventory_bonds_picpos_screen.dart` (493 lines). `_bondType ∈ {opening, in}` (:61, :213-233). Line columns: الصنف, التصنيف, المورد, الرصيد الحالي, الكمية المضافة, سعر التكلفة, سعر البيع.
- **Save path:** `inventory_bonds_controller.dart:118-154` → `InventoryService.createAddingBond` (`lib/services/inventory_service.dart:47`). That writes `inventory_bonds` + `inventory_bond_items`, calls `adjustStock(type:'bond_in')`, recalculates cost, and posts a journal entry.
- **Server mode:** `ClientWriteInterceptor.submitInventoryBond` (`inventory_service.dart:194`) → `POST /api/inventory/bond` (`lib/services/api/routes/api_routes_write.dart:71`) → `postInventoryBond` (`lib/services/api/data/api_data_inventory.dart:381`, permission `inventoryEdit`).
- **Schema:** `inventory_bonds.type` already documents `out (صرف)` (`lib/data/database/tables/inventory_tables.dart:175-177`). **No desktop issue voucher exists**, and the server handler always adds positive stock (`api_data_inventory.dart:470-477`).
- **Phone:** the warehouse phone has `kVoucherTypes = {'in','out','damage'}` (`lib/services/api/m1_wh/wh_voucher_service.dart:15`), with pending → posted approval.
- **Likely existing bug (report only, do not fix in this task):** the client sends `'type': bondType=='opening'||bondType=='in' ? 'in' : 'out'` (`inventory_service.dart:195`). The server books `bond_opening` only when `type=='opening'`, so opening bonds created from a client arrive on the server as `bond_in`.

### A.5 Warehouses
- **Schema:** `warehouses` (`inventory_tables.dart:45-62`): id, name(≤100), branchId, type, isDefault, globalId, isActive, costCenterId, regionId, isSystemDefault, plus sync columns. It has **no code, no address, no notes**.
- **Screens:** the warehouses tab of `lib/presentation/settings_picpos/screens/branches_picpos_screen.dart` (create button :249-261, rows :470-503, «مواقع التخزين» button that opens `WarehouseLocationsScreen`). Edit happens in `lib/presentation/screens/widgets/dialogs/warehouse_edit_dialog.dart` (name, branch, type, cost center; 213 lines).
- **API:** `POST/PUT /api/warehouses` (`api_routes_write.dart:109-111`, `api_data_org_structure.dart:14,54`, `warehousesManage`) sends only `{name, branchId, costCenterId, globalId}`. The dialog's `type` and `costCenterId` are written locally but never reach the server.

### A.6 Locations (bins), v195
- **Schema and operations:**
  - DDL in SQLite and PG dialects: `lib/data/database/warehouse_locations_schema.dart:86-135`.
  - `ensureWarehouseLocationsSchema` runs from the migration (`epoch_3_v174_v195.dart:375`), from `onCreate` (`database.dart:844`) and at startup (`database_startup.dart:48`). Startup is the path a PostgreSQL server takes, because `onUpgrade` skips PG.
  - The default bin gets `bin_code='DEFAULT'`, `barcode='BIN-<warehouseId>-DEFAULT'` (:16-29).
  - `enableWarehouseBins` refuses to enable bins while discrepancies exist (:77-83).
  - Operations in `lib/data/database/daos/warehouse_locations_ops.dart`: list :4, save :13, edit :32, location stock :50, deactivate (refused while occupied) :62, `moveStockBetweenBins` :79 (same warehouse only; writes `bin_move` movements).
  - `bin_stock_ledger.dart`: `syncDefaultBinStock` folds the warehouse balance into DEFAULT. `bin_transfer_lots.dart`: `carryTransferLots`.
- **UI:** `lib/presentation/screens/warehouse_locations_screen.dart` (214 lines, plain Material). Fields: رمز الموقع, الممر, الرف, الطبقة. It also prints bin labels, moves stock between bins, and shows the reconciliation report. Permissions: `warehousesView` to see it, `warehousesManage` to change anything.
- **Sync:** both tables are registered everywhere:
  - `api_sync_pull_tables.dart:81,240`
  - `delta_pull_service.dart:87,122,359,471`
  - `id_namespace_service.dart:110`
  - `database.dart:749` `_syncHardenedTables`
  - `database_pg_parity.dart:402` `rawSqlManagedTables`
- **No write API for bin CRUD.** Bins are created only in the local database, so a client machine in server mode creates bins locally and the server never receives them.
- **Known issue:** a `warehouse_locations` UNIQUE clash during delta pull was logged and left unfixed (`docs/plans/2026-11-01-audit-server-client-fx-bom-bank.md:108`). The likely cause is the DEFAULT barcode `BIN-<local warehouse id>-DEFAULT`, which collides across machines.
- **Old model, no longer used:** `enterprise_services.dart:545-582` («I-07 Warehouse Zone/Location», aisle/rack/shelf/bin `fullCode`).

### A.7 Transfers
- **Desktop:** `lib/presentation/stock_transfer_picpos/screens/stock_transfer_picpos_screen.dart` (474 lines).
  - Fields: source warehouse, destination warehouse, notes. Lines: الصنف, الرصيد الكلي, التكلفة, الكمية المحولة.
  - A single «تنفيذ التحويل» button **executes immediately, with no status or approval**: `stock_transfer_controller.dart:70` → `InventoryService.transferStock` → `AppDatabase.transferStock` (`lib/data/database/daos/inventory_transfers_dao.dart:53-190`).
  - That writes an `inventory_bonds` row (`type='transfer'`, `toWarehouseId`) plus items, moves stock out and in at the source's average cost, runs `carryTransferLots`, and posts the goods-in-transit journal entry. **Only the DEFAULT bin is used** (:132-134).
- **Server mode:** `submitStockTransfer` (`cwi_trading_purchases.dart:69-104`) → `POST /api/inventory/transfer` → `postStockTransfer` (`api_data_inventory.dart:266-364`, permission `inventoryTransfer`; reads `fromWarehouseId`, `toWarehouseId`, `notes`, `globalId`, items).
- **Phone staged transfers (with approval):** `lib/services/api/m1_wh/wh_transfer_service.dart`, routes `POST /api/m1/wh/transfers` and `/approve|reject|dispatch|receive|resolve` (`wh_stock_doc_handlers.dart:101-134`).
  - States: requested → approved → in_transit → received | received_short → closed. Gated by the setting `wh_staged_transfers_enabled`.
  - `wh_mobile_doc_lines` has a `location_id` column (`wh_mobile_docs_schema.dart:51`), but `request()` doesn't fill it (:144). Dispatch and receive call `syncDefaultBinStock` only.
  - The phone app (`mobile_warehouse/lib/screens/transfer_pages.dart`, 320 lines) has from/to dropdowns and `LinePicker`, with **no bin picker**. The only bin input in the app is a free-text bin on receipts (`receive_pages.dart:256`, sent as `locationBarcode`).
  - The client library has `WhBin{id, warehouseId, binCode, barcode}` (`packages/picpos_api_client/lib/src/wh_doc_contracts.dart:278`).
- **What the owner's transfer image shows:** status steps طلب تحويل → اعتماد → قيد الطريق → استلام جزئي → إغلاق. That matches the **phone's staged state machine, not the desktop's immediate transfer**.

### A.8 Product Excel import
- **Writer:** `exportProductsTemplate()` (`lib/data/services/excel_service.dart:233-322`), 23 Arabic columns (:240-264). Column 10 is `الرصيد الافتتاحي`, column 11 `حد الطلب`, column 20 `المخزن الافتراضي`, column 22 `الإضافات`.
- **Reader:** `lib/data/services/excel_product_import.dart:80-182` reads **by position**. It ignores the header row and has no alias map.
- **Warehouse:** the warehouse name is resolved through `getWarehouseIdByName` (:50-56). Opening stock goes through `_applyOpeningStock` (`excel_service.dart:1276-1326`).
- **Errors:** errors only, no warnings. Each failed row becomes an `ImportRowError` (`lib/data/services/excel_import_result.dart`), shown after the import by `ImportErrorsDialog` (`lib/presentation/widgets/dialogs/import_result_feedback.dart`).
- **Tests:** `test/unit/excel_import_products_rerun_test.dart` and `excel_import_numfmt_defect_test.dart` pin column positions (warehouse at index 20). `test/perf/product_import_equivalence_test.dart` compares against a reference copy, `test/perf/reference_excel_service.dart`.
- **Separate bug (report only):** the scale-items export header has 5 columns but each data row writes 6 values (`excel_service.dart:337-390`).

### A.9 Shared PicPos building blocks for new screens
These live in `lib/presentation/picpos_shell/`:
- **Scaffold and layout:** `PicPosScreenScaffold` (title/subtitle/icon/headerActions/toolbar/subHeader/body), `PicPosToolbar`, `PicPosContentCard`.
- **Tables:** `PicPosDataTable` + `PicPosTableColumn`/`PicPosTableRow`/`PicPosTextCell`/`PicPosPillCell`/`PicPosButtonCell`.
- **KPIs and filters:** `PicPosKpiRow`, `PicPosFilterStrip`/`PicPosFilterPill`, `PicPosReportTabs` (TabBar-style).
- **Dialogs:** `PicPosDialog`/`PicPosDialogField`.
- **Documents:** `PicPosDocumentHeader`/`PicPosDocStatus`, `PicPosFormActionBar`, `PicPosTotalsBar`.
- **Forms:** `PicPosFormCard`/`PicPosFormGrid`/`PicPosFormField`/`PicPosFormDropdownField` (in `picpos_return_form_kit.dart`, itself ratchet-limited at 42 389).
- **Other:** `PicPosEntityCard`, `PicPosStatTile`, `PicPosAttachmentsPanel`, `PicPosEmptyState`.
- **Tokens:** `PicPosTheme` (`lib/core/theme/picpos_theme.dart`), `AppColors`, and the `context.picpos*` extension (`picpos_surface.dart`).
- **Filters from `lib/presentation/widgets/`:** `branch_warehouse_filter.dart`, `searchable_dropdown.dart`.
- **Opening a detail screen with an id:** `Navigator.push(MaterialPageRoute(...))` with the id passed to the constructor (example: `parties_picpos_screen.dart:372-380`). To jump the shell to a tab with an argument, copy the one-shot pending-request pattern (`lib/presentation/providers/pending_picpos_report.dart` + `app_shell.dart:520-527`).

---

## B. Gap analysis per note

| # | Note | What exists | Gap | Proposed change |
|---|---|---|---|---|
| 01 | Rename the section to «المخزون والمستودعات» | Group `'الاصناف والمخزون'` (auth_providers :653, :677, :831); en.json :2234 | Label only | Change the label in the PicPos group (:653) and in `section:` (:831). en.json: add `"المخزون والمستودعات": "Inventory & Warehouses"`. **Open question Q1:** rename the UralCash group (:677) too? The two brands share `kAllNavItemDefs`, and the `section:` string is shared. Also ask whether the quick-sale settings title (`quick_sale_policy.dart:270`) should follow. The only test that mentions the old name does so in a test *name* (`test/unit/sidebar_owner_layout_test.dart:176`), so nothing asserts the old label. |
| 02 | Voucher entry → «سند إدخال», add «سند إخراج» below it with its own icon, balances stay separate | Index 19 labelled «أرصدة المخزون» opens the in/opening voucher screen. Bond type `out` is documented in the schema, but there is no out UI, `InventoryService` has no issue method, and the server bond handler treats every bond as positive | Rename; a new issue voucher end to end | (a) Change the label at index 19 to `'سند إدخال'` in auth_providers :834, catalog :280, and admin-home :215 (PicPos) and :222 (UralCash). (b) New `ScreenId.inventoryIssue(88)` with label `'سند إخراج'`, icon `PhosphorIconsBold.export` (or `arrowCircleUp`), permission `inventory_edit`. It reuses `InventoryBondsPicposScreen(direction: BondDirection.out)` through a new constructor argument, or a thin wrapper screen file. Its type choices are «صرف/إخراج», «تالف», «استهلاك داخلي» (**open question Q3**). (c) `InventoryService.createIssueBond`: negative `adjustStock(type:'bond_out')`, no negative stock (like the transfer check B-04), unit cost = the warehouse's average cost, and a journal entry Dr expense/shrinkage account / Cr inventory through `inventoryBondAccountPurpose`. (d) Server `postInventoryBond` handles `type=='out'` with negative quantities and the same check. Fix the client type mapping in a separate change, because that mapping is an existing bug. (e) Add a `locationId` per line (see 06/07). |
| 03 | «بطاقة الصنف» as a standalone option | Nothing; products are edited in a dialog | A new screen and a new nav entry | New `ScreenId.itemCard(89)`, label `'بطاقة الصنف'`, icon `PhosphorIconsBold.identificationCard`, permission `inventory_view` (editing inside the card is gated by `products_add`/`products_edit`; **check that `products_edit` exists**, otherwise use `products_add` as the nav does). With no product selected, the card shows a product search. It also opens with a product id, from a new «بطاقة الصنف» row action in `products_table_picpos.dart` and from the balances table. |
| 04 | Item-card tabs: basic, warehouses & locations, branch prices, unit conversion, units, scale items, barcode, other existing properties | Every field already exists in the edit dialog except branch prices, reorder point, English name, brand and costing method per item | Tabbed card layout; branch prices; per-item locations | Tab map in C.3. New data: `product_locations` (C/B-06); **branch prices are open question Q6**. Option A: resolve `warehouse_prices` through the branch's default warehouse and make POS read it. Option B: a new `branch_prices` table. Both touch POS pricing, so this is a separate, later phase. |
| 05 | Follow the reference image, don't copy it literally, don't remove functions | — | — | The design in C.3 keeps every dialog field. The card adds read and edit surfaces; `ProductEditDialog` stays as the full editor behind the «تعديل» button in phase 1. |
| 06 | «المخزون» screen → «أرصدة المخزون» and add a «الموقع» column | The balances table has no location. Bin quantities exist in `location_stock` only when `warehouse_bins_enabled` is on; there is no per-item assigned location | The concept of an item's home location; the column | (a) Rename the label at index 8 (auth_providers :833), the screen title (`inventory_picpos_screen.dart:122`, +12 bytes, within its 131-byte headroom), the catalog `SecurityScreenGate` title `tr('المخازن')` (:79-90) and the admin-home label. (b) New raw table `product_locations` (definition in D-P1): the item's assigned location per warehouse, independent of whether bins are enabled. (c) The «الموقع» column shows: the primary `product_locations.code` for the selected warehouse; if bins are enabled, the non-DEFAULT `location_stock` bins with quantity > 0, joined as `A-01-04 +2` with a tooltip listing quantity per bin; otherwise «بدون موقع». With «كل المستودعات» selected, show «متعدد» with a tooltip listing per warehouse. All of this logic goes in **new files** (`product_location_labels_provider.dart`, `stock_location_cell_picpos.dart`); `stock_balances_table_picpos.dart` gets one column plus one cell (about 400 bytes). |
| 07 | «إدارة المستودعات والمواقع»: define and edit locations and link each to a warehouse | `WarehouseLocationsScreen` (plain Material, one warehouse at a time, opened from Settings → branches); local DB only | A PicPos screen in the inventory group; server-mode writes; fields name, notes and optional parent | New `ScreenId.warehousesAndLocations(90)`, label `'إدارة المستودعات والمواقع'`, icon `PhosphorIconsBold.warehouse`, permission `warehouses_view` to see it and `warehouses_manage` to write. Layout: master–detail (C.5). Extend `warehouse_locations` with `name`, `notes`, `parent_id`, `location_type` (D-P1). Add API routes for location CRUD (D-P2) so a client machine writes through the server. Keep the old screen reachable from Settings → branches, or point that button at the new screen (**Q9**). |
| 08 | Excel import: add and read a «الموقع» column, link it to the item's warehouse, optional, warn when the location is unknown | Positional reader with 23 columns; errors only; one warehouse column (20) | Column 23 «الموقع»; a warnings channel | **Append** `الموقع` as column 23 (after `الإضافات`), so files from older templates and the positional tests keep working. The value is matched to `warehouse_locations.bin_code`, case-insensitive and trimmed, within the warehouse from column 20, falling back to the product's `warehouseId`, then the default warehouse. Found: upsert a primary row in `product_locations`. If opening quantity > 0 **and** bins are enabled, move the opening quantity from DEFAULT to that bin with `moveStockBetweenBins`. Empty: do nothing. Unknown code or no warehouse: **warning, not error**; the product is still imported. New `ImportResult.warnings` (`List<ImportRowWarning>`) shown as a second section in `ImportErrorsDialog` («تنبيهات: مواقع غير معروفة»). Auto-creating unknown locations is **Q7**. |
| 09 | «بطاقة المستودع»: name, code, address/location, status, notes, sub-locations | The warehouse dialog has name, branch, type and cost center only; the schema has no code, address or notes | New columns; a new screen | Add **Drift** columns to `Warehouses`: `code TEXT NULL` (unique when not null), `address TEXT NULL`, `notes TEXT NULL`. Drift columns are recommended over raw SQL so the generated data classes, sync strategies and PG parity healing carry them automatically. Status = `isActive`. Screen `WarehouseCardPicposScreen(warehouseId)`, opened with `Navigator.push` from the screen in 07 (**no ScreenId**, so no new nav entry; **Q8**). Extend `POST/PUT /api/warehouses` with `code, address, notes, isActive, type, costCenterId`. That also fixes the current loss of `type` and `costCenterId` in server mode. |
| 10 | Transfer document: «موقع الإرسال» in the source warehouse and «موقع الاستلام» in the destination; validate that each belongs to its warehouse; save them on the document | Desktop transfer is immediate with no locations; the phone's staged transfer stores no location | Header from/to location; validation; bin movement; API | Add **Drift** columns `InventoryBonds.fromLocationId`, `toLocationId` (nullable) and `InventoryBondItems.locationId` (nullable, per-line override of the source location, for 02 and future picking). `transferStock(fromLocationId?, toLocationId?)` checks `warehouse_locations.warehouse_id` against each warehouse and that the location is active, raising `'الموقع لا يتبع المستودع المحدد'`. When bins are enabled, deduct `location_stock` in the source location (FEFO within the bin) and add to the destination location instead of DEFAULT. When bins are disabled, still store both ids on the document and stamp `stock_movements.location_id` on both legs. Payload for `/api/inventory/transfer` and the interceptor gains `fromLocationId/fromLocationGlobalId/toLocationId/toLocationGlobalId`; the server resolves them by `global_id`. Phone (optional phase): `request()` accepts `fromLocationBarcode`, `receive` accepts `toLocationBarcode`, both stored on `wh_mobile_docs`. The "in transit / received" columns in the image only make sense with the staged flow (**Q10**). |

**Overall note: «توحيد تعريف الموقع».** `warehouse_locations` becomes the single master for locations. Every screen, Excel file and document refers to a location by `(warehouse, code)`, with `code` = `bin_code`, unique per warehouse (it already is). Labels on screen show `code — name`. The DEFAULT row is shown as **«بدون موقع»** everywhere, which gives existing data a location without any data change.

---

## C. Design spec (RTL, PicPos)

Common rules:
- Every new screen uses `PicPosScreenScaffold` (title, subtitle, Phosphor icon, headerActions), `PicPosToolbar` + `PicPosFilterStrip`, `PicPosDataTable`, `PicPosDialog`, `PicPosFormGrid`/`PicPosFormField`, `PicPosKpiRow`, and status via `PicPosPillCell`/`PicPosDocStatus`.
- Colors come from `PicPosTheme`/`context.picpos*`; no hard-coded hex values.
- Every string goes through `tr()` with an en.json entry.
- Wireframes are drawn right to left: the first column is at the right edge.

### C.1 Sidebar group «المخزون والمستودعات» (proposed order)
```
📦 المخزون والمستودعات
   الأصناف                      (4)  package
   التصنيفات                    (5)  squaresFour
   بطاقة الصنف            NEW  (89) identificationCard
   أرصدة المخزون   ← كان «المخزون»          (8)  warehouse
   سند إدخال       ← كان «أرصدة المخزون»    (19) arrowCircleDown (was clipboardText)
   سند إخراج              NEW  (88) arrowCircleUp
   تحويل بين المستودعات  ← «سند تحويل اصناف»؟ (20) arrowsLeftRight   [Q2]
   حركة المخزون                 (29) arrowsDownUp
   إدارة المستودعات والمواقع NEW (90) warehouse / mapPin
   (retired in PicPos: 38, 41, 42 — unchanged)
```
- The owner's notes require only that «سند إخراج» sit directly under «سند إدخال» and that «أرصدة المخزون» stay a separate screen. The rest of the order is a proposal (**Q2**).
- Renaming index 20 would break two tests that pin `'سند تحويل اصناف'` (`test/unit/sidebar_owner_layout_test.dart:142-145`, `test/unit/nav_search_test.dart:69-74`); update them only if the owner approves.
- Nav search keywords (`lib/domain/models/nav_search.dart:161`):
  - 88: `['إخراج','صرف','سند']`
  - 89: `['بطاقة','صنف','كارت']`
  - 90: `['مواقع','رفوف','مستودع','مخزن']`
  - add `'أرصدة'` to 8 and `'إدخال'` to 19

### C.2 Balances: «أرصدة المخزون» (existing screen, column added)
```
┌ أرصدة المخزون ─────────────────────────────── [طباعة] [تصدير؟Q11] ┐
│ [KPI: عدد الأصناف] [قيمة المخزون] [أصناف تحت الحد] [نفدت]           │
│ بحث… | المستودع ▾ | التصنيف ▾ | الموقع ▾ (NEW, enabled when a       │
│                                     warehouse is chosen) | ☐ منخفض  │
├─────────────────────────────────────────────────────────────────────┤
│ كود | الباركود | الصنف | التصنيف | الوحدة | الموقع | المخزون | الحالة │
│      |          |       |         |        |A-01-04 |  124   | جيد    │
│      |          |       |         |        |بدون موقع|   8    | منخفض  │
│      |          |       |         |        |A-01 +2 ⓘ|  40   |        │  ← tooltip: per-bin qty
│ … إجراءات: تسوية | ملصق | بطاقة الصنف (NEW) | تعيين موقع (NEW)        │
└─────────────────────────────────────────────────────────────────────┘
```
- «الموقع» sits between الوحدة and المخزون; existing columns stay.
- «تعيين موقع» opens a small `PicPosDialog`: warehouse (prefilled), a location dropdown filtered to that warehouse, and a «موقع رئيسي» toggle. It writes `product_locations`.
- The location filter applies only when one warehouse is selected.
- Column «الصلاحية» stays, as long as the table width allows; it moves into the tooltip under 1280 px.

### C.3 «بطاقة الصنف» (new screen)
```
┌─────────────────────────────────────────────────────────────────────┐
│ [صورة]  Lenovo ThinkPad E14   ● نشط             سعر البيع  850.00 │
│         الاسم الثاني (Q5)                         التكلفة 620.00     │
│         كود 77-1001 · أجهزة حاسوب · الوحدة: قطعة  هامش 27%           │
│ [بحث صنف…]                              [تعديل كامل] [طباعة ملصق]   │
├─────────────────────────────────────────────────────────────────────┤
│ نظرة عامة | المستودعات | التسعير | الحركة | الإعدادات |              │
│ الهوية والوحدات والفروع | الملفات والمحاسبة | مواقع المخزون           │
├──────────────────────────────────────────┬──────────────────────────┤
│ الاسم ________   الاسم الثاني ________    │  ┌ مستوى المخزون ───────┐ │
│ التصنيف ▾        وحدة الأساس ▾           │  │      124 قطعة        │ │
│ الباركود ______  طريقة التكلفة: المتوسط  │  │ ▓▓▓▓▓▓▓▓░░           │ │
│                  المرجح (إعداد عام 🔒)    │  │ الحد الأدنى     50   │ │
│ النوع ▾  المورد ▾  المستودع الافتراضي ▾  │  │ حد إعادة الطلب  30(Q4)│ │
│                                          │  │ ● مستوى مخزون جيد    │ │
│                                          │  └──────────────────────┘ │
└──────────────────────────────────────────┴──────────────────────────┘
```
- The form sits on the right (RTL start) and the stock card on the left, as in the reference image.
- The progress bar is `current / max(minStock*3, current)`.
- Status chip: نفد (≤0), منخفض (≤ minStock), جيد.

Tab → data map:

| tab | content | source (exists / new) |
|---|---|---|
| نظرة عامة | Header; basic fields (read-only in phase 1, inline edit in phase 2); stock card | `products` (name, code, barcode, categoryId, unitId, productType, supplierId, warehouseId, minStock, currentStock, salePrice, costPrice, imagePath/Data); costing method read-only from `CostingMethodService.load` |
| المستودعات | Table: المستودع, الموقع الرئيسي, الكمية, المحجوز, متوسط التكلفة, سعر المستودع | `inventory_balances` (qty, reservedQuantity, averageCost) + `product_locations` + `warehouse_prices` — exists, except product_locations (new) |
| التسعير | Sale, wholesale, platform prices (طلبات/كريم/أشيائي), warehouse prices, price lists the item belongs to, **branch prices (Q6)** | `products.*Price`, `warehouse_prices`, `price_list_items`; branch prices are new or derived |
| الحركة | Movements table with warehouse and location filters and in/out/net totals | `productMovementsProvider` / `stock_movements` (+ `location_id`); reuse `stock_movements_table_picpos.dart` |
| الإعدادات | trackInventory, allowNegativeSale, trackExpiry/defaultShelfDays/alertDaysBefore, isActive, isLocked, tax (`ProductTaxFields`), showInPos? | `products` — exists |
| الهوية والوحدات والفروع | Barcodes (primary + `product_barcodes`); units table (unit, barcode, conversion factor `quantityInBase`, price, default for sale/purchase); scale section (scaleType, PLU, price per kg, weightUnit, isSoldByWeight); branch availability (from category branch visibility, read-only) | `product_barcodes`, `product_units`, `products.scale*`, `categories.isGlobal/branchIds` — exists |
| الملفات والمحاسبة | Image, attachments (`PicPosAttachmentsPanel`: **check it supports a product entity**), e-invoice codes (egsCode, gpcCode, itemTaxType/Subtype), inventory and cost accounts (read-only, from the account mapping) | `products` — exists; accounts come from the global mapping |
| مواقع المخزون | For each warehouse: the assigned locations (`product_locations`, primary marked) and bin quantities by batch (`location_stock`); actions: assign/unassign location, set primary, move between bins (when bins are enabled) | new `product_locations` + existing `location_stock` / `moveStockBetweenBins` |

- Edit flow in phase 1: «تعديل كامل» opens the existing `ProductEditDialog`, then the card refreshes. Nothing is lost.
- Phase 2 (optional): inline editing per tab, reusing the dialog's save path, which has to be extracted into a service first. `product_edit_dialog.dart` has only 285 bytes of headroom, so the extraction must *shrink* it.
- The card is about 8 tab widgets plus a header and a controller. Each goes in its own file under `lib/presentation/item_card_picpos/` (`screens/item_card_picpos_screen.dart`, `widgets/item_card_header.dart`, `widgets/tabs/item_card_overview_tab.dart` … `item_card_locations_tab.dart`, `providers/item_card_providers.dart`), each under 30 KB.

### C.4 «سند إدخال» / «سند إخراج»
```
┌ سند إخراج ─────────────── رقم: OUT-000123 (تلقائي)  [حفظ] [طباعة] ┐
│ نوع الإخراج ▾ (صرف | تالف | استهلاك داخلي)  المستودع ▾  الموقع ▾    │
│ التاريخ  | مركز التكلفة ▾ | البيان ______________________________   │
├─────────────────────────────────────────────────────────────────────┤
│ الصنف | الموقع (افتراضي من الرأس) | المتاح | الكمية | التكلفة | حذف │
└─────────────────────────────────────────────────────── الإجمالي ────┘
```
- This is the same screen as «سند إدخال», with direction `out`.
- «سند إدخال» gets the same header location dropdown; incoming stock goes into that bin (or DEFAULT).
- The location dropdown lists only that warehouse's active locations. The first option is «بدون موقع» (DEFAULT).
- The issue voucher's «المتاح» column shows the quantity in the chosen location when bins are enabled, otherwise the warehouse quantity.

### C.5 «إدارة المستودعات والمواقع»
```
┌ إدارة المستودعات والمواقع ──────── [+ مستودع] [+ موقع] [تفعيل المواقع] ┐
├───────────────────────┬─────────────────────────────────────────────┤
│ المستودعات            │ مواقع: المستودع الرئيسي        بحث… | الحالة ▾ │
│ ▸ المستودع الرئيسي ●  │ الرمز | الاسم | الممر | الرف | الطبقة | النوع | │
│   مستودع إربد         │ الأصناف | الحالة | إجراءات                     │
│   مستودع التالف ○     │ A-01-04 | رف لابتوبات | A | 01 | 04 | رف | 12 |│
│ [بطاقة المستودع]      │ نشط | تعديل · ملصق · نقل · تعطيل              │
│                       │ DEFAULT → «بدون موقع» (locked row)            │
│                       │ ── تقرير تسوية المواقع (collapsible) ──        │
└───────────────────────┴─────────────────────────────────────────────┘
```
- The warehouse list is on the right, locations of the selected warehouse on the left.
- Location dialog (`PicPosDialog`) fields:
  - المستودع ▾ (required; locked when editing a location that holds stock)
  - الرمز * (unique per warehouse)
  - الاسم
  - الممر / الرف / الطبقة
  - الموقع الأب ▾ (optional, Q12)
  - النوع ▾ (منطقة/ممر/رف/خانة, Q12)
  - الحالة
  - ملاحظات
- Carries over the old screen's behavior: label printing, move between bins, deactivation guard, reconciliation report, «منع البيع بدون دفعة صالحة» toggle.

### C.6 «بطاقة المستودع»
```
┌ بطاقة المستودع: المستودع الرئيسي  ● نشط          [تعديل] [تعطيل] ┐
│ الاسم ____  الرمز ____  الفرع ▾  النوع ▾  مركز التكلفة ▾            │
│ العنوان/الموقع ________________________  ☐ افتراضي للفرع            │
│ ملاحظات __________________________________________________________ │
├─ KPI: عدد الأصناف | قيمة المخزون | عدد المواقع | مواقع فارغة ──────┤
│ المواقع التابعة (same table as C.5, filtered)       [+ موقع]       │
└─────────────────────────────────────────────────────────────────────┘
```

### C.7 «التحويل بين المستودعات»
```
┌ التحويل بين المستودعات                         [حفظ/تنفيذ التحويل] ┐
│ (staged only, Q10) طلب ● ─ اعتماد ─ قيد الطريق ─ استلام جزئي ─ إغلاق │
├──────────────── المصدر ───────────┬─→─┬────────── الوجهة ───────────┤
│ المستودع المصدر ▾  موقع الإرسال ▾  │   │ المستودع المستلم ▾ موقع الاستلام ▾│
│ (A-01-04)                          │   │ (B-02-01)                    │
├────────────────────────────────────┴───┴─────────────────────────────┤
│ البضاعة المنقولة                                                      │
│ الصنف | دفعة التحويل | المتاح بالمصدر* | كمية التحويل | [قيد الطريق | │
│ مستلم] (staged only)                                                  │
└─────────────────────────────────────────────────────────────────────┘
```
- * «المتاح بالمصدر» = the quantity in the source location when bins are enabled and a location is chosen; otherwise the warehouse quantity.
- Changing a warehouse resets its location to «بدون موقع».
- The location dropdowns list only the chosen warehouse's active locations, which enforces «تبعية الموقع» in the UI. The DAO and the server check it again.
- «دفعة التحويل» (batch) is shown when the product tracks expiry; today `carryTransferLots` chooses lots by FEFO automatically, so for phase 1 this column is shown read-only as «تلقائي (FEFO)».

### C.8 Excel «الموقع» column with warnings
- **Template:** column 23 header «الموقع». The export fills it with the primary location code in the product's default warehouse.
- **After import:** the existing toast becomes «تم استيراد N صنفاً — M تنبيه». The dialog has two sections: «أخطاء (لم تُستورد)» (existing) and «تنبيهات (استُوردت دون موقع)», with rows like `صف 14 · كود 77-1001 · الموقع "A-9-9" غير معرّف في «المستودع الرئيسي»`, plus a copy button. Unknown locations are optionally auto-created (Q7).

---

## D. Implementation plan

### D.0 Pre-flight decisions (owner, then lead)
Answer Q1–Q12 (section F) first. The schema in P1 depends on Q4 (reorder point), Q5 (English name, brand), Q6 (branch prices) and Q12 (location hierarchy). Without answers, P1 should add only what is listed below as "safe".

### D.1 Phases and worker tasks
Scopes don't overlap; numbers show the order. Tasks in the same phase can run in parallel unless marked otherwise.

**P1: schema v200.** One worker; everything else depends on it.
- **Files:**
  - `lib/data/database/migrations/epoch_3_v196_v205.dart`: append `if (from < 200) { await _safeMigrate('v200 inventory locations', ensureInventoryLocationsV200); }`.
  - `lib/data/database/warehouse_locations_schema.dart`: new raw DDL for SQLite **and** PG, with `ensureInventoryLocationsV200` called from inside `ensureWarehouseLocationsSchema` (so onCreate and PG startup pick it up without touching `database.dart`).
  - `lib/data/database/tables/inventory_tables.dart`: Drift columns.
  - `lib/data/database/database.dart`: **only** `schemaVersion => 200` (0 bytes).
  - `lib/data/database/schema_version_limit.dart` and `lib/data/database/database_schema_history.dart`.
  - Regenerate `database.g.dart` (generated, exempt from the ratchet).
- **Raw DDL**, idempotent, in both dialects:
  - `_dmAddColumns('warehouse_locations', ['name TEXT','notes TEXT','parent_id INTEGER','location_type TEXT'])`
  - `CREATE TABLE IF NOT EXISTS product_locations (id PK, global_id TEXT UNIQUE, product_id INTEGER NOT NULL REFERENCES products(id), warehouse_id INTEGER NOT NULL REFERENCES warehouses(id), location_id INTEGER NOT NULL REFERENCES warehouse_locations(id), is_primary INTEGER NOT NULL DEFAULT 1, created_at, last_modified_at, deleted_at, origin_client_id, row_version, UNIQUE(product_id, warehouse_id, location_id))`, plus an index on `(warehouse_id, location_id)`.
  - Default barcode fix for **new** DEFAULT bins: use the warehouse's `global_id` when there is one (`BIN-<wh global>-DEFAULT`). Existing rows are left as they are, and the clash needs investigating first (risk R6).
- **Drift columns:** `Warehouses.code/address/notes`; `InventoryBonds.fromLocationId/toLocationId`; `InventoryBondItems.locationId`. The v200 step adds them with `m.addColumn(...)` (or `_dmAddColumns`, matching sibling steps). On PG, `database_pg_parity.dart` heals missing Drift columns at startup.
- **Optional, only if the owner approves Q4/Q5:** `products.reorder_point REAL`, `products.name_en TEXT`, `products.brand TEXT` (Drift columns on `product_tables.dart`).
- **Sync registration** for `product_locations`, mirroring `location_stock`:
  - `lib/services/api/routes/api_sync_pull_tables.dart` (:81 `_syncPullTables`, :240 `_transactionalPullTables`)
  - `lib/services/delta_pull_service.dart` (:87/:122 `pullTables` in FK order after `warehouse_locations`, :359, :471). **263 bytes of headroom**; adding `'product_locations',` three times is about 75 bytes, which fits.
  - `lib/services/id_namespace_service.dart:110`
  - `database.dart:749` `_syncHardenedTables`: **36 bytes**, and `'product_locations', ` is about 21, which fits but uses up most of the room. Alternatively leave it out and say so in the parity docs.
  - `lib/data/database/database_pg_parity.dart:402` `rawSqlManagedTables`
  - `test/structural/sync_column_membership_guard_test.dart:103`
- **Tests:** a new `test/integration/inventory_locations_v200_test.dart` (fresh DB, upgrade from 199, idempotent re-run, existing data gets no location rows and all reads still work), plus `test/structural/migration_numbering_test.dart`, `file_size_ratchet_test.dart` and `test/integration/backup_restore_drill_real_test.dart`.
- **Coordinate the number:** check for other branches or sessions that are also claiming v200 (R1).

**P2: data layer and API.** Two workers in parallel after P1.
- **P2a (DAO and service; desktop local):**
  - `daos/warehouse_locations_ops.dart` (part, 6.9 KB): extended save/edit with name, notes, parent and type; `locationsForWarehouse(activeOnly)`; `resolveLocationByCode(warehouseId, code)`; `assertLocationInWarehouse`; product_locations CRUD (`assignProductLocation`, `primaryLocations(warehouseId)`, `productLocations(productId)`).
  - `daos/inventory_transfers_dao.dart`: `transferStock` gets `fromLocationId`/`toLocationId` (bin-aware deduction and addition; stamp `stock_movements.location_id` on both legs).
  - `lib/services/inventory_service.dart` (16.8 KB): `createIssueBond`; `transferStock` passes the locations through; `createAddingBond` gets an optional `locationId`.
  - New tests: `test/integration/transfer_locations_test.dart` and `issue_bond_test.dart` (journal entry and stock; a location from the wrong warehouse is rejected; with bins disabled the document still stores the location ids).
- **P2b (server API and interceptors):**
  - New `lib/services/api/data/api_data_locations.dart` with routes:
    - `GET /api/warehouses/<id>/locations`
    - `POST /api/warehouse-locations`
    - `PUT /api/warehouse-locations/<id>`
    - `POST /api/warehouse-locations/<id>/deactivate`
    - `PUT /api/products/<id>/locations`
  - Permissions: `warehousesView` for reads, `warehousesManage` for writes.
  - Register the routes in `api_routes_write.dart` (and the read routes file).
  - Extend `postStockTransfer` with the location fields (resolved by global id; validate that each belongs to its warehouse; 422 `location_warehouse_mismatch`) and `postInventoryBond` with `type=='out'` (negative quantity, guard, journal entry) and `locationId`.
  - Extend `POST/PUT /api/warehouses` with code, address, notes, isActive, type and costCenterId.
  - New interceptor methods in a new `cwi_inventory_locations.dart`. Small edits to `cwi_trading_purchases.dart` for the transfer and bond payloads and to `server_proxy_*` (check headroom first).
  - Tests: extend `test/integration/wh_lan_transfer_route_test.dart` and add a `locations_api_route_test.dart`.
  - Rate limiting: add the new write routes in `api_rate_limiter.dart` if it lists routes explicitly.
- **Permission codes:** reuse `warehouses_view`/`warehouses_manage`/`inventory_view`/`inventory_edit`/`inventory_transfer`. Optional new code `inventory_issue` (if the owner wants issuing separated from receiving). It would go in `permission_codes.dart` (2 KB headroom), the enforcement registry, `role_grant_matrix.dart`, and `test/structural/picpos_permission_parity_test.dart`.

**P3: navigation and renames.** One worker, after P1 (needs only the ScreenId numbers).
- **Extraction first:** move the inventory `NavItemDef`s (auth_providers :828-842) into a new file `lib/data/providers/nav_inventory_items.dart` as `const kInventoryNavItemDefs = <NavItemDef>[…]` and spread it back with `...kInventoryNavItemDefs`. Do the same for the inventory `screenPermissionMap` entries (`kInventoryScreenPermissions`, a const map spread). This makes `auth_providers.dart` smaller; then lower its baseline with `dart run tool/update_file_size_baseline.dart`.
  - Check that `NavItemDef` is importable without a circular import problem; Dart tolerates import cycles, but the const spread needs the list to be `const`.
  - Add 88, 89, 90 to `kPicPosOnlyNavIndexes` (:1035) if UralCash shouldn't get them (Q1).
- **Labels:** index 8 → «أرصدة المخزون», 19 → «سند إدخال», add 88/89/90, and the group/section label from note 01.
- **Other files:**
  - `lib/core/navigation/screen_id.dart` and `lib/core/enums/app_screen.dart`: values 88, 89, 90.
  - `lib/app_main_screen_catalog.dart`: `ScreenConfig`s with a fallback widget for UralCash.
  - `lib/core/navigation/screen_registry.dart`: a `withPicposInventoryScreens` helper inserted after `stockTransfer`, chained in `forProfile`.
  - `lib/web/web_screen_scope.dart`: 88–90 in `kWebDeferredScreenIds`.
  - `lib/domain/models/nav_search.dart`: keywords.
  - Admin-home label maps (both brands).
  - en.json: `المخزون والمستودعات`, `سند إدخال`, `سند إخراج`, `بطاقة الصنف`, `إدارة المستودعات والمواقع`, `بطاقة المستودع`, `الموقع`, `بدون موقع`, `موقع الإرسال`, `موقع الاستلام`, `الموقع لا يتبع المستودع المحدد`, `تحويل بين المستودعات` (if Q2), `حد إعادة الطلب`, `تنبيهات`, …
- **New guard test:** `test/structural/inventory_nav_wiring_test.dart` (labels, order, «سند إخراج» directly after «سند إدخال», 88–90 PicPos-only), in the style of `hr_payroll_nav_wiring_test.dart`.
- Until P4–P7 land, temporary screens are fine as long as each `ScreenConfig` builder points at a real widget. Alternatively land P3 after the screens exist (recommended: land the renames first, add the new nav entries together with each screen).

**P4: balances «الموقع» column.** One worker, after P2a.
- New `lib/presentation/inventory_picpos/providers/product_location_labels_provider.dart` (family keyed by warehouseId → `Map<productId, LocationLabel>`, one query joining `product_locations`, `location_stock` and `warehouse_locations`).
- New `widgets/stock_location_cell_picpos.dart` (cell, tooltip, «بدون موقع»).
- New `widgets/assign_location_dialog_picpos.dart`.
- `stock_balances_table_picpos.dart`: add the column and the row action (about 600 bytes of its 1 651).
- `inventory_picpos_screen.dart`: title rename, plus passing the selected warehouse id to the table if the table doesn't already receive it. **Measure first; there are 131 bytes.** If that isn't enough, the table reads the selected warehouse from a provider instead.
- Widget test `test/widget/stock_balances_location_column_test.dart`.

**P5: locations management and warehouse card.** One worker, after P2a/P2b.
- New `lib/presentation/warehouses_picpos/` with `screens/warehouses_locations_picpos_screen.dart`, `screens/warehouse_card_picpos_screen.dart`, `widgets/location_edit_dialog_picpos.dart`, `widgets/locations_table_picpos.dart`, `providers/warehouse_locations_providers.dart`.
- Writes go through the interceptor (server mode) or local DAO (standalone), like `warehouse_edit_dialog.dart`.
- `warehouse_edit_dialog.dart` (7.4 KB): add code, address, notes, isActive.
- `branches_picpos_screen.dart`: point «مواقع التخزين» at the new screen (Q9).
- Web: `WebWriteGuard` as in the old screen.
- Widget tests.

**P6: «بطاقة الصنف».** One or two workers, after P2a.
- New `lib/presentation/item_card_picpos/**` as in C.3. Read paths reuse existing providers and repositories (`productRepositoryProvider`, `warehouseStockMapProvider`, `productMovementsProvider`, the `getWarehousePrices` repository method, `getProductUnits`, `getProductBarcodes`; **check exact names**).
- «تعديل كامل» uses `ProductEditDialog` unchanged.
- Row action «بطاقة الصنف» in `products_table_picpos.dart`, which is not ratchet-listed; check its size.
- Widget tests per tab, and an English-sweep check.
- Split it: P6a covers the header plus نظرة عامة/المستودعات/الحركة/مواقع المخزون; P6b covers التسعير/الإعدادات/الهوية والوحدات والفروع/الملفات والمحاسبة.

**P7: «سند إخراج» UI and «سند إدخال» location.** One worker, after P2a/P2b.
- `inventory_bonds_picpos_screen.dart` (21.4 KB): direction parameter, header location dropdown, «المتاح» column.
- `lib/presentation/screens/inventory/providers/inventory_bonds_controller.dart`: `saveIssueBond`.
- Bond print template if one exists (check `report_pdf_generator.dart`).
- Tests.

**P8: transfer document with locations.** One worker, after P2a/P2b.
- `stock_transfer_picpos_screen.dart` (20 KB): the two location dropdowns, source/destination panel layout, «المتاح بالمصدر» per location.
- `lib/presentation/screens/inventory/providers/stock_transfer_controller.dart`.
- Tests.
- The staged status bar only if Q10 is "yes", which would be a larger feature: desktop staged transfers using `wh_transfer_service`.

**P9: Excel location column.** One worker, after P2a.
- `excel_service.dart` (header plus export value; 16 KB headroom), `excel_product_import.dart` (read `row.length > 23 ? row[23] : null`, resolve, collect warnings), `excel_import_result.dart` (`warnings`), `import_result_feedback.dart` (warnings section).
- `test/perf/reference_excel_service.dart` and `product_import_equivalence_test.dart`: update the reference or the expectations.
- New `test/unit/excel_import_location_column_test.dart`: known location, unknown location gives a warning, empty does nothing, an old file without the column works.
- Leave `csv_import_export_service.dart` out of scope (it has no UI caller).

**P10: phone warehouse app.** Optional; one worker, after P2b.
- `lib/services/api/m1_wh/wh_transfer_service.dart` and `wh_stock_doc_handlers.dart`: accept `fromLocationBarcode` and `toLocationBarcode` (resolved with `locationByBarcode` in `wh_locations.dart`; must belong to the doc's warehouse), stored in `wh_mobile_docs.data_json` or new columns in `wh_mobile_docs_schema.dart`; on dispatch/receive, move bin stock.
- `packages/picpos_api_client/lib/src/wh_doc_contracts.dart`: optional location fields on `WhDoc`.
- `mobile_warehouse/lib/screens/transfer_pages.dart` (+ `line_picker.dart`): a scannable bin field for source and destination.
- Tests: `test/integration/wh_transfer_*`, and `test/integration_pg/wh_*` (PG needed).

**P11: QA sweep.** One worker, last. Run everything in D.2, a manual RTL check on Windows at 1366×768 and 1920×1080, server mode with a PG server and one client, an upgrade from a real v199 backup.

### D.2 Test plan (commands to run; none were run for this report)
- **Structural:** `flutter test test/structural/file_size_ratchet_test.dart test/structural/migration_numbering_test.dart test/structural/sync_column_membership_guard_test.dart test/structural/i18n_coverage_test.dart test/structural/alter_table_sync_columns_guard_test.dart`
- **Navigation:** `flutter test test/unit/screen_permission_map_test.dart test/unit/bookings_screen_wiring_test.dart test/unit/permissions/screen_visibility_parity_test.dart test/unit/sidebar_owner_layout_test.dart test/unit/nav_search_test.dart test/unit/web_screen_scope_test.dart test/unit/brand_isolation_test.dart test/widget/screen_breadcrumbs_test.dart test/unit/i18n_catalog_quality_test.dart`
- **English sweep:** `flutter test test/widget/i18n_all_screens_english_sweep_test.dart` (renders every `AppScreen` in English)
- **Inventory:** `flutter test test/integration/mc1_bins_fefo_test.dart test/integration/inventory_transfer_e2e_test.dart test/unit/stock_transfer_globalid_roundtrip_test.dart test/unit/spec_151_b03_b04_transfer_wac_negative_test.dart test/scenarios/sc_f_inventory_test.dart test/integration/wh_lan_transfer_route_test.dart test/integration/wh_transfer_damaged_receive_test.dart test/integration/wh_transfer_distinct_test.dart test/unit/opening_stock_gl_test.dart`
- **Excel:** `flutter test test/unit/excel_import_products_rerun_test.dart test/unit/excel_import_numfmt_defect_test.dart test/unit/product_import_transaction_test.dart test/perf/product_import_equivalence_test.dart test/widget/import_result_feedback_test.dart`
- **Postgres** (needs a PG instance): `test/integration_pg/pg_schema_parity_integration_test.dart`, `pg_phase4_sync_columns_pg_test.dart`, `sync_pull_master_scope_pg_test.dart`, `test/unit/pg_schema_parity_static_test.dart`, `test/unit/go_blockers_pg_schema_entity_coverage_test.dart`, `test/unit/sqlite_table_parity_heal_test.dart`
- **Backup:** `test/integration/backup_restore_drill_real_test.dart` (schema-limit pin)
- **Static analysis:** `flutter analyze`; `dart run build_runner build` after the Drift edits
- **Phone app:** `flutter test` inside `mobile_warehouse/` and `packages/picpos_api_client/` if P10 is done

### D.3 Migration, rollback and backward compatibility
- **All additive:** new nullable columns, a new table, no renames or drops. Older clients ignore the new columns.
- **Version mismatch:** a v200 server talking to a v199 client works. Pulled `product_locations` rows are unknown to the old client; check that delta pull skips tables it doesn't know rather than failing (R5).
- **Existing data:** no `product_locations` rows and no from/to locations on old bonds. The UI shows «بدون موقع» (the DEFAULT bin) everywhere. When bins are disabled (the default), stock behaves exactly as today; locations are labels only.
- **Rollback:** the app refuses to open a database newer than `kMaxSupportedSchemaVersion`, so going back means restoring the pre-upgrade backup. Ship with the usual pre-migration auto-backup and confirm it runs for v200.
- **Feature flag:** the location UI shows only when at least one non-DEFAULT location exists, or when the setting `inventory_locations_ui_enabled` is on (owner's choice). This avoids empty columns for shops that don't use locations.
- **Server mode:** writes go through the new API routes. Pure local writes, like the current bin screen, are replaced, so client and server can't drift apart.

### D.4 Risks
- **R1:** the v200 migration number may collide with parallel branches; agree the number before P1.
- **R2: ratchet headroom.** `database.dart` 36 bytes, `auth_providers.dart` 113, `inventory_picpos_screen.dart` 131, the product dialogs about 280. The plan works around all of them (existing parts, extraction, new files). A worker who ignores this will fail `file_size_ratchet_test`.
- **R3: tests pinning names.**
  - `'سند تحويل اصناف'` in `sidebar_owner_layout_test.dart:142-145` and `nav_search_test.dart:69-74` (only if index 20 is renamed).
  - Group order `manufacturing` after `inventory` (:185); unaffected.
  - `picpos_shell_test.dart:77-80` and `picpos_hub_blocks_test.dart:156` use the text 'المخزون' as a shell or hub label, not the nav item; recheck after the rename.
  - No tests pin 'أرصدة المخزون' as a nav label or the hamzated 'الأصناف والمخزون'.
  - No golden files in the main tree; the only `goldens` hits are under `.claude/worktrees`.
- **R4:** the English sweep renders every screen in English. Every new Arabic literal needs an en.json entry, or that test fails.
- **R5: sync.** The new table must be added to every pull, namespace and parity list. Missing one gives silent client/server divergence. Delta pull FK order: `product_locations` after `products`, `warehouses` and `warehouse_locations`.
- **R6:** the existing `warehouse_locations` UNIQUE clash on delta pull (barcode `BIN-<local id>-DEFAULT`) will get worse once locations are used for real. Investigate and fix it in P1 or as a separate pre-fix.
- **R7:** the issue voucher posts a journal entry. The counter account purpose for `out` must be mapped (`inventoryBondAccountPurpose`); accounting tests have to cover it.
- **R8:** bin-aware transfers interact with FEFO and `carryTransferLots`. `mc1_bins_fefo_test` only checks warehouse totals, so per-bin assertions need adding.
- **R9:** phone apps and API clients. Adding optional fields is safe; new routes need `X-Idempotency-Key` handling only on the m1 surface.
- **R10:** Web build. New screens go to deferred and need `WebWriteGuard` on writes.
- **R11:** UralCash shares `kAllNavItemDefs`. A wrong spread or label change leaks into the other brand; use `kPicPosOnlyNavIndexes` and brand-gated labels if UralCash should keep old names (Q1).
- **R12:** the existing client→server opening-bond type bug (A.4). If it's fixed alongside this work, opening bonds on the server change behaviour; keep that fix as its own change.

### D.5 Effort estimate (one experienced dev, focused days)
| phase | days |
|---|---|
| P1 schema, sync, parity | 2 |
| P2a DAO and service | 2 |
| P2b API, interceptors, permissions | 2.5 |
| P3 nav, renames, i18n, guard tests | 1 |
| P4 balances location column | 1 |
| P5 locations management and warehouse card | 2.5 |
| P6 item card (8 tabs, read-first) | 5 |
| P7 issue voucher and in-voucher location | 2 |
| P8 transfer with locations (immediate flow) | 2 |
| P9 Excel location column and warnings | 1 |
| P10 phone app (optional) | 2.5 |
| P11 QA, PG, upgrade drill | 2 |
| **Total** | **about 23–25 days** (about 20 without P10). Staged desktop transfers (Q10 = yes) add about 5. Branch pricing at POS (Q6) adds about 3–4. |

---

## E. Unrelated findings (reported, not fixed)
1. Opening bonds created on a client reach the server as `type:'in'` (`lib/services/inventory_service.dart:195` vs `lib/services/api/data/api_data_inventory.dart:474`).
2. The scale-items Excel export writes 6 values under a 5-column header (`lib/data/services/excel_service.dart:337-390`).
3. In server mode the warehouse dialog's `type` and `costCenterId` never reach the server (`cwi_catalog_operations.dart:471-508`).
4. `warehouse_prices` is maintained by the product dialogs but never used at POS (`cart_controller.dart:372-396`).
5. The `warehouse_locations` UNIQUE clash during delta pull is still open (`docs/plans/2026-11-01-audit-server-client-fx-bom-bank.md:108`).
6. The positional Excel tests use header names that don't match the real template (`test/unit/excel_import_products_rerun_test.dart:45-57`).

## F. Open questions for the owner
1. **Q1:** rename the group to «المخزون والمستودعات» in PicPos only, or in UralCash too? Should the quick-sale settings section title «الأصناف والمخزون» follow?
2. **Q2:** the final order of the group, and should «سند تحويل اصناف» become «التحويل بين المستودعات» (the title in your image)?
3. **Q3:** types for «سند إخراج»: plain issue only, or also تالف / استهلاك داخلي / هدايا? Is approval needed (like waste and damage today)? Which counter account?
4. **Q4:** the image shows both «الحد الأدنى» and «حد إعادة الطلب». Today there is only `minStock` (Excel calls it «حد الطلب»). Add a separate reorder point?
5. **Q5:** the image shows an English name and a brand (Lenovo). Add `name_en` and `brand` fields, or leave them out?
6. **Q6:** «أسعار البيع للفروع»: prices per branch (new) or per warehouse (exists but POS ignores it)? Must the POS sell at the branch price?
7. **Q7:** Excel import with an unknown location: warning only, or offer to create the location automatically?
8. **Q8:** should «بطاقة المستودع» be its own sidebar entry, or open from «إدارة المستودعات والمواقع» (recommended)?
9. **Q9:** retire the old «مواقع التخزين» screen under Settings → branches, or keep it?
10. **Q10:** your transfer image shows request → approval → in transit → partial receipt → close. Should desktop transfers move to this staged flow (it exists on the phone), or stay immediate with locations added?
11. **Q11:** add Excel export and printing to «أرصدة المخزون»?
12. **Q12:** locations: flat codes unique per warehouse (e.g. `A-01-04`, recommended), or a tree (zone → aisle → shelf → bin)? Can one item sit in several locations of the same warehouse with stock per location (needs bins enabled), or is it one fixed location per item per warehouse?
13. **Q13:** «أصناف الميزان» in the item card: only the item's scale settings (type, PLU, price per kg), or also sending to the scale from the card?
14. **Q14:** costing method: the image shows it per item, but the system has one global method. Is a read-only display of the global method enough?
