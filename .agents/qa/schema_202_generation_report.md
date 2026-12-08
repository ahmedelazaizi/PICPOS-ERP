# تقرير نافذة توليد 202 (الخطوات 2–6 من v9 §5-ج)

> المنفِّذ: Avalon. التاريخ: 06-12-2026. القاعدة: `42a9ec1d` (`feat/invoice-designer-phase1-20261108`، `schemaVersion = 201`).
> هذا الملف يُحدَّث بعد كل خطوة رئيسية ليستأنف منه تصحيح لاحق. **لا commit ولا push من هذه المهمة.**

## 0) حالة التقدّم (حدِّث هذا الجدول أولاً عند الاستئناف)

| # | الخطوة | الحالة |
|---|---|---|
| 1 | الاختبار أولاً وفشله | **تم** (§1) |
| 2 | أصناف الجداول الـ15 | **تم** (§2) |
| 3 | الأعمدة الـ25 + التسجيل + `schemaVersion`/`kMax`/`columnsAddedAt[202]` | **تم** (§3) |
| 4 | خطوة `if (from < 202)` | **تم** (§4) |
| 5 | `build_runner` | **التشغيل 1 جارٍ** منذ 21:03:27 (§5). **لا تقتله**: التحليل صامت وقد يطول ساعتين |
| 6 | الاختبارات المعروفة + `dart analyze` + التحقق | الاختبارات **عُدِّلت** (§6)، **ولم يُشغَّل شيء بعد التوليد** |

**للمستأنِف إن انقطعت الجلسة أثناء التوليد:**
1. تحقق من آخر سطر في `D:\qa\logs\gen202_build_runner_run1.log`: النجاح = `Built with build_runner/aot in Ns; wrote N outputs`. والعملية `dart run build_runner build` (بدأت 21:03:28) وابنتها `dartaotruntime … build.dart.aot`.
2. إن انتهى بنجاح: `git -c core.autocrlf=false status --short` ثم §7 (التحليل والاختبارات).
3. إن مات قبل النهاية: أعد التشغيل نفسه (§5) دون تعديل أي ملف في `lib/data/database` أثناءه.

## 1) الاختبار أولاً: خرج الفشل الحقيقي

- كُتب `lib/data/database/schema_v202.dart` (ثوابت أولاً: `kV202AddedColumns` 23 مدخلاً بنمط `kV201AddedColumns`، و`kV202DeclaredOnlyColumns` = {`journal_entries.created_by`، `commercial_papers.drawer_name`})، وسطر `part 'schema_v202.dart';` في `database.dart`.
- كُتب `test/structural/schema_v202_columns_guard_test.dart` (11 اختباراً).
- الأمر: `powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target test\structural\schema_v202_columns_guard_test.dart`
- النتيجة قبل أي صنف وقبل build_runner: **`+3 -8`، `exit=1`**، السجل `D:\qa\logs\full_gate_picpos_20261206_205343.log`.
- الناجحة الثلاثة: الأرقام المثبَّتة من نص الوثيقة، و`kV202AddedColumns` = الوثيقة (23)، و«المصرَّحان بلا إضافة يطابقان تعريفهما الخام» (العمودان موجودان خاماً اليوم فعلاً).
- الفاشلة الثمانية للسبب الصحيح (الأصناف والأعمدة غير موجودة بعد)، من الخرج:
  - `journal_entry_lines.branch_id …`: `Expected: not null  Actual: <null>` (`:243`).
  - `أعمدة المزامنة الخمسة على 14 جدولاً …`: `Expected: not null  Actual: <null>  wf_definitions` (`:255`).
  - `قفل مواصفة sales_invoice_payment_parts`: `Actual: <null>  Which: is not Iterable` (`:266`).
  - ومعها: `schemaVersion = … = 202`، وعدّ الجداول الخمسة عشر، والأعمدة الـ25 المصرَّحة، و`columnsAddedAt[202]`، وتطابق الأعمدة المضافة مع Drift.

## 2) الجداول الخمسة عشر: المصدر والترقيع والعدّ

«الخمسة» = `global_id` و`last_modified_at` و`deleted_at` و`origin_client_id` و`row_version` (`v7:69`). بحثتُ باسم كل جدول في `schema_202_design*.md` كلها، وفي `external_review_and_decisions.md` (`MR`) و`w1_gate_analysis.md` و`cost_engine_vs_accountant_questions.md`.

