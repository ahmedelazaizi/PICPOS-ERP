# تقرير الموجة P3-أ — قفل تعديل/إلغاء فاتورة المبيعات + `source` + `original_invoice_id`

المرجع: `schema_201_spec_v2.md` الملحق أ-3 وأ-14 و§4 و§10، قرار الشركة و-2 (`reply_4/reply.txt:83-94`)، `fin.txt:28-29`.
الالتزام: لم يُنفَّذ commit/push، لا build_runner ولا `*.g.dart`، لا تغيير في كلاسات Drift ولا `database.dart` ولا الترحيل. الأعمدة `source` و`sales_order_id` و`original_invoice_id` موجودة من P1 (`sales_purchase_tables.dart:428,431,434`).

## 1) ما نُفِّذ بنداً بنداً

**١. إعداد `invoice_edit_policy`** — `lib/domain/models/invoice_edit_policy.dart` (جديد): `locked | open`، **الافتراضي `locked`** (غياب الصف = locked). قراءة واحدة: `InvoiceEditPolicy.isLocked(db.getSettingValue)` و`assertEditable(...)` (تأخذ قارئ إعداد لا قاعدة كي تصلح داخل أجزاء `part of database.dart`؛ يُعاد تصديرها من `return_original_link.dart` لأن `database.dart` لا يُلمس). **المزامنة:** المفتاح **ليس** في `kDeviceLocalSettingKeys` عن قصد: قرار شركة يُقرأ من المضيف ويهبط للعملاء بمزامنة الإعدادات العادية (موثَّق في رأس الملف). لا يوجد صف مزروع؛ لا شاشة لتغييره (يُضبط بـ`setSetting`).

**٢. المنع تحت `locked`** — رسالة عربية موحدة `kInvoiceLockedMessage`، استثناء `InvoiceLockedException`، كود `invoice_locked`:

| المسار | الموضع |
|---|---|
| `voidSalesInvoice` (و`deleteSalesInvoice` يمرّ منه) | `sales_actions_dao.dart:179` |
| `updateSalesInvoice` (DAO، بلا مستدعٍ إنتاجي) | `sales_invoice_edit_dao.dart:74` |
| `updateFullSalesInvoice` | `sales_repository_impl.dart:705` |
| `voidInvoice` و`cancelInvoice` (يمرّ منه) — قبل أي إرسال للمضيف أو علامة محلية | `sales_repository_impl.dart:480` |
| `updateInvoiceStatus` إلى `voided/cancelled` (تحصين، بلا مستدعٍ) | `sales_repository_impl.dart:606` |
| `DELETE /api/sales/<id>` → **409** + `code: invoice_locked` | `api_sales_handler.dart:1269` |
| `POST /api/sales/void` → 409 | `api_sales_handler.dart:1432` |
| `PUT /api/sales/<id>` (مسار جديد؛ لم يكن للمضيف مسار — DEFECT-116) → 409 تحت locked، و404 «غير مدعوم» تحت open كما كان فعلياً | `api_sales_v201_fields.dart:29`، تسجيل `api_routes_write.dart:31` |
| الصندوق الصادر `sales/void` و`sales/delete` و`sales/update`: **لم يُغيَّر `offline_sync_worker_replay.dart`**؛ الرفض 409 يُصنَّف الآن `isTerminalBusinessConflict` ⇒ dead-letter بالرسالة العربية (لا طيّ إلى «نجاح» ولا حلقة). **لم أمسّ فرع 409/duplicate** — الفحص يسبقه في الـdrain (`offline_sync_worker_drain.dart:238` قبل `:257`) | `offline_sync_worker.dart:63-64` |
| الواجهات: زر التعديل/الحذف في القائمة تُخفى وتظهر أيقونة قفل بتلميح (نسخة PicPos)، والتعديل/الحذف تُخفى (النسخة القديمة)، والحذف الجماعي معطَّل بتسمية «الحذف مقفل بسياسة الشركة» | `sales_invoices_picpos/.../sales_invoices_table.dart:685,704,712`، `screens/widgets/sales_invoices/sales_invoices_table.dart:339,352`، `sales_batch_action_bar.dart:71,155` (النسختان) |

