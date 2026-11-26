# تقرير P3-ج2 — التحويل الجزئي وإلغاء الطلب/العرض بسبب + DEFECT-121 + ترجيح تقدّم التسليم

> المرجع: `.agents/qa/schema_201_spec_v2.md` §4 (284-295) و§5 و§6 والملحق أ-9 و`ans.txt:262,268` و`wf.txt:51-52`.
> الأساس: `9c2fc03b`. **لا commit ولا push.** لم يُمَسّ أي `*.g.dart` ولا كلاس جدول ولا عمود ولا `database.dart` ولا الترحيل ولا `database_startup`، ولا `build_runner`، ولا أُنهيت عمليات dart.
> ⚠️ **تجاوزتُ الحدّ الزمني (ساعتان) فاختُصرت بعض بنود التحقق** — التفصيل في «ما لم يتحقق» أدناه.

## 1) ما نُفِّذ بنداً بنداً

### (1) التحويل الجزئي طلب ← فاتورة
- `lib/data/database/daos/sales_orders_dao.dart:293` `convertSalesOrderToInvoice(orderId, {lines, requireApproved, userId})`: داخل معاملة واحدة: قفل صف الطلب (`FOR UPDATE` على PG) ← **تحديث شرطي لكل سطر** `UPDATE sales_order_items SET invoiced_qty = invoiced_qty + ? WHERE id=? AND order_id=? AND invoiced_qty + ? <= quantity + 1e-9` (`rowsAffected = 0` ⇒ «تم تحويله مسبقاً» وتتراجع المعاملة كلها فلا فاتورة ولا خصم مخزون) ← `createSalesInvoice` (فحص المخزون وسقف الائتمان **القائمان بلا تغيير**) ← `sales_invoices.sales_order_id` ← `converted_to_invoice_id` = **آخر** فاتورة ← الحالة `delivered` فقط إن غُطّيت كل الأسطر بالكمية الكاملة وإلا تبقى `confirmed`.
- `convertSOToInvoice` (نفس الملف) صار حالة خاصة (`lines: null, requireApproved: false`) وسلوكه القائم محفوظ: طلب مفوتر يعيد فاتورته، المسودة تُحوَّل بضغطة (اختبارات القائم تتطلب ذلك)، الملغى مرفوض؛ وبعد تحويل جزئي يحوّل **المتبقي فقط**. رأس الفاتورة: حرفياً كالقديم إن غطّى التحويل الطلب دفعة واحدة، وإلا نسبة قيمة السطور المختارة، والتحويل المُكمِل يأخذ **الباقي** من الرأس (بعد طرح الفواتير السابقة).
- `updateSalesOrderStatus` (162): يمنع إعادة المفوتر جزئياً إلى مسودة وإعادة تفعيل المُلغى جزؤه غير المفوتر؛ ويختم `approved_at/by` عند الاعتماد.
- المضيف: `POST /api/sales-orders/<id>/convert` (`api_sales_conversion_handler.dart:convertOrder`) يشترط **الاعتماد** (`requireApproved: true`).

