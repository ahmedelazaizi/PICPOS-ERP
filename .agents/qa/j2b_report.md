# تقرير ج2-ب — ثلاثة بنود محاسبية (م-ح-47 (ب) · م-ح-49 (أ) · م-ح-49 (ب))

الشجرة: `D:\PICPOS-lanes\j2b` (فرع `lane/j2b`، الأساس `2b40effd`). لا commit ولا push. الأسطر أدناه من الشجرة بعد التعديل ما لم يُذكر غير ذلك.

## ملخص الحالة

| البند | الحالة |
|---|---|
| ج2-02 اختبار الذرية الموحَّد + المسارات الصامتة + حذف `AutoPostingService` | منجز، SQLite وPostgreSQL |
| ج2-06 الجرد على المخزن المختار (بلا مخطط) | منجز، SQLite وPostgreSQL |
| ج2-07 معاينة الفروق بالقيمة (الطبقة غير المجمَّدة فقط) | الطبقة غير المجمَّدة منجزة؛ **ربط الشاشة لم يُنفَّذ (مجمَّدة)** — ما يلزم مكتوب أدناه |

الملفات الجديدة في `lib/`: `lib/data/database/inventory_balance_backfill.dart`، `lib/data/database/stock_audit_warehouse.dart`، `lib/data/providers/stock_audit_preview_provider.dart` (الأولان يُصدَّران عبر `sale_cost_resolver.dart` بحيلة التصدير القائمة كي لا ينمو `database.dart`).
المعدَّلة: `inventory_dao.dart` (10+/114−، أصغر من قبل)، `sale_cost_resolver.dart`، `inventory_repository_impl.dart`، `api_data_inventory.dart`، `test/qa_e2e/server_trust_test.dart` (+14 اختبار واحد). المحذوف: `lib/services/auto_posting_service.dart`.
لا Drift ولا مخطط ولا `database.dart` ولا `*.g.dart` ولا `pubspec.*` ولا `packages/**` ولا `server/**` ولا `mobile*/**` ولا شاشات ولا بطاقات ولا `signoffs.json` ولا رمز صلاحية ولا قاعدة عمل جديدة.

---

## (1) ج2-02 / م-ح-47 (ب): اختبار الذرية الموحَّد

### ما وجدتُه (يؤكد/يخالف التحليل) وفرق الأسطر
- يؤكد: `AutoPostingService` بلا مستدعٍ. بحثتُ عن `AutoPostingService` و`auto_posting_service` في كل الشجرة: التعريف نفسه (`lib/services/auto_posting_service.dart:16,19,37,61,86`) + تعليق في `lib/data/database/daos/purchase_void_dao.dart:136` + تعليق في `test/unit/voucher_delete_reversal_a04_test.dart:8` + تعليق في `accounting_autopost_purchase_return_dao.dart:379` + مستندات `.agents/**` و`docs/**` فقط. لا `import` ولا إنشاء ولا اختبار حي ولا `tool/**` ولا `FROZEN_KEEP.txt`. حُذف الملف. (التحليل قال `:36-39`؛ الملف كما وُصف: `debugPrint` عند فشل القيد `:37` ثم تسجيل `failed_autoposts` `:78-86`.)
- يؤكد (مع تحرّك أسطر): البيع والشراء والمصروف والسندات والمرتجع كلها داخل معاملة واحدة والقيد داخلها ولا يُبتلع خطؤه: الشراء `purchase_dao.dart:611` و`:663`، المصروف `operational_expenses_dao.dart:381` (المعاملة) و`:402` (القيد، «EXP-1 يرمي»)، سندا القبض/الصرف `treasury_voucher_dao.dart:258` و`:443` بلا `try/catch` حول القيد؛ `runNonFatal` في `:290` و`:474` يلفّ **إرسال المزامنة فقط** (ليس القيد). طرف افتتاحي: `party_dao.dart:55` و`:321` و`:422` (يرفض عند غياب الربط، URG-1).
- يؤكد جزئياً: الرصيد الافتتاحي للصنف داخل `runNonFatal` كان في الأساس السابق؛ عولج في ج2-أ (`opening_stock_posting.dart`). الأسطر المذكورة في التحليل (`inventory_dao.dart:510-541`) لم تعد قائمة.
- **مسارات صامتة وجدتُها:**
  1. `backfillMissingInventoryBalances` (إقلاع، `lib/main.dart:607`): كانت تُنشئ صف الرصيد وحركة `opening_stock` ثم القيد داخل `try/catch` يطبع فقط ويتخطى عند غياب الحساب (`inventory_dao.dart` الأساس `:1459-1498`) فيبقى رصيد بلا قيد. **عُولجت** (انظر أدناه).
  2. `api_data_inventory.dart:611-614` (`postInventoryBond` على المضيف): عند غياب حساب المخزون أو المقابل `debugPrint` «JE skipped» ويُحفظ سند المخزون والمخزون بلا قيد (بينما المسار المحلي `inventory_service.dart:213,225` يرمي). **عُولج:** صار يرمي `StateError` داخل المعاملة القائمة (`api_data_inventory.dart:612-614`) فيتراجع السند كله.
  3. **لم تُغيَّر ولا خطر:** `deferred_schedule_dao.dart:85` و`fixed_assets_dao_ext.dart:478` و`purchase_void_dao.dart` — الالتقاط خارج معاملة لكل بند (يتراجع القيد والبند معاً ثم يُسجَّل)، فلا أثر جزئي؛ ومسارات `autopost_repair_dao` و`accounting_autopost_delivery_repair_dao` مسارات إصلاح لاحق لا إنشاء مستند.
  4. **موثَّق، غير مُصلَح (قرار ج2-أ):** `strictOpeningPosting:false` للمسار الوارد من الأجهزة العميلة/المزامنة (`api_data_inventory.dart:106`، `api_product_handler.dart:338`) ما زال يتخطى بصمت عند غياب الربط. أبقيتُه كما هو (خارج طلبي، ويكسر دفع الرصيد من جهاز لخادم ناقص الربط).