لا يمسّه المنع (مُتحقَّق باختبار): إنشاء الفواتير، مرتجع المبيعات (`processSalesReturn` ومستندات المردود)، الطلبات المعلّقة وطلبات الطاولات (لا تمرّ بهذه الدوال). بحثتُ عن كل كاتب على `sales_invoices` في `lib/`: الباقي تحديثات نظامية (ترحيل/قفل/حالة مردود/سلامة) لا تعديل مستخدم. `mobile*/` لا تستدعي مسارات الإلغاء/التعديل.

**٣. استثناء تصحيح طريقة الدفع** — أُعيدت كتابة `SalesMutationsDao.updateSalesInvoicePayment` (`sales_mutations_dao.dart:~919`): صلاحية `PermissionCodes.salesInvoiceCorrectPayment` (المعرَّفة مسبقاً، لم تُعرَّف ثانية؛ **بلا موافقة بديلة**)، سبب إلزامي، سجل `field_audit_logs` (`payment_method` والسيقان المتغيرة + السبب)، **مجموع السيقان = `paid`** فلا قبض جديد ولا حذف، رفض `credit/credit_balance` مصدراً وهدفاً، الخزنة **الأصلية** (من حركة بيع الفاتورة) ثم فرع المخزن ثم الافتراضية، وغياب الخزنة **يرمي خطأً صريحاً «لم يُصحَّح الدفع»** ويُرجَّع كل شيء (كانت تُتخطى بصمت — DEFECT-115)؛ إعادة توقيع البصمة قبل إعادة ترحيل القيد. مسار مضيف `PUT /api/sales/<id>/payment` (`api_sales_v201_fields.dart:43`) بكود الصلاحية من الجلسة (403 دون صلاحية، 422 لرفض الأعمال). واجهة POS: حقل «سبب التصحيح (إلزامي)» بدل الملاحظات، وبوابة الصلاحية صارت `sales_invoice_correct_payment` بلا مسار موافقة المدير (`picpos_pos_invoice_actions.dart:~308`). **الورديات:** في `getShiftClosingAggregates` حقلان جديدان `paymentCorrectionCount/Amount` يظهران كسطر «تصحيح طريقة دفع» في نافذة إغلاق PicPos، ولا يدخلان أرقام المبيعات والمردودات (مُختبَر).

**٤. ختم `source`** على المضيف: `createSalesInvoice` يأخذ `source` (الافتراضي `desktop`: سطح المكتب المحلي وعميل الشبكة المكتبي — كما في §4). `m1_pos`: مسار M1 يمرّر مفتاح سياق موثوقاً (`kTrustedSaleSourceContextKey`) إلى `postSale`. `cloud_rep`: `CloudDocumentPoster` عبر `SaleRequest.source`. حقل `source` وأي حقل مجهول في حمولة العميل **يُتجاهل بصمت** (مُختبَر بحمولة قديمة مع `source:'m1_pos'` و`salesOrderId` مدّعاة ⇒ `desktop` و`NULL`). **القيمة `client_desktop` غير معرَّفة في §4** فلم أخترعها (عميل الشبكة المكتبي = `desktop`).

**٥. `original_invoice_id`:** المردود في هذا النظام **صفّ في `sales_invoices` بـ`sale_type='return'` والرابط نص في `notes`** (قرأتُ `createSalesInvoice` ومسار `POST /api/sales/return` والمردود السريع)، فيُكتب العمود في `createSalesInvoice` للمردود من الرابط (المعرّف العالمي أولاً) عبر `stampReturnOriginalInvoice` (`created_return_loyalty.dart`). **مرتجع الفاتورة بالمسار القياسي `processSalesReturn` لا يُنشئ مستنداً** (حركات مخزون/خزنة/قيد بمرجع الأصل) فلا عمود يُكتب له. **سقف القيمة (fin.txt:28) لم يكن مغطّى**: أُضيف `returnValueCapViolations` (غير قابل للتجاوز بصلاحية) في `server_return_exchange_guard.dart` — `total` المردود ≤ `total` الأصل − مجموع مستندات المردود المرتبطة (DEFECT-117).