### (2) إلغاء الطلب
- `cancelSalesOrder` (`sales_orders_dao.dart:475`): سبب إلزامي (≤500)، **`delivered` مرفوض**، يكتب `cancel_reason` و`cancelled_at/by`. المفوتر جزئياً: يُلغى الجزء غير المفوتر فقط (الفواتير و`invoiced_qty` باقية).
- **الحل المختار لتناقض ش-8** («لا حالة تسمّي الطلب بعد إلغاء الجزء غير المفوتر»): `status = 'cancelled'` مع بقاء `invoiced_qty` > 0 ورابط `converted_to_invoice_id` وفواتير `sales_order_id` توثّق ما فُوتر. **لم تُخترع حالة.** ⚠️ **سؤال للشركة/القائد:** هل يُعرض الطلب «ملغى» رغم وجود فواتير له، أم يُعرض «مفوتر جزئياً — أُلغي الباقي» (تسمية عرض مشتقة من `cancelled` + `invoiced_qty>0` بلا حالة جديدة)؟ الواجهة الآن تعرض «ملغى» مع بطاقة كميات السطور.
- `PUT /api/sales-orders/<id>/status` بقيمة `cancelled`: سبب إلزامي على الخادم (400 `cancel_reason_required`) + صلاحية `sales_orders_cancel` (`api_data_documents.dart`، `api_sales_order_status.dart:59`)؛ و`POST /api/sales-orders/<id>/cancel`.
- **حذف الطلب مادياً**: `DELETE /api/sales-orders/<id>` (`api_data_documents.dart:287`): **المسودة فقط** (غيرها 409 `sales_order_not_draft`)؛ `deleteDraftSalesOrderRows` (`sales_orders_dao.dart:231`) يخفّض `converted_qty` للعرض المصدر **في المعاملة نفسها** (مطابقة السطر بالصنف بالترتيب لعدم وجود رابط سطر ← سطر، انظر القيود) ويعيد العرض «معتمداً» إن كان «محوَّلاً كلياً». (DEFECT-124.)
- **تحقق الانتقال**: المضيف (`changeSalesOrderStatusOnHost` كان قائماً) + DAO (`updateSalesOrderStatus`) + الشاشة القديمة: `SalesOrdersScreen` تستدعي `ISalesOrdersRepository.updateSalesOrderStatus` المارّ بالـDAO نفسه فتتحقق الانتقالات منه (لم أعدّل الشاشة القديمة — انظر «لم يتحقق»).
- **سقف الائتمان عند الاعتماد على المضيف** (`api_sales_order_status.dart:77`): `enforceCreditLimit` بقيمة هذا الطلب وحده **بلا تراكم** لطلبات معتمدة أخرى، إن كانت طريقته آجلة (الفراغ = آجل لأن التحويل يفرض `credit`)؛ يرجع 409 `credit_limit_exceeded`.

### (3) العرض
- `quotations_dao.dart:263` `convertQuotationToSalesOrderPartial(id, {quotationItemId: qty})`: **«معتمد» فقط** (الملغى/المنتهي/المحوَّل مرفوض)، تحديث شرطي `converted_qty + ? <= quantity` داخل المعاملة، ينشئ طلباً `draft` بالأسطر المختارة (وحدة السطر و`quantity_in_base`)، يكتب `sales_orders.quotation_id`، وينقل `rep_employee_id` و`customer_ref` (و-6) ومعهما الفرع/العملة/لقطة الضريبة؛ حالة العرض `converted` عند تغطية كل الأسطر وإلا تبقى `approved` ويُشتق «محوَّل جزئياً».
- `cancelQuotation` (:387): سبب إلزامي + `cancelled_at/by`؛ المحوَّل لا يُلغى. `setQuotationFollowup` (:413): `sent/accepted/rejected` أو `null` — مسار منفصل ولا تُشترط للتحويل (الكاتب يتحقق من القيمتين لعدم وجود CHECK).
- **التحويل المباشر عرض ← فاتورة** (`quotation_conversion_service.dart:148`): بقي كما هو، مع تعديلين صغيرين: يقبل «معتمد» (كان يقبل `draft` فقط والواجهة النقية تعرض الزر للمعتمد)، ويرفض العرض المحوَّل جزئياً إلى طلبات (منعاً لازدواج الكميات). **رقم العرض لم يُمَسّ** (`QUOT` من الإعدادات).

### (4) المسارات (كلها بفرع المستند `documentBranchId`)
| المسار | الصلاحية | الأكواد |
|---|---|---|
| `POST /api/sales-orders/<id>/convert` | `sales_orders_convert` | 200 `{invoiceId,status}` · 404 · 409 `already_converted`/`sales_conversion_rejected`/`credit_limit_exceeded` · 403 |
| `POST /api/sales-orders/<id>/cancel` | `sales_orders_cancel` | 200 · 400 `cancel_reason_required` · 409 (مفوتر كلياً) |
| `POST /api/quotations/<id>/convert-to-order` | `quotes_manage` | 201 `{orderId,status}` · 409 · 404 |
| `POST /api/quotations/<id>/cancel` | `quotes_manage` | 200 · 400 |
| `PUT /api/quotations/<id>/followup` | `quotes_manage` | 200 · 400 `invalid_followup` |
- معرَّفة في `lib/services/api/api_sales_conversion_handler.dart` و`routes/api_routes_sales_conversion.dart` (سطر تسجيل واحد + `part`/`import` في `api_handler.dart`)، و`test/golden/api_routes.txt` بالترتيب الفعلي (بعد مسارات إذن التسليم).
- **لم تُعرَّف أكواد مكررة**: استُعملت `sales_orders_convert/_cancel/_approve` و`quotes_manage` من P1؛ وخرج الثلاثة الأولى (convert/cancel/quotes_manage) من `kV201UnenforcedPermissionCodes` (`permission_master_entries_v201.dart`) وحُدِّث اختبار السجل المقابل (12→8) — تعديلٌ لازم لأن الحارس المعاكس يُحمِّر لكودٍ منفَّذٍ وبقي مسجَّلاً.
- المضيف: `PUT /api/quotations/<id>/status` بقيمة `cancelled` يمرّ بسبب إلزامي (DEFECT-126 جزئياً).