### (1) السلوك بعد التغيير
- **الاختبار الموحَّد:** `test/scenarios/atomic_scenarios.dart` (سيناريوهات مشتركة) + `test/unit/j2b_02_atomic_unified_test.dart` (SQLite) + `test/integration_pg/j2b_atomic_audit_pg_test.dart` (PostgreSQL). يُحقن الفشل بمشغِّل قاعدة بيانات يرفض أي إدراج في `journal_entries` (SQLite: `RAISE(ABORT)`؛ PG: `plpgsql`) فيُختبر المسار الحي كاملاً بلا أي تعديل عليه. لكل سيناريو: **نجاح شاهد** يثبت أن المسار يكتب قيداً (وإلا الاختبار فارغ)، ثم لقطة، ثم فشل محقون، ثم **مساواة اللقطة**: عدّ 12 جدولاً (`sales_invoices`، `sales_invoice_items`، `purchase_invoices`، `purchase_invoice_items`، `safe_transactions`، `stock_movements`، `inventory_balances`، `journal_entries`، `journal_entry_lines`، `op_expenses`، `parties`، `accounts`) + 4 مجاميع قيمية (أرصدة الخزائن، `current_stock`، أرصدة المخازن، أرصدة الأطراف). السيناريوهات 11: بيع نقدي، بيع آجل، شراء نقدي، شراء آجل، سند قبض، سند صرف، مصروف تشغيلي، مرتجع بفاتورة، مرتجع سريع، رصيد افتتاحي طرف، رصيد افتتاحي صنف.
- **تعبئة الإقلاع** (`inventory_balance_backfill.dart`، والدالة القديمة صارت مفوِّضاً من سطر واحد `inventory_dao.dart:1406`): كل صنف في معاملة مستقلة تضم الرصيد والحركة وقيدهما. غياب حساب المخزون أو «الأرصدة الافتتاحية» أو فشل القيد ⇒ تتراجع معاملة ذلك الصنف كلها (لا رصيد بلا قيد) ويُسجَّل خطأ ظاهر في سجل التشخيص (`DiagnosticLogger.logError('BACKFILL-OPENING', …)` باسم الصنف والسبب) ويكمل الإقلاع بباقي الأصناف. الصنف بقيمة صفرية يُعبَّأ بلا قيد (لا قيمة).
- **قرار الإقلاع:** الإصلاح **لا يكسر الإقلاع** (الاستثناء يُلتقط لكل صنف، و`main.dart:606-613` يلفّ الاستدعاء أصلاً)، فأُصلحت بدل الإبقاء مع التسجيل. الثمن المقبول: صنف قديم بلا صف رصيد وبلا ربط حسابات يبقى بلا صف رصيد (ومبيعاته تُرفض كما قبل الإقلاع) إلى أن تُربط الحسابات، وتُعاد المحاولة تلقائياً في الإقلاع التالي (الدالة idempotent). لم أجد مكاناً إدارياً قائماً لعرض رسالة في الواجهة، فلم أضف رسالة (السجل التشخيصي هو الأثر الظاهر).