**٦. الوردية:** سطر «مردود تصحيحي في الوردية نفسها» (`sameShiftCorrectiveReturnCount/Value`: مردود مرتبط بـ`original_invoice_id` لفاتورة من النافذة نفسها) في الـDAO ونافذة إغلاق PicPos. **لم يُنجَز:** تأكيد قبل الترحيل في POS يعرض الإجمالي وطريقة الدفع — «يُنجز في واجهة POS» (لم أجد موضعاً بسيطاً بلا إعادة تصميم). ولم أضف السطرين إلى نافذة الإغلاق القديمة `pos_cashier_closing_dialog.dart` لأن سقف الحجم (45758) لا يتسع وهي نسخة العلامة الافتراضية؛ البيانات متاحة في الـaggregates.

## 2) الاختبارات

**جديدة (34 حالة، ملفان):**
- `test/scenarios/p3a_invoice_lock_and_payment_test.dart` (21): الرفض تحت locked لكل مسار DAO/مستودع مع تساوي عدد `journal_entries` و`stock_movements` و`sales_invoices` و`safe_transactions` ورصيد الخزنة قبل/بعد؛ `open` يعمل؛ الإنشاء والمردود لا يمسّهما المنع؛ نقل 100.000 نقد→بطاقة (الإجمالي ثابت، مجموع الخزائن، قيود متوازنة، `field_audit_logs` بالسبب)؛ رفض بلا سبب/بلا صلاحية/`credit` هدفاً ومصدراً/مجموع مختلف/غياب الخزنة/بلا تغيير؛ `source` (`desktop`، `cloud_rep`)؛ `original_invoice_id` وسطرا الوردية.
- `test/integration/invoice_edit_policy_api_p3a_test.dart` (13): `DELETE`/`POST void`/`PUT` → 409 `invoice_locked` برسالة عربية دون تغيير؛ إلغاء من عميل 200 بحمولة قديمة؛ تصنيف الصندوق الصادر؛ `open`؛ `PUT …/payment` (403/422/200)؛ `source` (m1_pos من السياق، تجاهل حقل العميل، قيمة غير معتمدة)؛ المردود: `original_invoice_id` وسقف القيمة (0.6 ثم 0.4 بقيمة 60 ⇒ 403 `returnValueOverRemaining` ثم 40 ⇒ 200).
- **ملاحظة صريحة:** كُتبت الاختبارات بعد التنفيذ فلم أشاهدها تفشل قبله؛ أثبتُّ الفشل بالتشغيل الفعلي للاختبارات القائمة تحت locked (أدناه). وقد كشفت الاختبارات القائمة عيباً حقيقياً في تنفيذي (بصمة السلامة لم تُعد توقيعها قبل إعادة الترحيل) فأصلحته.

**القائمة التي فشلت تحت locked (بالتشغيل الفعلي، لا بالعدّ):** من ~52 ملفاً شغّلتُها (كل ما يستدعي المسارات): فشلت **47 حالة في 18 ملفاً** + ملف لا يُترجَم (`complete_sale_usecase_test`: ‎fake لواجهة المستودع) + ملف حُوِّل (`pos_edit_invoice_tender_tag_test`). والباقي (~30 ملفاً) نجح بلا لمس لأنها تبني عالمها من `ScenarioWorld/QaWorld`. **الحدّث:**
- `scenario_world.dart` و`qa_world.dart`: وسيط `invoiceEditsOpen` افتراضيه `true` ⇒ يضبط `invoice_edit_policy=open` صراحةً (الأعالم تختبر منطق الـDAO لا السياسة)؛ اختبارات السياسة تمرّر `false`.
- 17 ملفاً بإضافة سطر `setSetting('invoice_edit_policy','open')` في التجهيز: `sales_dao_test`، `cogs_by_inventory_type_test`، `e2e_scenarios_test`، `idempotency_delete_test`، `pir_mandatory_5_tests`، `pir_return_reversal_test`، `pir_trial_balance_test`، `pir_void_invoice_test`، `credit_limit_guard_test`، `critical_financial_ops_gate_test`، `sales_void_blocked_by_return_api_test`، `void_deferred_sale_reversal_test`، `go_blockers_void_bom_test`، `phase6_sync_integrity_test`، `round_wiring_endtoend_test`، `void_sales_invoice_atomicity_test`، و`ledger_integrity_phase2_test`/`integrity_no_false_alarm_test` (التالي).
- **تحويل دلالي (2 حالتان):** `ledger_integrity_phase2_test` و`integrity_no_false_alarm_test` كانتا تحوّلان نقدي→**آجل** عبر `updateSalesInvoicePayment`؛ `credit` ممنوع الآن مصدراً/هدفاً فصار التصحيح نقدي→بطاقة (نفس عكس القيد وإعادة الترحيل) بمستخدم يملك الصلاحية وسبباً.
- `complete_sale_usecase_test`: توقيع الـfake فقط. `pos_edit_invoice_tender_tag_test` (4 حالات): الملاحظات لم تعد قابلة للتحرير على فاتورة صادرة فتحوّلت حالتا «تحرير الملاحظات/النص المزوَّر» إلى ما يقابلهما (حقل السبب؛ الوسم يبقى ويسقط بتغيّر الجانب المالي كما كان).
- **لم يُحذف أي اختبار.** العدد الفعلي أقل من ~106/44 المقدَّرة في تقرير الأثر (47 حالة/18 ملفاً فشلت فعلاً).