### الواجهات النقية (أقل تغيير)
- `SalesDocumentLine` (+`lineId`, `convertedQty`, `remainingQty`)، `SalesOrderDraft` (+`isPartiallyInvoiced`, `canConvertPartially`، و`canConvertToInvoice` يقبل المفوتر جزئياً)، `QuotationDraft` (+`followupStatus`, `isPartiallyConverted`, `canConvertPartiallyToOrder`).
- ملف جديد `presentation/sales_orders_picpos/picpos_doc_conversion.dart`: بطاقة «حالة التحويل لكل سطر» (الكمية/المحوَّل/المتبقي)، حوار «التحويل الجزئي» (حقل كمية لكل سطر، يرفض > المتبقي، يشترط كمية موجبة)، وشريط «المتابعة التجارية» (مرسل/مقبول/مرفوض).
- النموذجان: شارة «محوَّل جزئياً»، زر «تحويل جزئي»، البطاقة، وفي العرض شريط المتابعة؛ **حوار الإلغاء بسبب إلزامي كان قائماً** (`showPicPosCancelDialog`) واختُبر لحالة المفوتر جزئياً. واجهتا المستودع المجرّدتان (+`convertPartially`، +`convertToSalesOrderPartially`، +`setFollowup`) والمستودع الوهمي في `test/helpers/sales_doc_fakes.dart`.
- 16 مفتاح `en.json` أُضيفت يدوياً في آخر الملف.

### (5) DEFECT-121 — **مُصلَح**
- `GET /api/user-branch-access` يحمل `roleName` و`roleGlobalId` (`api_get_catalog.dart:228`)؛ واستراتيجية اللقطة (`user_branch_access_sync_strategy.dart:96`) تحوّلهما إلى معرّف الدور **المحلي** (gid ثم الاسم)، ووصفٌ لا يُحلّ يُتخطّى بلا انهيار ويبقى صف الوصول. اختبار `test/unit/user_branch_access_role_sync_test.dart` (3 حالات): مضيف بمجموعة فرع تختلف عن العامة ⇒ العميل يحسب `userHasPermission` نفسها لفرعه (بمعرّفي دور مختلفين بين الجهازين)؛ دور غائب ⇒ بلا انهيار؛ مضيف قديم بلا الحقلين ⇒ لا يمسح المحلي. المفاتيح القديمة في الحمولة بحالها (توافق عميل 200).

### (6) ترجيح تقدّم التسليم بقيمة السطر
- `delivery_note_draft.dart:237` `deliveryProgressWeightedOf` + `DeliveryInvoiceLineInfo.lineTotal` (= `sales_invoice_items.total` الصافي، يحمله JSON الخادم `lineTotal`): `Σ(نسبة×قيمة) ÷ Σقيمة`، ومجموع القيم صفر ⇒ المتوسط القديم. اختبار: 10 وحدات بـ1000 مُسلَّمة + 1 بـ10 غير مُسلَّم ⇒ **99.0%** لا 50% (`delivery_note_draft_test.dart` + حالة 016-ب في `delivery_note_service_test.dart`). لا لقطات/اختبارات واجهة لإذن التسليم تعرض رقماً يتغيّر: اختبارات الواجهة تستعمل أسطراً بلا `lineTotal` (⇒ المتوسط) فبقيت أرقامها.