### (2) الصلاحيات والقيود
لا رمز صلاحية جديد ولا قاعدة عمل جديدة. بوابة الفترة المقفلة للتعبئة كما كانت (`closedPeriodLabelFor` ⇒ تأجيل).

### (3) الحالات
- الطبيعية: كل المسارات تنجح بقيد واحد على الأقل (النجاح الشاهد).
- الاستثنائية: فشل القيد في كل مسار ⇒ لا أثر؛ تعبئة بلا ربط ⇒ لا شيء؛ تعبئة بفشل قيد ⇒ لا شيء ثم تنجح في المحاولة التالية بعد إزالة السبب (اختبار).
- **حدود الاختبار:** يحقن فشلاً عند كتابة `journal_entries` فقط (لم أحقن فشلاً في خطوة لاحقة أخرى كالخزنة)؛ الإيصال بنقاط الولاء `return_receipt_loyalty.dart` (`runNonFatal` للقراءة فقط) لا يكتب مالياً. السيناريوهات تمرّ على أول فشل قيد، لا على فشل ثانٍ داخل البيع المختلط ولا استبدال المرتجع (`exchange`) — الأخير مغطى باختبار قائم `qa_e2e/accounting_atomicity_test.dart` (يمرّ).

### (4) نتائج الاختبار الفعلية
- `flutter test test/unit/j2b_02_atomic_unified_test.dart`: **11/11** (SQLite).
- `flutter test test/unit/j2b_02b_backfill_atomic_test.dart`: **4/4**.
- PostgreSQL المؤقت (حاوية `picpos-cloud-test-postgres-1` على `127.0.0.1:55432`، قاعدة `picpos_qa_j2b_<طابع>` أُنشئت وحُذفت `WITH (FORCE)` بعد كل تشغيل؛ كلمة المرور قُرئت داخل العملية من `docker-compose.yml` ولم تُطبع ولم تُكتب؛ لم ألمس 5432/5433/55433 ولا `picpos_cloud`): `test/integration_pg/j2b_atomic_audit_pg_test.dart` **24/24** (11 ذرية + 4 تعبئة + 9 جرد) في التشغيل الأخير. **تاريخ التشغيل:** أول تشغيل كامل أعطى 22 نجاحاً و2 فشل (سند القبض والصرف: `SHIFT_REQUIRED_FOR_CASH_REFUND` لأن الخزنة الافتراضية على PG ليست «الرئيسية» المعفاة ووردية البذرة بلا فرع) — عيب في تجهيز الاختبار لا في المنتج؛ أضفتُ تحديث فرع الوردية لفرع الخزنة في `runAtomicScenario`، ثم أعدتُ الاثنين (2/2) ثم كامل الملف (24/24).
- **طفرات (SHA-256، أول 16 خانة؛ الاستعادة مطابقة في كلها):**
  - M1 لفّ قيد المصروف بـ`try/catch` في `operational_expenses_dao.dart`: قبل `1EDCA401E9E5511A`، مطفَّر `0731BBAAC7D19117`، بعد الاستعادة `1EDCA401E9E5511A` ⇒ فشل `مصروف تشغيلي` (`+10 -1`).
  - M2 تخطٍّ صامت عند غياب الحساب في `inventory_balance_backfill.dart`: `212553EB55018509` / `A6CD70A2C7B88507` / `212553EB55018509` ⇒ فشل اختبار الغياب (`+3 -1`).
  - M8 إعادة `debugPrint` بدل الرمي في `api_data_inventory.dart`: `E32D14D1EAC83D6D` / `1DEB36B271C785D8` / `E32D14D1EAC83D6D` ⇒ فشل اختبار السند الجديد (`+28 -1`).
  - لم أُجرِ طفرة على PostgreSQL (SQLite فقط).
- اختبارات قائمة مرتبطة (18 ملفاً: `accounting_atomicity`، `server_trust` بعد إضافة اختبار، `non_fatal_transaction`، `atomicity_gl_entries`، `count_dedup_e2e`، `jard_field_bugs`، `stock_audit_fresh_delta`، `rounding_inventory_stock`، `butchery_costing_phase_c`، `inventory_bond_globalid_roundtrip`، `jard_finalize_client_gate`، `stock_audit_flush_before_finalize`، `opening_stock_gl`، `j2a_01`، `j2a_01b`، `inventory_bond_out_route`، `exp_rest_b13`، `failloud_b7`): **+138** ثم `server_trust_test` وحده بعد إضافة الاختبار **+29** كلها نجاح. `period_close_direct_writers_test` (يشمل التعبئة): 17 نجاح.

