# سجل العيوب — PicPos ERP

> المرجع: `qa_master_plan.md` §6. يُقرأ آلياً بواسطة `tool/qa_report.dart` (صفوف الجدول الأول `| DEFECT-NNN | … |`).
> الترقيم هنا `DEFECT-NNN` (يقابل `DEF-XXXX` في الخطة)؛ كل عيب مفتوح له اختبار `skip: 'DEFECT-NNN: …'` في `test/qa_e2e/` يحمل **التأكيد الصحيح غير المخفَّف** — يُفعَّل (يُزال `skip`) عند الإصلاح ويصبح اختبار الانحدار.
> **التحقق من الفشل:** كل حالة skip شُغّلت بـlutter test test/qa_e2e/mst_retail_chain_test.dart --run-skipped وفشلت بالرسالة المذكورة (001 · 002 · 003 · 004 · 005 · 006 · 007). لا تستعمل --plain-name مع حالات السلسلة (تعتمد على خطواتها السابقة)؛ 001/002/006/007 مستقلة (عالم جديد لكل حالة) فيصح تشغيلها منفردة.
> وجده: «آلي — QA harness» عند `HEAD 1178a476` (فرع `feat/invoice-designer-phase1-20261108`)، وضع S (standalone)، قاعدة في الذاكرة بالخدمات الحقيقية.

## الملخص (يقرؤه السكربت)