| الجدول (الصنف) | الملف | العدّ | التعريف | الترقيع المطبَّق |
|---|---|---|---|---|
| `wf_definitions` (`WfDefinitions`) | `workflow_tables.dart` | 12 = 7+5 | `schema_202_design.md:323-334` | لا شيء (v2..v9 «بلا تغيير») |
| `wf_definition_versions` (`WfDefinitionVersions`) | كذلك | 15 = 10+5 | `schema_202_design.md:338-352` | لا شيء |
| `wf_instances` (`WfInstances`) | كذلك | 20 = 15+5 | `schema_202_design.md:356-375` | **v2:173-178**: سقط `document_hash`، وأُضيف `round_no` (`INTEGER NOT NULL DEFAULT 1`) |
| `wf_tasks` (`WfTasks`) | كذلك | 15 = 10+5 | **v2:180-183** (يحل محل تعريف v1 ذي الـ19) | `assignee_user_id` NOT NULL؛ سقطت `assignee_role_id` و`due_at` و`reminded_at` و`escalated_at`؛ الفهارس الثلاثة من v2 |
| `wf_events` (`WfEvents`) | كذلك | 20 = 15+5 | `schema_202_design.md:404-422` | **v2:185**: +`round_no` |
| `wf_delegations` (`WfDelegations`) | كذلك | 17 = 12+5 | `schema_202_design.md:428-444` | لا شيء. CHECK `ends_at > starts_at` |
| `wf_notifications` (`WfNotifications`) | كذلك | 7 | `schema_202_design.md:446-456` | لا شيء. **بلا أعمدة مزامنة** (مضيف فقط) |
| `wf_stage_members` (`WfStageMembers`) | كذلك | 12 = 7+5 | `schema_202_design_v2.md:190-201` | لا شيء |
| `treasury_vouchers` (`TreasuryVouchers`) | `treasury_voucher_tables.dart` | 35 = 30+5 | `schema_202_design_v6.md:192-220` | لا شيء (`v7:76` «بلا تغيير») |
| `treasury_voucher_parts` (`TreasuryVoucherParts`) | كذلك | 18 = 13+5 | `v6:224-239` | **v7:459-461**: +`settles_row_global_id` |
| `cheque_locations` (`ChequeLocations`) | `cheque_paper_tables.dart` | 14 = 9+5 | `schema_202_design_v3.md:150-165` | **v4:330,358-362**: `bank_safe_id` صار **`bank_account_id`** بمفتاح خارجي إلى `accounts` |
| `paper_movements` (`PaperMovements`) | كذلك | 19 = 14+5 | `v3:188-208` | لا شيء (v4:92، v5:103: القيم الجديدة نصوص في `movement_kind`) |
| `sales_invoice_payment_parts` (`SalesInvoicePaymentParts`) | `payment_access_tables.dart` | 16 = 11+5 | `v3:361-375` | **v4:162-171**: `safe_id` nullable، +`account_id` (FK)، `method` بلا CHECK، `safe_transaction_global_id` صار `treasury_row_global_id`، +`refund_of_part_id`، وسقط الفهرس الفريد؛ **v7:579**: +`payment_attempt_global_id` |
| `account_access_rules` (`AccountAccessRules`) | كذلك | 17 = 12+5 | `v6:303-314` | **v7:435-438**: +`safe_id`، و`account_id` صار nullable، وCHECK «بالضبط واحد» |
| `cost_center_splits` (`CostCenterSplits`) | كذلك | 13 = 8+5 | `v6:344-355` | لا شيء |

**المجموع: 118 + 35 + 18 + 14 + 19 + 16 + 17 + 13 = 250.** كل عدّ طابق وثائقه؛ **لا جدول اختلف عدّه**.

**القيود في الأصناف (`customConstraints`):**
- `wf_delegations`: `CHECK (ends_at > starts_at)`.
- `treasury_voucher_parts`: «بالضبط واحد من `safe_id`/`account_id`/`paper_id`» (`v6:232`) بصيغة `CASE … + CASE … + CASE … = 1` (محمولة على المحرّكين).
- `cheque_locations`: `CHECK (kind IN ('cheque_box', 'collection'))` (`v3:158`).
- `paper_movements`: `CHECK (amount > 0)` (`v3:202`).
- `sales_invoice_payment_parts`: `CHECK ((safe_id IS NULL) <> (account_id IS NULL))` و`CHECK (amount > 0)` فقط (v9 §4-د).
- `account_access_rules`: `CHECK ((account_id IS NULL) <> (safe_id IS NULL))` (`v7:438`).