### (5) الأثر على بقية النظام
المبيعات والشراء والخزينة: لا تغيير (لم يُمسّ كودها). الإقلاع: صنف قديم بلا ربط لا يُعبَّأ ويُسجَّل (بدل رصيد بلا قيد). مضيف المزامنة: سند مخزون وارد من عميل والحسابات غير مربوطة على الخادم يُرفض الآن (كان يُحفظ بلا قيد) — يُعاد تحميله من الجهاز العميل برسالة الخطأ.

---

## (2) ج2-06 / م-ح-49 (أ): الجرد على المخزن المختار

### ما وجدتُه (يؤكد/يخالف التحليل)
- يؤكد المضمون ويخالف الأسطر: `createStockAudit` في `inventory_dao.dart:1009-1018` (لا `:1027-1036`؛ تلك الأسطر الآن `saveAuditItem`)، لا يكتب `warehouse_id`. الاعتماد `finalizeAudit` (`:1089`) يقرأ `audit.warehouseId` ثم المخزن الافتراضي (`:1097-1105`، لا `:1115-1123`). فالنتيجة الفعلية الافتراضي دائماً — **مؤكَّد**.
- **العمود قائم** (`stock_audits.warehouse_id`، يكتبه فقط `inventory_account_resolver.dart:338` لجلسات «مكتملة» جاهزة التسوية) فلا مخطط ولا حقل بديل ولا مفتاح إعداد.
- وجدتُ خطراً إضافياً: بند الجرد بلا صف رصيد في المخزن المجرود كان يستعمل «لقطة الفرق» المحسوبة من الرصيد العام للصنف (الشاشة المجمَّدة تحفظ `product.currentStock` العام في `expectedQuantity`: `stock_audit_controller.dart:127,139,175`) فيُسوّى مخزن جديد بفرق خاطئ (قد يصير سالباً).

### (1) السلوك بعد التغيير
- `AppDatabase.createStockAuditForWarehouse({warehouseId, userId, notes, enforceScope})` (`stock_audit_warehouse.dart`): تنشئ جلسة مفتوحة تحمل **المخزن المختار** في العمود القائم. ترفض مخزناً غير موجود، وترفض (`StockAuditWarehouseOutOfScope`) مخزناً **خارج نطاق المستخدم** بإعادة استعمال `StockReadGuard.warehouseOutOfScope` (منطق SEC-3/4: `getUserAccessibleBranchIds` + `getWarehouseScopeForUser`؛ والمنطق النقي المقابل `StockReadAccess` في `lib/core/permissions/stock_read_access.dart`). لا تُنشأ جلسة عند الرفض (اختبار).
- `finalizeAudit` يسوّي مخزن الجلسة وحده (كما كان لما له مخزن)؛ وتغيّر شيء واحد: جلسة بمخزن **صريح** بلا صف رصيد ⇒ رصيدها صفر (`stockAuditDelta`، `inventory_dao.dart:1132`)، لا لقطة عامة. الجلسات بلا مخزن (`warehouse_id` NULL) سلوكها كما اليوم حرفياً (اختبار).
- `finalizeStockAuditForUser(auditId, userId:)`: اعتماد بعد التحقق أن مخزن الجلسة ضمن نطاق المستخدم.
- `InventoryRepositoryImpl.createStockAudit(userId:)` (`inventory_repository_impl.dart`، ما تستدعيه الشاشة المجمَّدة) صار يحمل المخزن **الافتراضي** صراحةً في الجلسة الجديدة (دون فحص نطاق، كما كان الحال فعلياً) فلا تُنشأ جلسة جديدة بلا مخزن. لم أغيّر واجهة `InventoryRepository` (≈45 كائن اختبار يطبّقها بـ`implements` وكانت ستنكسر).

### (2) الصلاحيات والقيود
لا رمز صلاحية جديد. الرفض بنطاق المستخدم القائم (فرع/مستودعات مخصَّصة؛ بلا هوية أو بلا بيانات نطاق لا رفض كما في SEC-3). الاعتماد على جهاز عميل/مرآة ممنوع كما كان (`inventory_repository_impl.dart` `finalizeAudit`). **فحص النطاق عند الاعتماد لا يعمل عبر الشاشة الحالية**: المسار المجمَّد يستدعي `finalizeAudit(auditId)` بلا هوية؛ يلزم أن تنادي الشاشة `finalizeStockAuditForUser`.

