# تقرير فجوات الأتمتة وخطة سدّها — PicPos ERP

> الأساس: [scenario_catalog.md](<scenario_catalog.md>) عند `HEAD = da347c86`. وحدة التقدير: **جلسة عمل ≈ ساعتان** للمطوّر الرئيسي (بمساره المدعوم بالذكاء الاصطناعي)، تشمل كتابة الاختبار وتشغيله وتسجيل ما يكشفه من عيوب — **لا تشمل إصلاح العيوب** (يُقدَّر في المرحلة 4 بالصيغة في الخطة).

## 1. الصورة العامة

| المقياس | القيمة |
|---|---|
| سيناريوهات الأقسام في الكتالوج | 300 (منها 120 P0) |
| بلا أي اختبار آلي (GAP كلياً) | 97، منها 14 P0 |
| «جزئي» (يغطي وضعاً واحداً أو نصف السلسلة) | معظم الباقي — غالباً S فقط دون H+C والهاتف |
| السلسلة الرئيسية MST-000 | **غير مؤتمتة كسلسلة** |
| سيناريوهات التكامل INT-001..015 | 2 GAP كلياً، 13 جزئياً |
| اختبارات تقرأ نص الكود (بنيوية) | 240 ملفاً؛ 779 حالة في `test/structural` و`test/static` — لا تُحتسب تغطية سلوكية |
| اختبارات تمر بمسار البيع الحي (`SalesTransactionOrchestrator`/`ScenarioWorld`) | 80 ملفاً |
| بوابة التغطية في CI | ≥ 18% (`.github/workflows/ci.yml`، مهمة `coverage_gate`) |

## 2. الفجوات مرتبة بالأولوية

### 2.1 P0 بلا اختبار (يُسد أولاً)

| السيناريو | الاختبار الناقص |
|---|---|
| MST-000 (17 خطوة) | سلسلة واحدة: صنف ← مستودع ← رصيد ← مستخدم كاشير ← وردية ← بيع ← آجل ← مرتجع جزئي/كامل ← استبدال ← ممنوعات ← إغلاق ← تقارير ← أستاذ ← تدقيق؛ ثم H+C ثم هاتف |
| INT-001 | السلسلة بضريبة 14% مع مطابقة تقرير الضرائب برصيد `2121` |
| QUO-001 | رقم عرض السعر واحد في الرسالة والقائمة والطباعة والسجل |
| QUO-005 | تحويل عرض والخادم متوقف — لا حالة نصفية |
| PUR-004 | شراء بضريبة مدخلات ← `1141` ← تقرير الضرائب |
| PTY-003 | تجاوز حد الائتمان من POS بدفع جزئي |
| PTY-006 | تجاوز الحد من كاشير الهاتف والكاش فان (أونلاين/أوفلاين) |
| PRD-004 | تغيير السعر ينعكس فوراً على POS (S) وبعد المزامنة (C) |
| TRS-004 | سند صرف لمصروف يظهر في المصروفات، ولمورد لا يظهر |
| SHF-006 | ورديتان متعارضتان |
| RPT-003/004/005 | تقرير المخزون = `1136`؛ تقرير الورديات = ملخص الإغلاق؛ تقرير الضرائب = الأستاذ |
| SEC-004 | نداء API مباشر لكل كود من الـ36 «واجهة فقط» يجب أن يُرفض |
| TRF-009، PRN-004 | يدويان (تجربة استخدام / طابعة فعلية) — قائمة تحقق موقعة لا اختبار آلي |

### 2.2 P0 «جزئي» يحتاج إكمال الأوضاع
`SAL-006` (سياسة السالب على مسار الخادم)، `SAL-014` (حارس خادم للصلاحيات)، `SAL-016` (نقر مزدوج على الواجهة)، `QUO-002/003/004`، `RET-004` (سقف تراكمي للمبيعات)، `RET-006`، `RET-011`، `PRR-006`، `PTY-001/002`، `INV-003/004`، `TRF-001/004/007`، `TRS-003/008`، `SHF-005`، `ACC-002/003`، `RPT-001`، `SEC-002/005`، `SYN-001/004`، `MOB-002..005`، `INS-001/003`، وكل INT من فئة P0 في H+C.

