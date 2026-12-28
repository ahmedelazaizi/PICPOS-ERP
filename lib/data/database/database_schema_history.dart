part of 'database.dart';

// Schema-version history for `AppDatabase.schemaVersion`. Comment-only part: the
// notes below were moved verbatim from the doc comment above the getter.

// Current schema version.
//
// Bump this whenever table definitions or migrations change.
// See [migration] for the full upgrade path.
// Schema v49: Phase 5.2-5.3 — Loyalty Points + Distribution
// Schema v142: Feature 004 (Multi-Branch Governance) — FixedAssets gains
// `global_id` (UUIDv7) + `linked_account_id` for atomic CoA sub-account linkage.
//
// Schema v143: Feature 005 (CoA Hardening) — re-aligns party sub-account
// parents from the phantom `'1201'`/`'2101'` codes (which were never in
// the seeder) to the seeded `'1121'`/`'2111'`. The migration attempts to
// move any orphan sub-accounts off `1201`/`2101` to the seeded counterparts
// then deletes the orphan parents — best-effort, no-op when those codes
// aren't present.
//
// Schema v144: Feature 005 Phase 8 — archives duplicate safe-linked
// accounts (orphan no-dash siblings of the canonical `111-XXXXX` rows)
// that some users created via the manual COA dialog. Soft-delete only,
// preserves rows that carry JE lines.
//
// Schema v145: Spec 008 / FR-001 — adds `branch_id` to `shifts` (nullable)
// so multi-branch users can record which branch each shift was opened on.
//
// Schema v146: Feature 009 (Auto-Deplete BOM on Sale) — adds
// `auto_deplete_on_sale` + `depletion_policy` columns on `bill_of_materials`,
// creates the `sale_bom_consumptions` append-only log, creates the
// `pos_terminals` master-data registry, and adds nullable
// `pos_terminal_id` on `shifts` for per-terminal policy resolution.
//
// Schema v150: Spec 151 (return-key fix) — RETURN journal entries are now
// keyed on the ORIGINATING invoice id, so multiple partial returns of one
// invoice share `(reference_type, reference_id)`. Drop + recreate
// `idx_je_autopost_dedup` with an exemption for the multi-JE reference types
// (returns + commercial papers + partial collections) so the second partial
// return no longer violates UNIQUE, and backfill historical hash-keyed
// return JEs onto their invoice id. Index-only change — no table/column
// change, so no generated schema regeneration is required.
//
// Schema v153: الأجرُ بالساعة والإضافي المحسوب (المهمة ٢) — جدولُ
// `work_holidays` (تقويمُ العطلات لكلّ فرع)، وعمودُ
// `employees.hours_per_day` (مقامُ أجر الساعة)، وعمودُ
// `overtime_records.is_manual_amount` (تعليمُ السجلّات القائمة كي لا
// يُعاد اشتقاقُها).
//
// Schema v155: ضريبةُ المبيعات على طلبات الطاولات — عمودا
// `table_orders.tax_enabled` (مرآةُ `CartState.taxEnabled`، افتراضُه
// `false`) و`table_orders.tax_rate` (لقطةُ `pos_default_tax_rate` كسريّةً
// لحظةَ فتح الطاولة، فلا يُعاد تسعيرُ حسابٍ عُرض على الضيف). بهما يصير
// المشحونُ على الفاتورة والمسجَّلُ على الطلب رقماً واحداً، فيسكت حارسُ
// `checkTableCharge` عن حقٍّ لا عن إضعاف.
//
// **١٥٦** — قيدُ `CHECK (NOT tax_enabled OR tax_rate > 0)` على
// `table_orders`: ما حرسته v155 عند مفتاح التفعيل صار مستحيلَ التمثيل في
// الجدول نفسِه. والترقيةُ تُعيد إنشاءَ الجدول (SQLite لا تضيف قيداً
// بـ`ALTER TABLE`) بعد تسويةِ أيِّ صفٍّ كاذبٍ قائم.
//
// **١٥٧** — شدُّ ذلك القيدِ إلى `tax_rate >= 0.01`: `> 0` كانت تقبل
// `0.0000001`، فالزرُّ «مفعَّل» والقيدُ راضٍ والمحصَّلُ صفرٌ بعد التقريب —
// الكذبةُ نفسُها بصورةٍ تمرّ من تحت قيدِ ١٥٦. والحدُّ الآن واحدٌ عند
// الأبواب الثلاثة: مدخلُ الإعدادات، و`setOrderTax`، وهذا القيد.
// ⚠️ ‏160: ١٥٩ أخذته جداولُ محرِّك الحجز حين دخلت `main`، وفرعُ
// `pos-flexible-permissions` كان قد أخذ ١٥٩ نفسَه لترقيةٍ أخرى — نقلِ فئة
// `pos_shift_close` إلى الخزينة. فرُفعت تلك إلى **١٦٠** عند الدمج، ورُفع
// حارسُها في [epoch_3] إلى `from < 160` معها. ولا تفصل بينهما: رقمٌ يُرفَع
// وحارسٌ يبقى قديماً = ترقيةٌ لا تُطبَّق أبداً وتمرّ صامتة.
// ⚠️ ‏162: ليست ميزةً بل إنقاذ. خطوةُ 161 كانت تنادي `alterTable` بلا
// `newColumns`، فرمت `no such column: "role"` وابتلعها `_safeMigrate`
// (تعدُّها خطأً عديمَ الأثر) — فخُتمت القواعدُ 161 وأعمدةُ المورد لم تُضَف،
// و`from < 161` لا يعود يفحصها. الخطوةُ الجديدةُ تفحص ثمّ تُصلح.
// ⚠️ **١٧٥ لا ١٧٤ عند الدمج (2026-09-20).** فرعُ الأصول جاء برقم ١٧٤ وهذا
// الفرعُ عند ١٧٥ (‏طلبُ الاستبعاد)، وحارسُ هجرتِه `from < 174` فيسري على
// كلِّ قاعدةٍ دون ١٧٤ سواءٌ خُتمت بـ١٧٥ أم لا. والخفضُ إلى ١٧٤ كان يُسقط
// `migration_numbering_test` (يطابق الرقمَ بأكبر كتلةِ هجرة) **ويُبطِل
// هجرةَ ١٧٥ على كلّ قاعدةٍ مُرقّاةٍ سلفاً**.
//
// Schema v177: sale reposts after an authorized edit may legitimately
// produce multiple auto-posted JEs for one invoice reference.
//
// Schema v198: INT-03 — SQLite gets the PostgreSQL `fn_bump_row_version`
// behaviour as triggers on every `_syncHardenedTables` table: AFTER INSERT
// stamps a NULL `last_modified_at`, AFTER UPDATE is the v129 bump. Created in
// onCreate, in this upgrade and on every boot (sqlite_sync_triggers.dart).
// Trigger DDL only — no table/column change, no generated-code change.
//
// Schema v201 (`.agents/qa/schema_201_spec_v2.md`, closed v2): delivery notes and
// per-branch permissions. THREE new Drift tables — delivery_notes (23 columns),
// delivery_note_items (14), user_branch_permissions (13) — and 39 columns added
// to existing tables: sales_invoices +3 (source, sales_order_id,
// original_invoice_id), sales_orders +17, sales_order_items +4, quotations +11,
// quotation_items +3, user_branch_access +1 (role_id) = 3 tables / 89 columns.
// SalesOrders/SalesOrderItems moved to tables/sales_order_tables.dart (file
// size). The five reservation classes (BookingResources, BookingServices,
// Bookings, BookingReminders, TableReservations) are REMOVED from Drift while
// their tables stay physically (deferred drop; marker
// `v201_retired_tables_pending_drop`, deposits inventory
// `v201_legacy_deposits_baseline`, NO DROP / NO deposit copy). v159/v161/v162
// bodies are retired. Raw part (schema_v201.dart): columns via `_dmAddColumns`,
// plain/unique partial indexes after duplicate checks, conditional data fill,
// lan_paired_devices.last_client_schema. Permissions: 13 booking codes deleted
// (role_permissions before permissions); 17 new codes granted ONCE by the diff
// of `v201_known_permission_codes` with no re-grant of operator removals
// (م-17); «مدير مالي» linked to its branches (م-3). Steps in
// migrations/epoch_3_v196_v205.dart, each in its own `_safeMigrate`.
//
// Schema v202 (`.agents/qa/schema_202_design_v9.md`): the single generation
// window. FIFTEEN new Drift tables / 250 columns — wf_definitions (12),
// wf_definition_versions (15), wf_instances (20), wf_tasks (15), wf_events (20),
// wf_delegations (17), wf_notifications (7), wf_stage_members (12),
// treasury_vouchers (35), treasury_voucher_parts (18), cheque_locations (14),
// paper_movements (19), sales_invoice_payment_parts (16), account_access_rules
// (17), cost_center_splits (13) — and 25 columns declared on ten existing
// tables = 275. 23 of the 25 are added by `kV202AddedColumns` (existence
// checked, incl. journal_entry_lines.branch_id that the v92 rebuild may already
// carry); journal_entries.created_by and commercial_papers.drawer_name are
// existing raw columns, declared only. Data fill: click safes get
// click_posting_mode = 'clearing'; manufacturing_orders.overhead_percent_applied
// is derived (completed) or copied from the BOM (open). No raw tables, raw
// indexes or permission codes here; the new tables are not synced yet.
//
// Schema v203: price-list channels, modifier stock, combos, tables and the
// report center. NINE new Drift tables / 132 columns — combo_groups (12),
// combo_items (13), product_channels (10), product_stations (8),
// table_bookings (19), report_views (15), report_user_state (11),
// report_schedules (22), report_runs (22) — and 24 columns
// (`kV203AddedColumns`, existence checked) on nine existing tables = 156;
// plus 3 raw columns on modifier_items (max_quantity, linked_product_id,
// stock_quantity) added by `ensureModifierTables` on both engines. Additive only:
// no data fill, no foreign keys on the added columns, no CHECK, no permission
// codes. sales_invoices.service_amount and table_orders.service_rate are reserved
// (no reader). Natural keys are unique INDEXES because the PostgreSQL parity pass
// creates indexes but not UNIQUE constraints. The new tables are not synced yet;
// the four report tables are local on purpose (never pulled).
//
// Schema v197: printers gain nullable paper_width_mm; SQLite adds it in
// epoch_3_v196_v205.dart, while PostgreSQL's Drift parity pass adds it.
//
// Schema v199: isolated branch-scoped M1 POS holds and audit events; legacy
// `held_orders` remains unchanged and holds do not join general sync or posting.
//
// Schema v200: inventory & warehouses P1 — `warehouse_locations` becomes a
// tree (name, notes, parent_id, location_type); new raw `product_locations`
// (product × warehouse × location, is_primary; synced); Drift columns
// warehouses.code/address/notes, inventory_bonds.from_location_id/
// to_location_id, inventory_bond_items.location_id, products.reorder_point/
// name_en/brand, commercial_papers.branch_id (nullable; backfilled from the
// safe's branch). DDL for both dialects lives in warehouse_locations_schema.dart
// (`ensureInventoryLocationsV200`, also run on every boot for PostgreSQL).
//
// Schema v196: customers are the single reference for reservations —
// table_reservations.party_id (bookings.party_id already existed) + the local
// party_dedup_suspects report; F.1 backfill links/creates customers by phone
// (migrations/epoch_3_v196_v205.dart, reservation_parties_*.dart).