## 3) نتائج البوابات (أرقام فعلية)

- **اختباراتي الجديدة:** picpos 21+13 نجاح، default 21+13 نجاح.
- **المتأثرة بعد التحديث (picpos):** كلها نجحت في الدفعة الثانية ما عدا `integrity_no_false_alarm` الذي كشف عيب البصمة؛ بعد الإصلاح: 5/5. إعادة تشغيل default لـ8 ملفات أساسية (الجديدان، `pos_edit_invoice_tender_tag`، `ledger_integrity_phase2`، `integrity_no_false_alarm`، `sales_void_blocked_by_return_api`، `critical_financial_ops_gate`، `sales_dao`) نجحت.
- **`test/structural` كاملاً:** أول مرة فشل 3 (picpos) و2 (default) بسببي: سقف الحجم (`returns_repository_impl` +45B، `pos_cashier_closing_dialog` +662B، `sales_invoices_table` +640B)، و6 مفاتيح i18n ناقصة، و`broadcast()` المباشر في ملفي الجديد. **الإصلاح:** أُلغيت الإضافة في الأولين، واستُخرجت `_CollectionCell`/`_ReturnBadge` إلى `sales_invoices_table_cells.dart` (6.5KB؛ الجدول صار 29.5KB)، أُضيفت المفاتيح في `assets/i18n/en.json`، وصار تصحيح الدفع داخل `withBroadcast`. **بعد الإصلاح: picpos 956/956، default 956/956.**
- `dart analyze test`: 0 أخطاء، (1 تحذير و287 info قديمة في ملفات لم ألمسها).
- `flutter analyze lib`: 0 أخطاء و0 تحذيرات، و2 info قديمتان (`use_build_context_synchronously` في `purchase_returns_picpos_logic.dart:48` و`sales_returns_picpos_logic.dart:84`، ملفان لم ألمسهما).
- `tool/pg/run_http_e2e.ps1` (PG 127.0.0.1:55432): **64/64 نجاح** (`D:\qa\logs\http_e2e_20261125_144305.log`)، و J11.2 نجح من أول مرة فلم يلزم تكرار.
- ملخصات التشغيلات: `D:\qa\p3a\res*.txt` وسجلات `D:\qa\logs\full_gate_*`.

## 4) ما لم يتحقق / قيود

- **تصحيح الدفع لا يُنفَّذ على العميل:** `SalesRepositoryImpl.updateSalesInvoicePayment` يرمي «يُجرى على جهاز المضيف» في وضع العميل (كان ينفَّذ محلياً فقط ويتباعد) — لا إرسال للمضيف من العميل في هذه الموجة (المسار على المضيف جاهز).
- **`source` لا يُختم** في صف العميل المحلي (وضع العميل) ولا تحمله حمولة التنزيل الأول (`SalesSyncStrategy`) — بند أ-14 في المزامنة.
- المردود القياسي بلا مستند (`processSalesReturn`) بلا `original_invoice_id` (لا صفّ له)؛ ولا يُسقَّف بقيمة (يُسقَّف بالكمية والسعر الأصلي). سقف القيمة الجديد يغطّي مستندات المردود عبر الـAPI وفق مجموع `total` السابق.
- تأكيد ما قبل الترحيل في POS وسطرا الوردية في نافذة الإغلاق القديمة (UralCash) — غير منجزة (أعلاه).
- لا تحقّق على جهاز حقيقي أو هاتف. لم أشغّل الجولة الكاملة `test/` (محجوزة لك). ملفات PG المتأثرة (`*_pg_test`) تُتخطّى (`~1`) في بيئة البوابة ولم تُشغَّل فعلياً.