### 2.3 P1/P2 (بعد P0)
الولاء كاملاً (`LOY-001..008` — صفر سلوكي اليوم)، طلبات البيع (`QUO-009..011`)، التصنيع الاستثنائي (`MFG-004/007/009/010`)، الحجوزات (`BKG-001/002/005/007`)، الطاولات (`TBL-005/006/008/009`)، المحاسبة (`ACC-010/011`)، الموارد البشرية (`HR-002/005/006/007`)، التوصيل (`DLV-002/006/007/008`)، الفاتورة الإلكترونية (`EIN-006/008`)، الأصناف (`PRD-005..008/011`)، المشتريات (`PUR-006..008/011`، `PRR-007/008`)، الجرد (`CNT-004/005/007/008`)، المزامنة (`SYN-010`).

## 3. حزم العمل

| حزمة | النطاق (سيناريوهات) | الملفات المرجح لمسها | الجهد (جلسات) | يعتمد على |
|---|---|---|---|---|
| **WP-00** بيئة `test/qa_e2e/` | `QaWorld` + مساعدات البذر والتأكيد + الوسوم + أول اختبار دخان | جديد: `test/qa_e2e/support/qa_world.dart`، `qa_assert.dart`، `qa_seed.dart`؛ تعديل `dart_test.yaml` (تعريف الوسوم) | 4–6 | — |
| **WP-01** السلسلة الرئيسية (S) | MST-001..016، INT-001 | `test/qa_e2e/mst/mst_000_retail_chain_test.dart` | 4–5 | WP-00 |
| **WP-02** السلسلة في H+C والهاتف | MST-017، INT-012، SYN-002/003/010 | يعيد استخدام `test/helpers/peer_harness.dart`، `lan_host_harness.dart`، `fleet_harness.dart`، `wh_api_harness.dart` | 5–7 | WP-01 |
| **WP-03** سلسلة حد الائتمان | INT-004، PTY-003/005/006/007، QUO-011، PUR-006 | `test/qa_e2e/pty/`؛ قراءة `sales_transaction_orchestrator.dart:796`، `sales_mutations_dao.dart:128`، `sales_orders_dao.dart:83`، `purchase_dao.dart:228`، `mobile/` | 3–4 | WP-00 |
| **WP-04** عروض الأسعار وطلبات البيع | QUO-001..012، INT-009 | `test/qa_e2e/quo/` — **بالتنسيق مع العمل غير الملتزم** (`qa_quotation_conversion_test.dart`، `qa_sales_order_flow_test.dart`) لتفادي التكرار | 3–4 | WP-00 |
| **WP-05** المرتجعات والاستبدال (تكملة) | RET-004/006/011/014..018، INT-001 (الضريبة) | `test/qa_e2e/ret/` | 3–4 | WP-00 |
| **WP-06** مطابقة التقارير بالأستاذ | RPT-001/003/004/005/012، SHF-005 | `test/qa_e2e/rpt/`؛ قراءة DAOs التقارير (`accounting_reports_dao.dart`، `treasury_shift_aggregates_dao.dart`) | 4–5 | WP-01 |
| **WP-07** الورديات والخزينة | SHF-006/007/008، TRS-003/004/008 | `test/qa_e2e/shf/`، `trs/` | 3 | WP-00 |
| **WP-08** التحويلات | TRF-001/004/007/008/011، INT-003 (سطح المكتب) | `test/qa_e2e/trf/` | 3 | WP-00 |
| **WP-09** فرض الصلاحيات على الخادم | SEC-004 (36 كوداً)، SAL-014، SEC-002/009 | `test/qa_e2e/sec/server_enforcement_matrix_test.dart` (جدول: كود ← مسار API ← متوقع 403) | 3–4 | WP-00 + قرار المالك 10.8 |
| **WP-10** المشتريات ومرتجعها | PUR-004/006/007/008/011، PRR-006/007/008، INT-010 | `test/qa_e2e/pur/` | 3 | WP-00 |
| **WP-11** الأصناف والتسعير | PRD-004..008/011 | `test/qa_e2e/prd/` | 3 | WP-00 |
| **WP-12** الولاء | LOY-001..008، INT-007 | `test/qa_e2e/loy/` — اختبارات توثق السلوك الحالي + حالات `skip` بسبب «بانتظار قرار المالك» | 2 | قرار 10.1 |
| **WP-13** التصنيع | MFG-004/006/007/009/010، INT-006 | `test/qa_e2e/mfg/` | 2–3 | WP-00 |
| **WP-14** الحجوزات | BKG-001/002/005/007، INT-011 | `test/qa_e2e/bkg/` | 2 | قرار 10.2 |
| **WP-15** الطاولات | TBL-005/006/008/009، INT-005 (تكملة) | `test/qa_e2e/tbl/` | 2–3 | WP-00 |
| **WP-16** المحاسبة | ACC-002/003/010/011، INT-008 (تكملة) | `test/qa_e2e/acc/` | 2 | WP-00 |
| **WP-17** صمود المزامنة | SYN-004/010، INT-012 (إعادة تشغيل الخادم) | `test/qa_e2e/syn/` + `fleet_harness.dart` | 3 | WP-02 |
| **WP-18** كاشير الهاتف | MOB-002..005 (عيوب `cashier_phone_issues.md`) | `mobile_pos/test/` (الـfake `M1PosApiClient` في `support.dart`) | 3–4 | — |
| **WP-19** الثبات | المرحلة 6: 2,000+ فاتورة، تكرار، حقن أعطال، زمن البيع | `test/perf/` + سكربت تشغيل متواصل | 3–4 | WP-02 |
| **WP-20** سكربت التقرير | `tool/qa_report.dart` + `tool/qa_suites.yaml` + `known_failures.md` | جديد | 3–4 | WP-00 |
| **WP-21** الترقية من بيانات المختبِر | INS-003 | `test/qa_e2e/ins/` + نسخة مجهولة الهوية من قاعدة المختبِر | 2–3 | نسخة القاعدة |