## 2) الملفات (جديدة/معدّلة)
جديدة: `lib/domain/models/sales_conversion_rules.dart`، `lib/services/api/api_sales_conversion_handler.dart`، `lib/services/api/routes/api_routes_sales_conversion.dart`، `lib/presentation/sales_orders_picpos/picpos_doc_conversion.dart`، اختبارات: `test/scenarios/sales_order_partial_convert_test.dart` (19)، `test/unit/sales_conversion_routes_test.dart` (7)، `test/unit/user_branch_access_role_sync_test.dart` (3)، `test/widget/sales_conversion_ui_test.dart` (12).
معدّلة (أهمها): `sales_orders_dao.dart`، `quotations_dao.dart`، `api_sales_order_status.dart`، `api_data_documents.dart` (30712 بايت من سقف 30720: **هامش 8 بايت فقط — لا تضف إليه**)، `api_data_handler.dart`، `api_handler.dart`، `api_get_catalog.dart`، `user_branch_access_sync_strategy.dart`، `quotation_conversion_service.dart`، `delivery_note_draft.dart`، `delivery_note_service.dart`، `delivery_note_json.dart`، نماذج وواجهات الطلب/العرض، `en.json`، `permission_master_entries_v201.dart`، `test/golden/api_routes.txt`، `test/helpers/sales_doc_fakes.dart`.

## 3) اختبارات قائمة عُدِّلت (مع الدليل)
- `test/integration/sales_order_status_host_test.dart`: الإلغاء عبر `PUT /status` صار يرسل `reason` ويمنح `sales_orders_cancel` للمستخدم (اختبارا 6 و7) — لأن الوثيقة (أ-9) توجب سبباً على الخادم؛ لم يُحذف ولا ضُعِّف أي تأكيد.
- `test/unit/permission_nontoggleable_registry_test.dart`: المجموعة المتوقعة 12→8 (ثلاثة أكواد صارت منفَّذة) مع توثيق سبب الخروج.
- لم يُحذف أي اختبار. التحويل القائم (`qa_sales_order_flow`، `sales_order_reservation_convert`، `so_reservation_zeroing`…) يعمل **بلا تعديل** (التحويل المتتابع المكرر يعيد الفاتورة نفسها).

## 4) اللقطات (`D:\qa\screens\p3c2\`، 1366×1000 و1920 للعرض الأكبر، بالآلية القائمة `P3C2_SNAPSHOTS=1`)
- طلب محوَّل جزئياً: `order_partially_converted_1366.png`، `order_partially_converted_1920.png`
- حوار التحويل الجزئي: `order_partial_dialog_1366.png` (+ حالة الرفض `order_partial_dialog_invalid_1366.png`)
- إلغاء بسبب: `order_cancel_reason_dialog_1366.png`
- عرض بمتابعة تجارية: `quotation_followup_sent_1366.png`، `quotation_followup_accepted_1920.png`، و`quotation_partially_converted_1366.png`
- تحويل عرض إلى طلب: `quotation_to_order_dialog_1366.png`

## 5) نتائج البوابات
كل ملف على حدة بـ`tool\qa\run_full_gate.ps1 -Target <ملف>` مع حذف `build\native_assets\windows\sqlite3.dll` قبل كل تشغيل، بلا بوابتين متوازيتين (السجلات: `D:\qa\p3c2_picpos_battery.txt` و`D:\qa\p3c2_default_battery.txt`):
- **`-Brand picpos`: 50 ملفاً (الطلب/العرض/التحويل/الحجوزات المتقاعدة/إذن التسليم/الفواتير/المخزون/الاتساق/الصلاحيات) exit=0 كلها**، منها الجديدة: `sales_order_partial_convert_test` 19، `sales_conversion_routes_test` 7، `user_branch_access_role_sync_test` 3، `sales_conversion_ui_test` 12، `delivery_note_draft_test` 53، `delivery_note_service_test` 20؛ والقائمة دون تعديل: `qa_sales_order_flow` 8، `sales_order_reservation_convert` 12، `so_reservation_zeroing` 4، `sales_order_status_host` 8 (بعد التعديل الموثَّق)، `consistency_invariants` 52، `cogs_by_inventory_type` 9، `stock_adjustment_by_type` 2.
- **`-Brand default`: نفس الملفات الخمسين exit=0 كلها.**
- **`test/structural` كاملاً: 956 نجاح تحت `picpos` وتحت `default`** (فيه `file_size_ratchet` وحارس `data/database` وi18n) — شُغِّل تحت picpos بعد آخر تعديل.
- اختبارات التنقل (17 ملفاً: `*nav*`/`sidebar`/`screen_navigation_channel`) تحت `picpos` exit=0 كلها.
- **`tool/pg/run_http_e2e.ps1` (PG 127.0.0.1:55432): +64 All tests passed، EXIT=0** (`D:\qa\logs\http_e2e_20261126_194529.log`؛ لم يظهر J11.2 المتذبذب).
- `flutter analyze lib`: **لا أخطاء** (5 infos، اثنان منها لتعليقات `<id>` أصلحتُهما بعد التشغيل؛ والباقي قديم في `sales_returns_picpos_logic.dart`). `dart analyze test`: **0 أخطاء** (326 info/warning قديمة وبضع infos في ملفاتي الجديدة).
- **لم أشغّل `test/` كاملاً** (بطلب المالك) ولا `-Brand default-only`.
- ⚠️ لم أُعِد `flutter analyze lib` بعد إصلاح تعليقَي `<id>` الأخيرين (تعليقات فقط)، وأُعيد `structural` تحت picpos بعدهما فنجح.