**الفهارس:** صرّحتُ بـ`@TableIndex` **حيث تقوله الوثيقة حرفياً فقط** (ستة): `idx_wfi_doc`، `idx_wfi_status` (`schema_202_design.md:378`)، `idx_wft_instance`، `idx_wft_user`، `idx_wft_delegate` (`v2:183`)، `idx_wfsm_user` (`v2:203`). وكل فهرس آخر في الوثائق (فريد جزئي أو «خام» أو غير موسوم: `ux_wf_*`، `ux_wfi_doc`، `ux_wfe_idem`، `ux_wfn`، `ux_wfsm`، `ux_tv_number`، `idx_tvp_paper`، `idx_tvp_settles`، `ux_cl_account`، `ux_pm_seq`، `idx_sipp_invoice_method`، `idx_sipp_refund_of`، `ux_aar`، `ux_aar_safe`، `idx_ccs_doc`) **لم يُنشأ**: v8 §5-أ يقول «لا فهارس خام في هذه الخطوة: تأتي مع موجاتها»، وإضافته خاماً لاحقاً لا تحتاج توليداً.

### 2-أ ما لم تحدده الوثائق نصاً، وما بنيتُ عليه (للمراجعة، لا يغيّر العدّ)

| الموضع | ما في الوثيقة | ما كتبتُ | القاعدة |
|---|---|---|---|
| `treasury_vouchers` الأعمدة 21-23 و25-29 (`currency_id`، `exchange_rate`، `foreign_amount`، `posted_at`، `posted_by`، `cancelled_at`، `cancelled_by`، `cancel_reason`) | «nullable» بلا نوع Drift (`v6:216-219`) | `integer`/`real`/`real`/`dateTime`/`integer`/`dateTime`/`integer`/`text`، كلها nullable، **بلا FK** | النوع من الاسم ومن `safe_transactions` القائم؛ والـFK يُكتب **حيث تذكره الوثيقة فقط** (F3: «ما عدا ذلك مرجع منطقي») |
| `treasury_vouchers.employee_id` و`reference_id` و`book_id` و`book_number` | `integer().nullable()()` | كما هي، بلا FK | نص الوثيقة |
| `treasury_vouchers.branch_id` | `.references(Branches, #id)` (`v6:205`) | **بـFK** | نص الوثيقة (وإن كان `branches` مقصوصاً في F3) |
| `account_access_rules.created_by` | «FK users» بلا قابلية فراغ (`v6:313`) | `integer().nullable().references(Users, #id)` | كنظيره في `treasury_vouchers` من الوثيقة نفسها |
| `cost_center_splits` (الأنواع) | أسماء ومعانٍ، و`percent real().nullable()` و`amount real()` (`v6:348-355`) | `doc_type text`، `doc_global_id text`، `line_ref text nullable`، `cost_center_id integer FK cost_centers` NOT NULL، `created_at` افتراضي الآن | النوع من المعنى («`global_id` المستند»، «FK») |
| `stock_movements` ×3 | **أسماء فقط** (`cost_engine_vs_accountant_questions.md:406`: «ثلاثة أعمدة اختيارية القيمة») | `effective_at dateTime nullable`، والآخران `text nullable` | النوع من اللاحقة (`_at`، `_global_id`) |
| `journal_entries.voucher_number` | `text().nullable().withLength(max: 50)` (`v6:254`) | كما هي | نص |
| `commercial_papers.drawer_name` | `text().nullable().withLength(max: 150)` (`v6:540`، كُتب قبل اكتشاف أنه خام) | **`text().nullable()()` بلا `withLength`** | التكليف: «مطابقة تماماً لتعريفه الخام القائم» (`TEXT` بلا قيد، `cheque_drawer_schema.dart:22`). `withLength` فحص Dart لا SQL، فكان سيرفض نصاً طوله >150 يقبله المسار الخام اليوم |
| `journal_entries.created_by` | `integer().nullable().references(Users, #id)` (`v6:255`) | كما هي | يطابق الخام على SQLite (`INTEGER REFERENCES users(id)`، `database_startup.dart:227`)؛ وعلى PG الخام `INTEGER` بلا FK (`database_pg_sync_infra.dart:335`)، ومنشئ PG من الأصناف لا يصدر FK أصلاً، فالتطابق قائم |