**المجموع:** ≈ 63–83 جلسة. **الحد الأدنى لبوابة P0:** WP-00..WP-09 + WP-20 ≈ 38–50 جلسة (≈ 8–12 يوم عمل بمعدل 4–6 جلسات/يوم).

**الترتيب الموصى به:** WP-00 ← WP-20 (التقرير مبكراً لتقيس كل ما يليه) ← WP-01 ← WP-03 ‖ WP-04 ‖ WP-05 ← WP-06 ← WP-07 ‖ WP-08 ‖ WP-10 ← WP-02 ← WP-09 ← WP-18 ← WP-17 ← WP-19 ← الباقي (P1) ← WP-21 قبل المرحلة 6.

## 4. تصميم بيئة الاختبار الشامل `test/qa_e2e/`

### 4.1 ما يُعاد استخدامه (موجود فعلاً)
- `test/scenarios/scenario_world.dart` — **الأساس**: `AppDatabase.forTesting()` + `syncDefaultAccounts()` + `ProviderContainer` بـ`AccountingService` حقيقي + `SalesTransactionOrchestrator` حقيقي؛ `addProduct/addCustomer/addSupplier/addWarehouse`، `sell/sellRaw`، `returnItems` (عبر `returnsRepositoryProvider.processSalesReturn`)، `expectSaleRejected`، وقُرّاء: `stock`، `whQty`، `safeBalance`، `partyBalance`، `journalTotals`، `unbalancedEntries`، `accountNet(code)`، `linesOf(refType, refId)`، `trialBalanceTotals`.
- `test/helpers/wh_api_harness.dart` — `WhHarness.user(name, role)` بأدوار `RoleGrantMatrix`، فروع ومستودعات وهواتف مقترنة، middleware وrouter حقيقيان.
- `test/helpers/peer_harness.dart` / `mirror_peer_harness.dart` — خادم ⇄ عميل في عملية واحدة عبر `ApiHandler` الحقيقي (`roleId(name)` للأدوار المبذورة).
- `test/helpers/lan_host_harness.dart` — مضيف + جهاز مقترن عبر HTTP حقيقي (اختيارياً socket).
- `test/helpers/fleet_harness.dart` — أسطول أجهزة (`Fleet.startMain`، `grantPermissions`).
- `test/helpers/long_invoice_harness.dart`، `pdf_probe.dart` — للطباعة والفواتير الطويلة.