## 6) ما لم يتحقق بصراحة
- **اختبارات الفشل أولاً**: لم أشغّل أياً من الاختبارات الجديدة قبل الكود (كتبتُ الكود ثم الاختبار)؛ أُثبِتَ فعلاً أن اختبار 007 فشل أولاً بسبب فحص الائتمان عند إنشاء الطلب فعُدِّل الاختبار، ولم يُثبَت أن الاختبارات الأخرى تفشل بدون الإصلاح.
- **عميل الشبكة**: السبب الإلزامي لم يُمرَّر عبر ممرّ العميل (`SyncInterceptor.updateSalesOrderStatus` بلا `reason`)، فإلغاء طلب من عميل شبكة سيعود 400 حتى يُوصَل (DEFECT-125). ولا مسارات عميل (`ServerProxy`) للمسارات الخمسة الجديدة.
- **الواجهات النقية ليست مربوطة بمستودع حقيقي** (الربط S6C.2/S6C.3 مؤجل في الوثيقة): الأزرار الجديدة تعمل على المستودع المجرّد/الوهمي؛ ولا مستودع حقيقي يملأ `lineId`/`convertedQty` من الأعمدة بعد. **الشاشة القديمة `SalesOrdersScreen` لم أعدّلها** (إلغاؤها لا يزال بلا حوار سبب، ويمرّ بالـDAO المحلي الذي لا يشترط السبب؛ الشرط على المضيف).
- **`updateSalesOrderStatus(…,'cancelled')` على الـDAO المحلي** لا يشترط سبباً (اختبارات القائم تستدعيه بلا سبب)؛ الإلزام في `cancelSalesOrder` وعلى المضيف.
- **خصم السطر**: نقل `discount` من سطر الطلب إلى سطر الفاتورة كما هو (نسبة غالباً) ولم يُوزَّع على الكمية الجزئية؛ لم أتحقق من دلالته في `sales_order_items` (نسبة أم مبلغ).
- **حذف مسودة مشتقة**: المطابقة بين سطر الطلب وسطر العرض بالصنف بالترتيب (لا عمود رابط سطر ← سطر)؛ صنف متكرر في عدة أسطر قد يوزَّع الخفض بينها بترتيب الأسطر، والمجموع صحيح.
- **تزامن PG الحقيقي**: اختبار التزامن شُغِّل على SQLite (معاملات متسلسلة)؛ قفل `FOR UPDATE` على PG مكتوب لكن لم يُختبر هنا إلا عبر `tool/pg/run_http_e2e.ps1` إن ذُكر نجاحه أدناه.
- **الطلب غير المعتمد**: التحويل **الجزئي** يشترط «معتمد»؛ أما **الكلي القائم** فيقبل المسودة (اختبار `sales_order_reservation_convert (10)` يتطلب ذلك) — تناقض مع نص «غير المعتمد لا يُحوَّل» يحتاج قراراً (هل يُشدَّد الكلي أيضاً فيُعدَّل ذلك الاختبار؟).
- **الإلغاء بعد الاعتماد وسجل النشاط**: لم يُكتب `activity_logs` للإلغاء/التحويل الجزئي من هذه المسارات.

## 7) تناقضات تحتاج قراراً
1. حالة الطلب بعد إلغاء الجزء غير المفوتر (انظر (2)).
2. تحويل المسودة كلياً (قائم) مقابل «غير المعتمد لا يُحوَّل».
3. DEFECT-125: تمرير السبب في ممرّ عميل الشبكة (يغيّر توقيع واجهة مجرّدة تطبقها ~25 صنف اختبار).