### (3) الحالات
مخزنان: جرد الثاني بنقص أو فائض لا يغيّر الأول ولا يسجّل حركة جرد عليه؛ المخزن الثالث بلا رصيد؛ مخزن خارج النطاق عند الإنشاء وعند الاعتماد؛ جلسة قديمة بلا مخزن؛ جلسة المستودع الافتراضي. **لم يُختبر:** حركة بيع بين العدّ والاعتماد على جلسة بمخزن صريح (يحمي منها الحساب الطازج القائم، واختبار `stock_audit_fresh_delta_test` القائم يمرّ).

### (4) نتائج الاختبار الفعلية
- `test/unit/j2b_06_stock_audit_warehouse_test.dart`: **9/9** (SQLite)؛ نفس الفحوص على PostgreSQL ضمن الـ24/24 أعلاه.
- **طفرات** (`stock_audit_warehouse.dart`، SHA قبل وبعد الاستعادة `48D7D6AE3B7F0BF0` في كلها):
  - M3 العودة إلى المخزن الافتراضي (عدم كتابة `warehouse_id`): مطفَّر `52FAA06F738141C9` ⇒ **+2 −7** (7 اختبارات فشلت).
  - M4 إلغاء فحص النطاق عند الإنشاء: `6B9879296DBA7DBF` ⇒ +8 −1.
  - M6 لقطة عامة بدل صفر عند غياب الصف: `2E00AE229FDAC1E4` ⇒ +8 −1.
  - M7 إلغاء فحص النطاق عند الاعتماد: `412386F994C3B004` ⇒ +8 −1.

### (5) الأثر
المخزون: جرد مخزن غير افتراضي لم يعد يسوّي الافتراضي (أرصدة وقيمة المخزنين صحيحة). المحاسبة: قيد التسوية (`inventory_audit`) على فروق المخزن المجرود وفرعه فقط. الواجهة الحالية: **تنبيه** — الشاشة المجمَّدة تعرض «المتوقع» بالرصيد العام (`product.currentStock`) لا برصيد المخزن، فالفرق الظاهر فيها قد يختلف عمّا يُسوّى فعلاً حتى تُربط بالمعاينة (ج2-07)؛ التسوية نفسها صحيحة لأنها تُحسب طازجة وقت الاعتماد.

---

## (3) ج2-07 / م-ح-49 (ب): اختيار المخزن ومعاينة الفروق

### ما نُفِّذ (الطبقة غير المجمَّدة)
- `AppDatabase.previewStockAudit(auditId)` ⇒ `StockAuditPreview` (`stock_audit_warehouse.dart`): لكل بند الكمية المعدودة ورصيد المخزن المجرود **لحظة المعاينة** والفرق والتكلفة والقيمة = الفرق × تكلفة الصنف، ومجاميع العجز والفائض والصافي، و`computedAt` (يوضّح أن الفرق يُحسب لحظة الاعتماد). لا تكتب شيئاً (اختبار: الرصيد والحركات بلا تغيير).
- المزوّد `stockAuditPreviewProvider` (`lib/data/providers/stock_audit_preview_provider.dart`، `FutureProvider.autoDispose.family<StockAuditPreview, int>`).
- القيد: قيمة العجز في المعاينة تساوي مدين قيد الاعتماد (اختبار). **حدّ معروف:** الفائض يدخل عند الاعتماد بتكلفة الفائض المحدَّدة وقتها (`surplusUnitCosts`)؛ المعاينة تستعمل تكلفة الصنف الحالية فقط، فقد تختلف قيمة الفائض الفعلية إن حُدّدت تكلفة أخرى.