### 4.2 الطبقة الجديدة (مقترح)

```text
test/qa_e2e/
  support/
    qa_world.dart      ← يغلّف ScenarioWorld ويضيف الأدوار والوردية والأوضاع
    qa_seed.dart       ← بذر الكتالوج والمستودعات والمستخدمين
    qa_assert.dart     ← تأكيدات الآثار + لقطة «لا أثر»
    qa_modes.dart      ← standalone / hostClient / phone عبر الـharnesses أعلاه
  mst/  sal/  quo/  ret/  pty/  rpt/  shf/  trs/  trf/  pur/  prd/  sec/  syn/  loy/  mfg/  bkg/  tbl/  acc/  ins/
  regressions/         ← def_XXXX_<slug>_test.dart (اختبار لكل عيب)
```

**`QaWorld` — الواجهة المقترحة (أسماء توضيحية، تُكتب في WP-00):**

```dart
class QaWorld {
  static Future<QaWorld> standalone({String profile = 'lite'});
  static Future<QaWorld> hostClient();           // peer_harness: كل كتابة من العميل وكل قراءة من الخادم
  // بذر — عبر نفس الخدمات التي تستعملها الشاشات، لا SQL مباشر للكتابة
  Future<RetailSeed> seedRetail();               // مستودع + موقع + A(100/60/50) + B(80/50/30) عبر سند إدخال
  Future<int> userWithRole(String roleName);     // دور من RoleGrantMatrix.defaultGrants (كما WhHarness.user)
  Future<int> openShift(int userId, {double opening = 500});
  Future<ShiftCloseResult> closeShift(int userId, {required double counted});
  Future<SaleResult> sellAs(int userId, List<Line> lines, {String method = 'cash', int? customerId, double? paid});
  Future<void> quickReturn(int invoiceId, Map<int, double> qty, {int? asUser});
  Future<void> exchange(int invoiceId, {required Map<int, double> back, required List<Line> out, bool damaged = false});
  // تأكيدات
  Future<void> expectStock(int productId, double qty, {int? warehouseId});
  Future<void> expectJournalBalanced();          // unbalancedEntries() فارغة + trialBalance مدين = دائن
  Future<void> expectAccountNet(String code, double net);
  Future<void> expectSafe(double balance, {int? safeId});   // + = رصيد حساب الخزنة في الأستاذ
  Future<void> expectPartyBalance(int partyId, double balance); // بطاقة = أستاذ = آخر سطر كشف
  Future<void> expectShiftSummary(int shiftId, {double? cashSales, double? cashReturns, double? expenses, double? expected});
  Future<void> expectSalesReport(DateTime day, {double? gross, double? returns, double? net});
  Future<void> expectAuditLogged(String action, {required int userId, int? approverId});
  Future<EffectSnapshot> snapshot();             // مخزون + قيود + خزن + أطراف + عدد المستندات
  Future<void> expectNoEffect(EffectSnapshot before); // للعمليات الممنوعة
}
```

**قواعد البيئة:**
1. الكتابة **فقط** عبر المنسّقات والمستودعات والخدمات الحقيقية (كما ينص رأس `scenario_world.dart`)؛ SQL للقراءة والتحقق فقط.
2. كل اختبار يبدأ بقاعدة جديدة في الذاكرة (`AppDatabase.forTesting`) — لا حالة مشتركة.
3. كل عملية ممنوعة تُغلَّف بـ`snapshot()` ثم `expectNoEffect()`.
4. كل اختبار مالي ينتهي بـ`expectJournalBalanced()`.
5. الأسماء: ملف `test/qa_e2e/<sec>/<id>_<slug>_test.dart`، والحالة تبدأ بـ`[SAL-003]` (أو `[DEF-0007]` للانحدار).
6. الوسوم: `@Tags(['qa', 'p0'])` أو `['qa', 'p1']` + `'mode:hc'` لما يحتاج H+C؛ وتُعرَّف في `dart_test.yaml` بجانب `pg` القائم.
7. الأوضاع: الاختبار نفسه يُشغَّل على `standalone` و`hostClient` بحلقة على المصنع (`for (final mk in [QaWorld.standalone, QaWorld.hostClient])`) حيث ينطبق.