**إن رأى القائد غير ذلك في أيٍّ من هذه**، فالتعديل قبل الالتزام يكلّف دورة build_runner ثانية (≈ساعتان).

## 3) الأعمدة الـ25 والتسجيل

- الأعمدة على الأصناف العشرة (كلها قابلة للفراغ إلا `attachments.version_no`):
  - `Attachments` +8 (`schema_202_design.md:720-727`): `versionNo integer default 1`، `supersedesGlobalId text?`، `lockedAt dateTime?`، `stageKey text?`، `scanStatus text?`، `scannedAt dateTime?`، `deletedBy integer?` بلا FK، `deleteReason text?`.
  - `CommercialPapers` +4: `currentLocationId`/`currentAccountId` `integer?` بلا FK، `locationSince dateTime?` (`v3:218-220`)، و`drawerName text?` (مصرَّح فقط).
  - `Users` +1 `refundLimit real?` (`v4:544`). `JournalEntries` +2 `voucherNumber`، `createdBy` (مصرَّح فقط). `JournalEntryLines` +1 `branchId integer?` بلا FK.
  - `StockMovements` +3. `ManufacturingOrders` +1 `overheadPercentApplied real?` (`v7:276`). `PurchaseInvoices` +1 `supplierRefOverrideReason text? max 500` (`v7:384`). `Safes` +2 `settlementAccountId integer? FK accounts`، `clickPostingMode text?` (`v7:425-426`). `Products` +2 `unitWeight`/`unitVolume real?` (`final_alignment_part1.md:196`).
- **`unit_weight`/`unit_volume`:** `git grep -n -E "unit_weight|unitWeight|unit_volume|unitVolume" -- lib test` لا يجد إلا متغيراً محلياً `unitWeight` في `label_scale_service.dart:898,908` (نص `Kg`/`PCS`، لا علاقة له بالعمود). لا تعارض.
- `@DriftDatabase`: +15 صنفاً (الآباء قبل الأبناء) و+4 `part` للجداول و`part 'schema_v202.dart'`.
- `schemaVersion` = **202** (`database.dart`)، و`kMaxSupportedSchemaVersion` = **202** مع تصحيح تعليقه (D-pre-gen-3: يحيل الآن إلى `test/integration/backup_restore_drill_real_test.dart` و`pre_gen_schema_baseline_test`).
- `columnsAddedAt[202]` في `client_schema_gate.dart`: 23 عموداً على 10 جداول، حرفياً كنمط 201 (الملف لا يستورد `kV201AddedColumns`؛ المطابقة يحرسها الاختبار).
- فقرة v202 في `database_schema_history.dart`.

## 4) خطوة الترحيل

`epoch_3_v196_v205.dart`، بعد كتلة 201:

```dart
if (from < 202) {
  await _safeMigrate('v202 new tables', () => createV202Tables(m));
  await _safeMigrate('v202 added columns', addV202Columns);
  await _safeMigrate('v202 data fill', fillV202Data);
}
```

والدوال في `schema_v202.dart` (`extension SchemaV202`):
- **`createV202Tables`**: `m.createTable` لكل جدول (drift يصدر `CREATE TABLE IF NOT EXISTS`) بغلاف يتسامح مع `isIdempotentMigrationError`، ثم `m.createIndex` للفهارس الستة بالغلاف نفسه.
- **`addV202Columns`**: `_dmAddColumns` لكل جدول من `kV202AddedColumns` (فحص `PRAGMA table_info` ثم `ALTER`). **لا شيء لـ`created_by` ولا `drawer_name`.** على PG ترجع فوراً (انظر أدناه).
- **`fillV202Data`** (كله `WHERE … IS NULL`):
  - `UPDATE safes SET click_posting_mode = 'clearing' WHERE safe_type = 'click' AND click_posting_mode IS NULL`. و`settlement_account_id` يبقى NULL.
  - الأمر **المكتمل** (`v7:289`): `100 × مبلغ صف التحميل ÷ (total_cost − additional_costs)`؛ بلا صف = 0؛ ومقام صفر = NULL (ويُسجَّل العدد في `DiagnosticLogger` بوسم `SCHEMA-V202`).
  - الأمر **المفتوح** (`v7:290`، أي `status NOT IN ('completed','cancelled')`): `bill_of_materials.overhead_percent` الحالية. والملغى يبقى NULL.
  - **اجتهاد يُذكر:** صف التحميل يُعرَّف بـ`order_id = الأمر AND global_id LIKE 'mfg-overhead-order-%' AND deleted_at IS NULL` لا بمطابقة `'mfg-overhead-order-' || id` حرفياً. السبب: على مرآة عميل يختلف `id` المحلي للأمر عن الرقم المضمَّن في المعرّف الذي ولّده المضيف، فالمطابقة الحرفية تخطئ الصف هناك. على المضيف النتيجتان متطابقتان.