### ما لم يُنفَّذ (مجمَّد)
`lib/presentation/screens/**` مجمَّد، فلم أعدّل `stock_audit_screen.dart` ولا `stock_audit_controller.dart`. ما يلزم لاحقاً (قرار منفصل بفكّ التجميد):
1. `startNewAudit()` (`stock_audit_controller.dart:77-101`) يعرض اختيار مخزن (القائمة من مخازن نطاق المستخدم) ثم يستدعي `db.createStockAuditForWarehouse(warehouseId:, userId:)` بدل `createStockAudit`؛ ويفشل الحفظ بلا اختيار («لا جلسة بلا مخزن»).
2. قبل `_finalizeAudit` (`stock_audit_screen.dart:399-441`) حوار يقرأ `stockAuditPreviewProvider(auditId)` ويعرض الفرق بالكمية والقيمة والعبارة «الفرق يُحسب لحظة الاعتماد».
3. الاعتماد عبر `finalizeStockAuditForUser(auditId, userId:)`.
4. «المتوقع» المعروض يُقرأ من رصيد المخزن المختار لا `product.currentStock` (`stock_audit_controller.dart:127,139,175`).
اختبار الواجهة المطلوب في ج2-07 («لا جلسة بلا مخزن» على الشاشة) **لم يُكتب** لهذا السبب؛ البديل المنفَّذ اختبار الطبقة (`المستودع يحمل المخزن الافتراضي` + قيمة الفرق = الكمية × التكلفة).

### (4) نتائج الاختبار
`j2b_06…` المذكور أعلاه: ثلاثة اختبارات للمعاينة (القيمة، التطابق مع القيد، حركة بعد العدّ) + طفرة M5 (تكلفة خاطئة في المعاينة: `75435A3CE0CCFD8F` ⇒ +8 −1). PostgreSQL ضمن الـ24.

---

## الفحوص الشاملة (ما شُغّل فعلاً)

| الفحص | النتيجة |
|---|---|
| `flutter test test/structural` (استدعاء واحد) | **+1200 ~7** نجاح (يشمل `file_size_ratchet` و`assistant_kb_anchors`)؛ لم يُرفع سقف: `inventory_dao.dart` صار أصغر |
| `flutter test test/accounting` | **+22** نجاح |
| `dart analyze lib` | 0 أخطاء و0 تحذيرات؛ 4 ملاحظات `info` قديمة ليست في ملفاتي |
| `dart analyze test` | 0 أخطاء؛ تحذيرات/ملاحظات قديمة في ملفات غيري (تحذير `unused_import` في ملفي أُصلح؛ فحص ملفاتي بعد الإصلاح: ملاحظة واحدة في ملف غيري) |
| `dart run tool/gen_assistant_kb.dart --check` | exit 0 (لا حاجة لإعادة التوليد؛ لم أمسّ بطاقة ولا `signoffs.json`) |
| `verify_delivery.ps1 -Base 2b40effd -FrozenFile …` بلا `-Fix` | `FAIL=0 WARN=1` (تحذير: عملية dart قائمة وقت الفحص ليست مني حسب علمي) |
| `git diff --ignore-cr-at-eol --numstat HEAD` | 6 ملفات معدَّلة/محذوفة (40+/337−) + 3 ملفات `lib` جديدة + 7 ملفات اختبار جديدة، ولا غيرها |

## انحرافات وملاحظات صريحة
1. **الاستعدادات (نسخ للقراءة فقط):** نسختُ `sqlite3.dll` من `D:\PICPOS-ERP\build\native_assets\windows\` إلى `build\native_assets\windows\`، ونسختُ `.dart_tool\package_config.json` من `D:\PICPOS-ERP\.dart_tool\` (كما فعل ج2-أ؛ مساراته نسبية). `flutter test` طبع «Got dependencies!» (حلّ ضمني)؛ لا `pub get` يدوي ولا `pubspec.lock` جديد داخل `packages/**`.
2. **اسم قاعدة PG:** `picpos_qa_j2b_<طابع>` (يشترطه `safePgConfig`).
3. **نهايات الأسطر:** حوّلتُ ما لمستُه إلى LF.
4. **تغيير على اختبار قائم:** `test/qa_e2e/server_trust_test.dart` أُضيف إليه اختبار واحد (سند مخزون بلا ربط) لتغطية تعديل `api_data_inventory.dart`؛ لم يُحذف ولا عُدِّل غيره.
5. **لم يُنفَّذ/لم يُتحقق:** شاشة الجرد (مجمَّدة)؛ طفرة على PostgreSQL؛ حقن فشل في خطوة غير القيد؛ فحص النطاق عند الاعتماد عبر الشاشة؛ المسار الوارد `strictOpeningPosting:false` (بقي صامتاً عمداً)؛ لم أشغّل كامل `test/**`.
6. **اختبار الذرية الشامل على تعدد الأجهزة/المزامنة** غير مشمول (الاختبار على مسارات الكتابة المحلية الحية).