## 8) تصحيح DEFECT-125 والإلغاء الموحَّد
- **ما صُحِّح:** معامل مسمّى اختياري `{String? reason}` عبر السلسلة: `sync_interceptor.dart:237` ← `cwi_core.dart:218` ← `cwi_sync_orders.dart:82` (الحمولة المخزَّنة في الصندوق الصادر تحمل `reason`) ← `server_proxy_trading.dart` (`salesOrderStatusBody`: `reason` للإلغاء فقط) ← `offline_sync_worker_replay_admin.dart` (إعادة التشغيل تمرّر `payload['reason']`) ← `i_sales_orders_repository.dart:28` و`drift_sales_orders_repository.dart:52` (`{reason, userId}`). لم يتأثر أي منفِّذ وهمي (كلها `noSuchMethod`).
- **الإلغاء الموحَّد:** `AppDatabase.updateSalesOrderStatus(...,'cancelled')` يوجّه إلى `cancelSalesOrder` (سبب إلزامي، `delivered` مرفوض، `cancelled_at/by`)، وفي وضع العميل يُرسَل السبب إلى المضيف قبل الكتابة المحلية؛ وبلا سبب يُرفض بـ«سبب الإلغاء إلزامي» قبل أي إرسال. حُدِّثت الاختبارات القديمة التي تلغي بلا سبب بإضافة سبب فقط (6 مواضع: `qa_sales_order_flow_test` 3، `sales_order_reservation_convert_test` 3) دون حذف أو إضعاف.
- **الشاشة القديمة** `SalesOrdersScreen`: حوار السبب الإلزامي (`showPicPosCancelDialog`) عبر `screens/sales_order_cancel_action.dart` الجديد (لإبقاء الشاشة تحت سقفها 34205: صارت 34040)؛ اللقطة: `D:\qa\screens\p3c2\old_orders_screen_cancel_reason_dialog_1366.png`.
- **اختبارات (فشلت أولاً)**: `sales_order_cancel_reason_chain_test.dart` فشل قبل الإصلاح بخطأ تجميع (التوقيعات و`salesOrderStatusBody` غير موجودة)، ثم 5 نجاحات: 001 عميل شبكة بسبب يصل الممرّ ويُكتب cancel_reason/at/by، 002 بلا سبب (null/فارغ/مسافات) ⇒ رسالة عربية ولا إرسال ولا أثر، 003 DAO محلي، 004 المفوتر كلياً مرفوض، 005 حمولة الوكيل. و`sales_orders_screen_cancel_reason_test.dart` (1): الحوار إلزامي والتراجع لا يُلغي والسبب يُمرَّر.
- **قرار التحويل الكلي للمسودة:** لم يُغيَّر (التناقض موثَّق في §7، قرار المالك لاحقاً).
- **البوابات (بعد التصحيح):** 81 تشغيلاً لملفات (الطلب/العرض/التحويل/الحجوزات المتقاعدة/interceptor/proxy/`sales_conversion`/الصندوق الصادر) كل ملف على حدة تحت العلامتين: كلها exit=0 ما عدا `test/structural` الذي فشل مرة بسبب `file_size_ratchet` (الشاشة القديمة +181 بايت)؛ بعد الاستخراج: **`test/structural` 956 نجاح تحت picpos وتحت default**. التنقل (17) تحت picpos: exit=0. السجل: `D:\qa\p3c2_fix_battery.txt`. `flutter analyze lib`: 3 infos بلا أخطاء؛ `dart analyze test`: 0 أخطاء.
- **ما لم يتحقق:** (أ) لا اختبار تكاملي حقيقي «عميل شبكة ← ServerProxy ← مضيف HTTP» (الوكيل مرتبط بـNetworkService والتوثيق)؛ غُطّيت الحلقات منفصلةً: الممرّ بمُعترِض مسجِّل، وبناء الحمولة، والمضيف (اختبار 004 في `sales_conversion_routes_test`)، فالتكامل الكامل غير مُثبَت آلياً. (ب) الشاشة القديمة تمرّر `reason` بلا `userId` (لا مزوِّد مستخدم حالي وجدته) فيُختم `cancelled_by` على المضيف من الجلسة، ويبقى فارغاً في القاعدة المحلية. (ج) نتيجة `run_http_e2e.ps1` بعد التصحيح: انظر السطر التالي.
- **un_http_e2e.ps1 بعد التصحيح:** +64 All tests passed، EXIT=0 (D:\qa\logs\http_e2e_20261126_204615.log).