- **`ensureSchemaV202(details)`** تُستدعى من `beforeOpen` في `database.dart` **بعد `runBeforeOpen`** (أي بعد مطابقة PG)، ولا سطر في `database_startup.dart`:
  - SQLite: `addV202Columns` شفاءً ذاتياً كل إقلاع (كنمط `ensureSchemaV201`).
  - PG: `fillV202Data` **في إقلاع الترقية وحده** (`details.versionBefore < 202`). تحققتُ من `drift-2.32.1/lib/src/runtime/executor/helpers/engines.dart:497-527`: الإصدار يُختم **بعد** `beforeOpen`، فإن انقطع الإقلاع أُعيد الملء.
  - كل مجموعة في `try` لا يوقف الإقلاع (`_v202Guard`).

**لماذا الملء مرة واحدة لا كل إقلاع (خلافاً لملء 201):** `v7:431-432` يفرّق بين «صناديق كليك **القائمة** تأخذ `clearing`» و«**الجديدة** تأخذ `direct` في الكود». ملء كل إقلاع كان سيحوّل أي صندوق كليك يُنشأ قبل موجة كليك (وقيمته NULL) إلى `clearing` في الإقلاع التالي، وكذلك صندوق التنصيبة الجديدة. فأبقيتُ NULL «لم يُضبط بعد» قراراً لموجة كليك. **وهذا اجتهاد يُراجَع**: البديل سطر واحد.

### 4-أ كيف تصل الجداول والأعمدة إلى PostgreSQL (ما وجدتُ، وما عدّلتُ)

- **مولَّد من أصناف Drift، لا يدوي.** مساران:
  1. التنصيبة الجديدة: `_createAllForPostgres` (`database_pg_create.dart:82-86`) يمرّ على `allSchemaEntities`.
  2. كل إقلاع: `_ensurePostgresSchemaParity` (`database_pg_parity.dart:198-454`) يقارن `allSchemaEntities` بـ`information_schema`: جدول غائب ⇒ `CREATE TABLE IF NOT EXISTS` (`_buildPgCreateTableSql`)؛ عمود غائب ⇒ `ALTER TABLE … ADD COLUMN IF NOT EXISTS` بنوع Drift (`_buildPgColumnDef`)؛ فهرس غائب ⇒ `CREATE INDEX`.
- **فلم أعدّل `database_pg_parity.dart` ولا `rawSqlManagedTables`.** الجداول الخمسة عشر كيانات Drift فتدخل `driftTableNames` تلقائياً، و`rawSqlManagedTables` للجداول الخام وحدها (ولا جدول خام في النافذة). و`onUpgrade` متجاوَز على PG (`database.dart`)، فخطوة 202 لا تُنفَّذ هناك، والملء يأتي من `ensureSchemaV202`.
- **ولماذا لا `_dmAddColumns` على PG:** قطعة `kV202AddedColumns` تقول `locked_at INTEGER`، ونوع Drift `dateTime` على PG هو `BIGINT`. فلو أُضيف العمود بالقطعة قبل المطابقة لصار `INTEGER` (تحذير `PG-PARITY-DRIFT` وحدّ 2038). المطابقة تضيفه `BIGINT` بـ`ADD COLUMN IF NOT EXISTS`، وهو الشرط المطلوب لـ`journal_entry_lines.branch_id`.
- **حدود قائمة لا جديدة (للعلم):** منشئ PG من الأصناف **لا يصدر قيود CHECK ولا مفاتيح خارجية ولا UNIQUE للأعمدة** (`_buildPgCreateTableSql` يكتب الاسم والنوع وNOT NULL والافتراضي والمفتاح الأساسي فقط). فقيود الجداول الجديدة الستة (ومنها CHECK أجزاء الدفع) **غير مفروضة على PG**، كحال `delivery_notes` اليوم. المقارنة بين المحرّكين على 25 جدولاً (v9 ج-3) ستطابق في الأسماء والأنواع وقابلية الفراغ والافتراضي، وتختلف في القيود. **لم أتحقق بالتشغيل**: PG يشغّله القائد.