**ما يحتاج تحققاً عند كتابة WP-00 (لم يُتحقق منه هنا):** هل يبذر `AppDatabase.forTesting()` الأدوار الافتراضية بصلاحياتها كاملة (يوحي بذلك `mirror_peer_harness.dart` بدالة `roleId(name)` و`WhHarness.user(name, role)`)؛ وأي خدمة بالضبط تستدعيها شاشة إغلاق الوردية (`pos_closing_controller.dart`) ليُستدعى نفسها لا نسخة منها؛ ومسار الاستبدال الذي تستدعيه `picpos_pos_exchange.dart`.

## 5. سكربت التقرير `tool/qa_report.dart` (مقترح)

**الهدف:** تقرير تسليم Markdown يُولَّد آلياً — لا يُكتب باليد — يذكر لكل قسم: passed / failed / skipped، ورقم الـcommit، والبيئة.

**المدخلات:**
- `tool/qa_suites.yaml` (جديد): قسم ← قائمة مسارات/أنماط اختبار ← أولوية. مثال:

```yaml
sections:
  SAL: { p0: [test/qa_e2e/sal/, test/scenarios/sc_a_cash_sale_cycle_test.dart, test/scenarios/sc_h_shift_test.dart] }
  RET: { p0: [test/qa_e2e/ret/, test/scenarios/sc_c_sales_return_void_test.dart, test/scenarios/picpos_quick_return_cart_test.dart] }
  MST: { p0: [test/qa_e2e/mst/] }
  MOB_POS: { p0: [mobile_pos/test/], cwd: mobile_pos }
known_failures: .agents/qa/known_failures.md
```

**الطريقة:**
1. لكل قسم: `flutter test --dart-define=APP_BRAND=picpos --reporter json <paths>` (داخل `cwd` للتطبيقات الفرعية)، وتُقرأ أحداث JSON (`testStart`، `testDone` بحقول `result` = success/failure/error و`skipped`، و`done`). ولأن `flutter.bat` يحدّه طول سطر الأوامر (8,191 حرفاً — موثق في `ci.yml`)، تُقسَّم القوائم الطويلة على دفعات كما تفعل شظايا CI.
2. تُطابَق أسماء الحالات مع `[ID]` لاستخراج السيناريو/العيب.
3. تُقارَن الإخفاقات بـ`known_failures.md`: أي فشل غير مدرج ⇒ فشل البوابة؛ أي إدخال في قسم P0 ⇒ فشل البوابة.
4. المخرَج: `.agents/qa/reports/<RC>_<yyyy-mm-dd>.md` بأقسام: الرأس (RC، SHA، التاريخ، Flutter/Dart، النظام، ملف النشاط)؛ جدول الأقسام (passed/failed/skipped/الزمن)؛ قائمة الإخفاقات بأسمائها؛ السيناريوهات P0 بلا اختبار (من الكتالوج: الأسطر التي آخر خلية فيها `GAP`)؛ العيوب المغلقة في هذه الدورة مع اختبار انحدارها وحالته؛ نتيجة البوابة G1–G5 آلياً؛ وكتلة التوقيع فارغة.
5. رمز الخروج غير صفري إن فشلت البوابة — فيمكن ربطه بـCI وبـ`tool/run_e2e.ps1`.

**ملاحظة:** السكربت لا يغني عن `tool/run_e2e.ps1` القائم (يشغّل مجموعات E2E بالترتيب: Postgres، server، packages، mobile…، fleet)؛ بل يستهلك نتيجته أو يستدعيه لقسم SYN/MOB.

## 6. ما يبقى يدوياً (قائمة تحقق موقعة في المرحلة 6)
طابعة حرارية حقيقية ودرج النقود ومقاس 80/58mm (PRN-004، PRN-010)؛ تثبيت نظيف وترقية بالمثبّت الفعلي (INS-001، INS-003، INS-010)؛ APK على جهاز Android فعلي بكاميرا (MOB-004، INS-007)؛ بيئة المنصة الإلكترونية التجريبية (EIN-007)؛ وضوح مراحل التحويل للمستخدم (TRF-009)؛ تشغيل متواصل 48 ساعة على شبكة محلية حقيقية.