## 5) العيوب المسجّلة (`defects_register.md`)

DEFECT-115 (تصحيح الدفع يتخطّى ساقاً صامتاً ويحرّك الافتراضية)، DEFECT-116 (لا مسار `PUT /api/sales/<id>` على المضيف)، DEFECT-117 (غياب سقف قيمة المردود).

## 6) المتبقي (P3-ب)

إنفاذ صلاحيات الفرع في المفاصل الأربعة، ربط إذن التسليم بالفاتورة، تحويل الطلب الجزئي؛ وكذلك: إرسال تصحيح الدفع من العميل، `source` في حمولة التنزيل الأول، تأكيد ما قبل الترحيل في POS، السطران في نافذة الإغلاق القديمة، شاشة لضبط `invoice_edit_policy`.

## 7) إصلاح إخفاقات البوابة الكاملة (9 حالات)

| الملف | ما فُعل |
|---|---|
| `test/tool/synthetic_db_test.dart` (1) و`synthetic_db_dates_test.dart` (3) | `tool/synthetic_db/sd_infra.dart`: `setting('invoice_edit_policy','open')` مع تعليق (المولّد يحاكي بيانات سابقة للسياسة). لا تغيير آخر في سلوكه. |
| `api_return_exchange_price_guard_test.dart` «quantity beyond…» | يتوقع الآن `['returnQtyOverRemaining','returnValueOverRemaining']`. **وتعديل إضافي لم يكن في الطلب:** المردودان الأول والأخير صارا بسعر 90 (صافي الأصل 900/10) لأن الأخير «بقدر المتبقي» بسعر 100 يتجاوز سقف القيمة (800+200>900) ولا يحمل خصم السطر؛ لم يُضعف أي توقع. |
| `older_client_200_compat_test.dart` | `source` متوقَّع `'desktop'` (ختم P3-أ، §10)، وبقية الأعمدة فارغة. |
| `test/golden/api_routes.txt` | أُضيف سطران بعد `DELETE /api/sales/<id>` وفق ترتيب التسجيل: `PUT /api/sales/<id>` (المسار الذي أضافه P3-أ أيضاً، DEFECT-116) و`PUT /api/sales/<id>/payment`. |
| `permission_audit_invariants_test` و`permission_enforcement_coverage_test` (`pos_edit_invoice`) | السبب: P3-أ أزال `requireAmbientPermission(posEditInvoice)` من `updateSalesInvoicePayment` (استُبدل بـ`sales_invoice_correct_payment`). **أُعيد الفحص** في `SalesRepositoryImpl.updateFullSalesInvoice` بعد `assertEditable` (أي لا يُبلَغ إلا تحت `open`)، مع إعادة استيراد `ambient_permission_gate.dart`؛ بلا مستخدم مسجَّل (مهمة/خلفية) يمرّ كما في بقية البوابة. لم يُوضع في knownUnenforced. لا يُشترط للتصحيح الدفعي (استثناء بصلاحيته). |

**النتائج (بوابة رسمية، كل ملف على حدة، picpos وdefault):** الملفات السبعة نجحت؛ `test/structural` كاملاً 956/956 تحت العلامتين؛ 67 هدفاً (permission_*، role_grant_matrix، api_routes_golden، sales_*، return_*، structural) بلا أي exit≠0 تحت العلامتين (`D:\qa\p3a\fix_results.txt`). `flutter analyze lib`: 0 أخطاء (2 info قديمتان). `dart analyze test`: 0 أخطاء (288 info/تحذير قديمة). `run_http_e2e.ps1`: 63 نجاح/1 إخفاق = J11.2 المتذبذب المعروف (`D:\qa\logs\http_e2e_20261125_192846.log`)، لم يُعَد.
**لم يتحقق:** إعادة تشغيل J11.2 وحده؛ الجولة الكاملة `test/` (محجوزة لك)؛ لم يُشغَّل اختبار يثبت أن `updateFullSalesInvoice` يرفض مستخدماً بلا `pos_edit_invoice` (لم أضف اختباراً). لم يُسجَّل عيب جديد.