| ID | القسم | الخطورة | الحالة | العنوان | الاختبار |
|---|---|---|---|---|---|
| DEFECT-001 | SAL-014 | S2 | مُصلَح — بانتظار إعادة اختبار | خصم كاشير بلا `pos_discount` لا يُرفض في طبقة البيع | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-001]` |
| DEFECT-002 | SAL-014 | S2 | مُصلَح — بانتظار إعادة اختبار | تعديل سعر بلا `pos_price_edit` لا يُرفض في طبقة البيع | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-002]` |
| DEFECT-003 | RPT-001 | S2 | مُصلَح — بانتظار إعادة اختبار | تقرير المبيعات يستبعد الفاتورة المرتجعة كلياً بينما تقرير المرتجعات يحتسب مرتجعها ⇒ طرحٌ مزدوج | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-003]` |
| DEFECT-004 | RPT-001 | S3 | مُصلَح — بانتظار إعادة اختبار | ربح/تكلفة تقرير المبيعات لا يطرحان المرتجعات (الجزئية والمعيبة) فيخالفان ربح الأستاذ | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-004]` |
| DEFECT-005 | SHF-001 | S3 | مُصلَح — بانتظار إعادة اختبار | فتح الوردية لا يُسجَّل في سجل النشاط إطلاقاً، وإغلاقها يُسجَّل من الواجهة فقط | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-005]` |
| DEFECT-006 | SAL-014 / RET | S2 | مُصلَح — بانتظار إعادة اختبار | مرتجع بعد سحب `pos_return` ينفَّذ في طبقة الخدمة | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-006]` |
| DEFECT-007 | SAL-014 / RET | S2 | مُصلَح — بانتظار إعادة اختبار | استبدال بعد سحب `pos_exchange` ينفَّذ في طبقة الخدمة | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-007]` |
| DEFECT-008 | PRN-LBL | S3 | مُصلَح — بانتظار إعادة اختبار | معاينة ملصق الباركود تعرض السعر/الإجمالي بخانتين (12.50) بينما الورقة المطبوعة بدقّة العملة (JOD: 12.500) — `label_item_sample.dart` كان يترك `decimals=2` | test/unit/label_template_page_and_preview_test.dart |
| DEFECT-009 | UX-A11Y | S4 | مُصلَح — بانتظار إعادة اختبار | زر «العرض» في شاشة POS بتباين 4.49:1 (< AA 4.5) في الوضع الفاتح — `picpos_display_settings.dart:53` | test/widget/screens_contrast_audit_test.dart — إعدادات العرض (حوار) |

## ملاحظات ليست عيوباً (انحراف كتالوج / قرار مالك)

| المرجع | ما وُجد | الحكم |
|---|---|---|
| MST-010 | الكتالوج: «`pos_exchange` غير ممنوحة للكاشير فيُطلب اعتماد مدير». الفعلي: البذر يمنحها للكاشير الأساسي (`database_seeder_permissions.dart:801`، قرار 2026-08-19، رغم غيابها من `RoleGrantMatrix['كاشير']`) | الكتالوج متقادم — حدِّث الكتالوج؛ الاختبار يثبّت السلوك الفعلي. (تباين بين البذر والمصفوفة: يُنصح بتوحيدهما) |
| MST-003 | الكتالوج: «مقابل 4,500 دائن `313`». الفعلي: سند الافتتاحي يُدائن حساب `capital` (`inventory_service.dart:32`) | مقصود (كُتب بقرار حقوق ملكية) — حدِّث الكتالوج |
| MST-014 | الكتالوج: «إجمالي مبيعات 760». كان الفعلي 560 (الفاتورة المرتجعة كلياً مستبعدة) | أُصلح (DEFECT-003): تقرير المبيعات الآن 760/3 فواتير، مرتجعات 380، صافٍ 380 = الأستاذ؛ ربح التقرير 100 = ربح الأستاذ (DEFECT-004) |
| MST-012 | الملخص مطابق للكتالوج (مبيعات نقدية 560، مرتجعات نقدية 180، آجل 200، مرتجع آجل 200، متوقع 880) | مطابق ✔ |

---

## تفاصيل العيوب

### DEFECT-001 — خصم بلا `pos_discount` (S2 · SAL-014 · P0)
- **الوضع/البيئة:** S · `QaWorld` على `AppDatabase.forTesting` · HEAD `1178a476`. أثرُه على H+C: `api_sales_handler.dart:53` يفحص `sales_create` فقط (لا `pos_discount`) — **لم يُختبر عبر HTTP هنا**.
- **الخطوات:** 1) مستخدم بدور «كاشير» (لا يملك `pos_discount` — مؤكَّد في `[MST-004]`). 2) فتح وردية. 3) `SalesTransactionOrchestrator.completeSalesTransaction(SaleRequest(items:[A×1 @100, discountPercent: 50], userId: cashier))`.
- **المتوقع:** رفض (`SaleResult.failure` أو استثناء صلاحية) بلا أي أثر على المخزون/القيود/الخزنة.
- **الفعلي:** تُقبل الفاتورة بخصم 50% (لا فحص). الحارس موجود في الواجهة فقط (`lib/presentation/pos/widgets/cart_view.dart:449`، `picpos_cart_permissions.dart`).
- **الدليل:** `test/qa_e2e/mst_retail_chain_test.dart` — الحالة `[DEFECT-001]` داخل المجموعة `[MST-011]` (skip).
- **السبب الجذري (فرضية):** `lib/data/repositories/sales_transaction_orchestrator.dart:627` (`completeSalesTransaction`) لا تستعمل `permissionEnforcer`/`userHasPermission` أبداً؛ المسار نفسه تستدعيه الواجهة والـAPI والهاتف، فأي عميل بلا الواجهة يتجاوز الحارس.
- **مسارات مرتبطة للتدقيق (S2):** POS سطح المكتب، فاتورة A4، `api_sales_handler.dart` (H+C/الهاتف)، كاشير الهاتف، طلب البيع، الطاولات.

### DEFECT-002 — تعديل السعر بلا `pos_price_edit` (S2 · SAL-014 · P0)
- نفس المسار والسبب الجذري. الخطوات: سطر بـ`customPrice: 10` لصنف سعره 100 من كاشير بلا `pos_price_edit`. المتوقع رفض؛ الفعلي مقبول (فُحصت الواجهة فقط: `cart_item_tile.dart:453`، `picpos_cart_permissions.dart:46`).
- **الدليل:** الحالة `[DEFECT-002]` في `[MST-011]` (skip). **سبب جذري (فرضية):** `sales_transaction_orchestrator.dart:669-677` تقرأ `customPrice` دون فحص صلاحية.

### DEFECT-003 — تقرير المبيعات يطرح الفاتورة المرتجعة كلياً مرتين (S2 · RPT-001 · P0)
- **الخطوات (سلسلة MST):** بيع نقدي 460 (جزئي الإرجاع 100)، بيع آجل 200 ثم مرتجع كامل له، استبدال (بيع 100 + مرتجع 80).
- **المتوقع:** مبيعات − مرتجعات = صافي الإيراد في الأستاذ (380): إمّا (760 − 380) أو صافٍ متسق.
- **الفعلي:** `getSalesAnalytics.totalSales = 560` (الفاتورة 200 المرتجعة كلياً مستبعدة) و`getSalesReturnsAnalytics.total = 380` (تشمل مرتجعها 200) ⇒ 560 − 380 = 180 ≠ 380 في الأستاذ. الفاتورة الجزئية 460 تُحتسب كاملة ثم يُطرح المرتجع (سليم)، أما الكلية فمستبعدة ثم تُطرح مرة ثانية.
- **الدليل:** `[DEFECT-003]` في `mst_retail_chain_test.dart` (skip) + سطر الطباعة `[MST-014] sales=560.0/2 … returns=380.0/2 … netRev=380.0` في `[MST-014]` (يُظهر الأرقام الفعلية).
- **السبب الجذري (فرضية):** `lib/data/database/daos/sales_analytics_dao.dart:119-122` (`_voidedOrFullyReturnedExclusion` تستبعد `status='returned'`) مع `:1039-1105` (`getSalesReturnsAnalytics` من `safe_transactions` تعدّ مرتجع تلك الفاتورة). التعليق في `:114-115` يبرّر عدم استبعاد `partial_return` لكنه لا يعالج أن المرتجع الكلي يبقى في تقرير المرتجعات.
- **مسارات مرتبطة:** لوحة المبيعات/KPI، تقرير المبيعات اليومي (`getDailySalesForRange`)، تقرير المبيعات بالتصنيف (`getSalesBySaleType`).

### DEFECT-004 — ربح تقرير المبيعات لا يطرح المرتجعات (S3 · RPT-001 · P0)
- **الفعلي (السلسلة):** `totalCOGS = 340`، `totalGrossProfit = 220` بينما ربح الأستاذ (قائمة الدخل) = 100 (إيراد صافٍ 380 − تكلفة صافية 230 − تالف 50). المرتجعات الجزئية ومرتجع الاستبدال المعيب لا تدخل تكلفة/ربح تقرير المبيعات.
- **الدليل:** `[DEFECT-004]` (skip) + سطر `[MST-014] … cogs=340.0 gp=220.0 … netProfit=100.0`.
- **السبب الجذري (فرضية):** `sales_analytics_dao.dart:866-1025` (`getSalesAnalytics`) يجمّع من `sales_invoices`/`sales_invoice_items` للفواتير غير المستبعدة ولا يعكس المرتجعات.

### DEFECT-005 — لا سجل نشاط لفتح الوردية (S3 · SHF-001 · P0)
- **المتوقع (MST-005/016):** سجل نشاط لفتح وإغلاق الوردية باسم الكاشير. **الفعلي:** بعد `openShift` ثم `closeShiftWithAudit` لا توجد أي سطور `shift_open`/`shift_close` في `activity_logs`؛ ولا يوجد في الكود إجراء `shift_open` أصلاً (فقط `shift_open_override` عند فتح بإذن مدير: `picpos_pos_checkout_support.dart:185`). تسجيل الإغلاق في الواجهة وحدها (`pos_closing_controller.dart:758` → `log_sales.dart:53`)، فإغلاق عبر الخادم/الهاتف (`api_data_m1_pos_shifts.dart`) قد لا يُسجَّل — **لم يُتحقق منه**.
- **الدليل:** `[DEFECT-005]` (skip). **السبب الجذري (فرضية):** `treasury_shift_dao.dart:40` و`:134` لا يستدعيان `logActivity`.

### DEFECT-006 — المرتجع بلا فحص `pos_return` في الخدمة (S2 · SAL-014/RET · P0)
- **الخطوات:** كاشير باع 2A ثم سُحبت `pos_return` من دوره (تسري فوراً — مؤكَّد في الاختبار) ثم `processSalesReturn` لـ1A.
- **المتوقع:** رفض بلا أثر. **الفعلي:** `true` (مرتجع نُفِّذ). **الدليل:** `[DEFECT-006]` (skip) — تم التحقق بـ`--run-skipped`: يفشل بـ«مرتجع بلا pos_return نفّذ: true».
- **السبب الجذري (فرضية):** `lib/data/repositories/returns_repository_impl.dart:138` بلا `userHasPermission`؛ الـAPI يفحص `sales_return_create` (`api_sales_handler.dart:485`) لا `pos_return`.

### DEFECT-007 — الاستبدال بلا فحص `pos_exchange` في الخدمة (S2 · SAL-014/RET · P0)
- نفس المنهج مع `processExchange`. **الدليل:** `[DEFECT-007]` (skip) — تم التحقق بـ`--run-skipped`: يفشل بـ«استبدال بلا pos_exchange نفّذ: Instance of 'ExchangeResult'».. **السبب الجذري (فرضية):** `lib/data/repositories/exchange_repository_impl.dart:192` بلا فحص صلاحية (يستدعي `processSalesReturn` و`completeSalesTransaction` وكلاهما بلا فحص).

---

## الإصلاح (2026-11-13) — بانتظار إعادة اختبار المختبِر

الاختبارات: كل حالات `skip` السبع أُزيل عنها `skip` في `test/qa_e2e/mst_retail_chain_test.dart` وصارت اختبارات انحدار (40 حالة خضراء)، + `test/qa_e2e/service_permission_enforcement_test.dart` (12 حالة: مرفوض/مسموح/بموافقة مسؤول/مدير النظام/خصم عرض تلقائي).

### DEFECT-001 / 002 — إنفاذ `pos_discount` / `pos_price_edit` في الخدمة
- **الجذر:** الحارس في الواجهة وحدها؛ `completeSalesTransaction` (القمع الواحد) بلا فحص.
- **الإصلاح:** `lib/data/repositories/sale_permission_gate.dart` (`SalePermissionGate`) تُنادى أول `completeSalesTransaction`: خصم سطر/نسبة فاتورة/مبلغ فاتورة ⇒ `pos_discount`؛ سعر خارج الكتالوج (أي مستوى سعر أو سعر وحدة للصنف، مرجعه قاعدة البيانات لا الطلب) ⇒ `pos_price_edit`؛ مرتجع سريع بلا فاتورة ⇒ `pos_return` أو `pos_exchange`. الرفض = `SaleResult.failure('permission_denied:<code> — …')` بلا أثر. مدير النظام يتجاوز عبر `userHasPermission`.
- **موافقة المسؤول:** `SaleRequest.approverUserId` (يُتحقق أنه غير الطالب ويملك الكود) أو `ManagerApprovalLedger` (`lib/services/manager_approval_ledger.dart`) الذي يملؤه `ManagerApprovalDialog` عند نجاح الموافقة (مربوط بالطالب، 30 دقيقة، يُمسح عند الخروج). `SaleRequest.permissionsPreVerified` لمستندات المندوب من السحابة (`cloud_document_poster`).
- **غير مُحجوب:** سطر عرض تلقائي (ملاحظة «عرض:»)، سعر العرض المجاني، إضافات المعدِّلات، أسعار عرض السعر المحوَّل وخصوماته ما لم تتجاوزه.
- **مسار API/الهاتف:** `server_price_discount_guard.dart`: أي خصم بلا `pos_discount` ⇒ 403 (`discountNotPermitted`)، وسعر أقل من كل مستويات الكتالوج بلا `pos_price_edit` ⇒ 403 (`priceBelowCatalog`) إلا سطر عرض تلقائي؛ ويُمرَّر `X-Approval-Proof` كما كان.
- **الواجهة:** نموذج فاتورة A4 (PicPos) يعرض حوار موافقة المسؤول ثم يعيد الطلب (`sale_approval_retry.dart`).

### DEFECT-006 / 007 — `pos_return` / `pos_exchange` في الخدمة
- `ReturnsRepositoryImpl.processSalesReturn` يرمي `PermissionDeniedException('pos_return')` (شقّ مردود الاستبدال يقبل `pos_exchange`)؛ `ExchangeRepositoryImpl.processExchange` يرمي `PermissionDeniedException('pos_exchange')` قبل أي قراءة/كتابة. `approverUserId` / الدفتر كما أعلاه؛ مساراتا السحابة وأوامر الإدارة تمرّران `permissionsPreVerified`. الافتراضات في البذر لم تتغير.

### DEFECT-003 — قاعدة موحّدة للمبيعات/المرتجعات
- **القاعدة:** المبيعات (GROSS) = كل الفواتير غير الملغاة/المعدومة **بما فيها المرتجعة كلياً**؛ المرتجعات = مرتجعات الفترة بتاريخ المرتجع؛ الصافي = المبيعات − المرتجعات = صافي إيراد الأستاذ؛ الملغى خارج الطرفين.
- **الإصلاح:** `sales_analytics_dao.dart` الدالة `_voidedExclusion` (كانت `_voidedOrFullyReturnedExclusion`) لا تستبعد `returned` — تشمل كل تقارير المبيعات (التحليلات، اليومي، حسب النوع، KPI، الورديات…)؛ و`sales_dao.getSalesByDateRange(revenueOnly)` يضم المرتجعة كلياً فيبقى طرح المردود لكل فاتورة معروضة (`clampedReturnedTotal`) مرة واحدة.
### DEFECT-004 — ربح/تكلفة التقرير صافيان من المرتجعات
- `getSalesAnalytics(profitNetOfReturns: true)` يطرح مرتجعات الفترة من الإيراد ومن التكلفة بقيمتها المجمّدة من قيود `sales_return`، ويضيف عجز المرتجع التالف (`sales_return_damaged`) إلى التكلفة (`getReturnsLedgerForPeriod` في `sales_returns_ledger_dao.dart`). شاشة تقرير المبيعات التفصيلي تمرّر `false` لأنها تحسم لكل فاتورة معروضة.
### DEFECT-005 — سجل نشاط الوردية من الخدمة
- `treasury_shift_dao.dart`: `openShift` يكتب `shift_open`، و`closeShiftWithAudit` يكتب `shift_close` (مستخدم، رقم الوردية، فرع، رصيد افتتاحي / متوقَّع / فعلي / فرق) مرة واحدة؛ وأُزيل تسجيل الواجهة المكرر (`pos_closing_controller.dart`). كل مداخل الخادم/API/الهاتف تمرّ بهذه الدوال.