## 5) build_runner

- الأمر (من `D:\PICPOS-ERP`): `powershell -NoProfile -File D:\qa\tools\flutter_serial.ps1 dart run build_runner build --delete-conflicting-outputs`، والسجل `D:\qa\logs\gen202_build_runner_run1.log`.
- **قبله:** `dart analyze lib/data/database lib/services/api/client_schema_gate.dart` (155 ث): **21 خطأ كلها `undefined_identifier` في `schema_v202.dart:62-86`** (أسماء الجداول الخمسة عشر والفهارس الستة التي يولّدها drift)، ولا خطأ آخر.
- **قبله:** `database.g.dart` في نسخة العمل 8,996,730 بايت و`CR=0` (LF)، والكائن `c6c871e3…`، والنسخة في `D:\qa\backups\gen202_pre\` موجودة.

| التشغيل | البدء | المدة | النتيجة |
|---|---|---|---|
| 1 | 21:03:27 | **جارٍ** (عند 21:55: 52 دقيقة، وCPU ≈3486 ث، والذاكرة ≈1.1GB) | لم ينتهِ. آخر سطر في السجل: `24s drift_dev on 1288 inputs: 6 skipped, 15 same; spent 20s analyzing…` ثم صمت التحليل |

- **مرجع المدة:** توليد 201 استغرق `7416s` منها `7378s` تحليلاً صامتاً (`D:\qa\logs\build_runner_p1_final_20261124_212730.log`؛ `schema_201_p1_report.md:9`)، فالمتوقع انتهاء هذا التشغيل نحو 23:05–23:15.
- **للعلم:** أثناء التوليد ظهرت عمليتا `flutter test --no-pub --conc…` (21:33 و21:42) **ليستا من هذه المهمة** (لم أبدأهما ولم ألمسهما). تنافسان على المعالج، ولا تكتبان في الشجرة بحسب ما رأيت.

## 6) الاختبارات المعدَّلة عمداً (سطر لكل تغيير؛ لا تأكيد أُضعف)

| الملف | التغيير | السبب |
|---|---|---|
| `test/integration/schema_v201_migration_test.dart:126-132` | `schemaVersion`/`kMax`/`user_version` من 201 إلى **202**، وعنوان الاختبار | v9 فحص 22 |
| `test/integration/schema_v201_migration_test.dart:372` | `user_version` بعد ترقية ملف v200 من 201 إلى **202** | الملف يُرقّى الآن حتى 202 |
| `test/integration/schema_v201_real_encrypted_test.dart:96` | كذلك (201 ← **202**) | كذلك (لم يذكره v9؛ وجدتُه بالبحث) |
| `test/security/client_schema_handshake_test.dart:112` | `columnsAddedAt.keys` من `[201]` إلى **`[201, 202]`** | v9 فحص 22 |
| `test/structural/pre_gen_schema_baseline_test.dart:14-19` | الثوابت: 165 ← **180**، 201 ← **202**، {201} ← **{201, 202}**؛ و`minSupported` 195 بلا تغيير | v9 §4-ج ج-2 |
| `tool/data/raw_columns_expected.txt` | حُذفت 3 سطور: `raw-to-drift-202` ×2 و`drift-202` ×1، وحل محلها تعليق | v9 §4-ج ج-2 |
| `test/structural/sync_coverage_guard_test.dart` (`_unsyncedBaseline`) | +15 اسم صنف بتعليق «202، موجة المزامنة لاحقاً» | الحارس يفرض قراراً مكتوباً لكل جدول غير مزامَن |
| `test/security/older_client_201_voucher_header_compat_test.dart` (`simulate202Voucher`) | كانت تنشئ `treasury_vouchers`/`treasury_voucher_parts` **خاماً بشكل مبسَّط** (`total_amount`، `part_no`). الجدولان صارا صنفَي Drift، فـ`CREATE TABLE IF NOT EXISTS` لا يفعل شيئاً والإدراج يفشل. تكتب الآن في الجدولين الحقيقيين بأعمدتهما (`amount`، `voucher_date`، `category`، `side`، `sort_order`). **التأكيدات لم تُمَسّ** | لم يذكره v9؛ وجدتُه بالبحث |
| `test/widget/picpos_attachments_panel_test.dart:39` | `versionNo: 1` في منشئ `AttachmentData` | `attachments.version_no` NOT NULL فيصير حقلاً إلزامياً في صنف البيانات المولَّد |

**اختبارات جديدة:**
- `test/structural/schema_v202_columns_guard_test.dart` (11 اختباراً، §1).
- `test/integration/schema_v202_migration_test.dart` (اختباران): يبني ملفاً بالكود الحالي، ينزع منه 202 (15 جدولاً و23 عموداً بإعادة البناء)، يختمه 201، ثم يرقّيه: الجداول والأعمدة والفهارس، و`created_by`/`drawer_name` مرة واحدة وبقيمتيهما، و`branch_id` NULL على الأسطر القائمة، وملء `clearing` وحالات `overhead_percent_applied` الخمس، وإعادة الخطوة مرتين بلا تغيير ولا دهس لقيمة ضبطها المشغّل، و`integrity_check`/`foreign_key_check`.

**لم تُعدَّل وتبقى كما هي:** `pre_gen_permission_codes_freeze_test.dart`، و`perm_registry_*`، و`lib/core/permissions/**`، و`packages/**`، و`lib/presentation/**`، و`accounting_dao_writes.dart`، و`financial_utils.dart`، و`database_startup.dart`، و`file_size_baseline.txt`.

## 7) ما بقي (بالترتيب) بعد انتهاء build_runner

1. `git -c core.autocrlf=false status --short`: المتوقع من المولَّد `database.g.dart` وحده. أي `*.g.dart` آخر يُكتب هنا ولا يُتصرَّف فيه.
2. قياس `database.g.dart` (بايت وأسطر و`CR`) مقابل 8,996,730 / 261,847.
3. `dart analyze lib` و`dart analyze test` (0 أخطاء). المتوقع أن يكشف التحليل أي منشئ صنف بيانات آخر يحتاج `versionNo`.
4. `run_full_gate.ps1 -Target` لكلٍّ من: `test\structural` كاملاً، والاختبارين الجديدين، والملفات المعدَّلة في §6، وكل ملف يذكر `schemaVersion`/`kMaxSupportedSchemaVersion`/`columnsAddedAt`/`schema_v201`/`epoch_3_v196_v205`/`database_pg_parity`/`client_schema`.
5. `verify_delivery.ps1 -Fix` ثم دونه.

## 8) مواضع الحراسة العامة («كل جدول إمّا مزامَن أو مستثنى»)

| الحارس | ما يفرضه | ما فعلتُ |
|---|---|---|
| `test/structural/sync_coverage_guard_test.dart` | كل صنف جدول إمّا في سطح المزامنة أو في `_unsyncedBaseline` بسببه | +15 اسماً (§6) |
| **`test/core/permissions/web_table_policy_test.dart`** | كل جدول في `allTables` مصنَّف في `lib/core/permissions/web_table_policy.dart` | **لم أفعل شيئاً: الملف داخل `lib/core/permissions/**` الممنوع.** سيبقى الاختبار «كلُّ جدولٍ … له تصنيف» **أحمر** حتى تُضاف 15 سطراً (توصيتي `_no` لكلها). السؤال مكتوب في `D:\qa\coord\inbox\leader.md` |
| `test/structural/pg_sync_hardened_tables_guard_test.dart` | كل جدول في `pullTables` مصلَّب، والعكس | لا شيء: الجداول الجديدة ليست في `pullTables` ولا في `_kSyncHardenedTables` (موجة المزامنة) |
| `test/structural/alter_table_sync_columns_guard_test.dart` | إعادة بناء الجداول المزامَنة تصرّح أعمدة المزامنة | لا شيء: لا `TableMigration` على أي من الجداول العشرة (`git grep` = فارغ)، وخطوة 202 `ADD COLUMN` فقط |
| `test/structural/retired_sync_tables_guard_test.dart` / `rawSqlManagedTables` | الجداول المتقاعدة والخام | لا شيء (لا جدول خام ولا متقاعد في النافذة) |
| `api_sync_pull_tables.dart`، `delta_pull_service.dart`، `id_namespace_service.dart`، `database_sync_hardened_tables.dart` | قوائم المزامنة | **لم تُمَسّ عمداً**: الجداول غير مزامَنة الآن |

## 9) أحجام الملفات (LF) وسقوفها

قياس عند نهاية الخطوة 4 (قبل التوليد). السقف 30,000 لغير المسجَّل في `file_size_baseline.txt`؛ **لم يُرفع أي سقف**.

| الملف | قبل | بعد | السقف |
|---|---|---|---|
| `lib/data/database/database.dart` | 35,563 | 36,236 | 40,457 |
| `lib/data/database/tables/sales_purchase_tables.dart` | 46,755 | 46,955 | 49,450 |
| `lib/data/database/database_startup.dart` | 90,115 | **90,115 (لم يُمَسّ)** | 90,430 |
| `lib/data/database/schema_v202.dart` | — | 8,621 | 30,000 |
| `lib/data/database/schema_version_limit.dart` | 436 | 571 | 30,000 |
| `lib/data/database/database_schema_history.dart` | 8,842 | 9,912 | 30,000 |
| `lib/data/database/migrations/epoch_3_v196_v205.dart` | 3,715 | 4,402 | 30,000 |
| `lib/services/api/client_schema_gate.dart` | 3,796 | 5,169 | 30,000 |
| `tables/workflow_tables.dart` | — | 12,340 | 30,000 |
| `tables/treasury_voucher_tables.dart` | — | 6,039 | 30,000 |
| `tables/cheque_paper_tables.dart` | — | 4,628 | 30,000 |
| `tables/payment_access_tables.dart` | — | 6,567 | 30,000 |
| `tables/accounting_tables.dart` | 13,565 | 14,160 | 30,000 |
| `tables/attachment_tables.dart` | 5,700 | 6,464 | 30,000 |
| `tables/auth_tables.dart` | 10,563 | 10,715 | 30,000 |
| `tables/commercial_finance_tables.dart` | 11,359 | 12,066 | 30,000 |
| `tables/inventory_tables.dart` | 15,756 | 16,060 | 30,000 |
| `tables/manufacturing_assets_tables.dart` | 14,790 | 14,964 | 30,000 |
| `tables/product_tables.dart` | 14,825 | 15,028 | 30,000 |
| `tables/treasury_settings_tables.dart` | 10,580 | 10,900 | 30,000 |

## 10) ما لم يتحقق (حتى هذه اللحظة)

- **كل ما بعد التوليد**: لم يُشغَّل `dart analyze` الكامل ولا أي اختبار على الكود المولَّد. الاختباران الجديدان واختبارات §6 **غير مشغَّلة بعد**.
- **PostgreSQL**: لا شيء شُغِّل (ممنوع عليّ). إنشاء الجداول الخمسة عشر والأعمدة الـ23 عبر المطابقة، وملء PG في إقلاع الترقية، **مقروءان لا مجرَّبان**.
- **`test/` كاملاً وe2e**: للقائد.
- **الأثر على سلاسل JSON**: أصناف البيانات العشرة تكسب حقولاً جديدة في `toJson`. أي اختبار يثبّت مجموعة مفاتيح حرفية لصفّ منتج أو قيد أو خزنة قد يحمرّ في البوابة الكاملة؛ لم أبحث عنها كلها.

## 11) تحديث القائد (22:55): التشغيل 1 مات
- العامل أُوقف بمهلة الساعتين (~22:48) وماتت معه عملية build_runner التي بدأت 21:03 (قبل نهايتها المتوقعة ~23:05-23:15). database.g.dart لم يتغيّر (8,996,730 بايت، الكائن c6c871e3). **التشغيل 2** يديره القائد مباشرة بلا مهلة؛ سجله D:\qa\logs\gen202_build_runner_run2.log.


## 12) نتيجة التشغيل 2 (القائد، 01:44)
- **نجح**: `Built with build_runner/aot in 10389s; wrote 211 outputs`، exit 0. `database.g.dart` = 10,038,754 بايت، CR=0، 291,868 سطراً (كان 8,996,730 / 261,847). 180 صنف جدول مولَّد. الملف المولَّد الوحيد المتغيّر.
- `dart analyze lib` و`dart analyze test`: 0 أخطاء. أُضيف 15 سطراً (_no) إلى `lib/core/permissions/web_table_policy.dart` (قرار القائد، توصية العامل).
- اختبارات: web_table_policy (9)، schema_v202_columns_guard (11)، schema_v202_migration (2)، schema_v201_migration (10)، schema_v201_real_encrypted (1)، client_schema_handshake (8)، older_client_201_voucher_header_compat (9)، pre_gen_schema_baseline (7)، pre_gen_raw_columns_guard (8)، pre_gen_permission_codes_freeze (6)، sync_coverage_guard (7)، picpos_attachments_panel (10): كلها exit 0.

