**ملخّص: أُزيل منع الاعتماد الذاتي وفحصُ السقف عند الاعتماد وتمريرُ السبب (DEFECT-146 ملغى) بقرار الشركة؛ وبقي ختمُ `sales_orders.user_id` والدالةُ النقية `isSelfApproval` بلا توصيل، وأُغلق بابا `POST/PUT /api/quotations` (DEFECT-145)، وخريطةُ حالات العرض وصلاحيةُ `PUT …/status` كما سُلِّمت.**

# تقرير P5-أ (بعد التصحيحين وتعديل القائد الملزم)

الأساس `HEAD 0495197d`. لا build_runner ولا مولَّدات ولا جداول/`database.dart`/ترحيل، لا سقفٌ مرفوع، لا commit/push، لم أمسّ `commercial_papers_dao` ولا `cheque_receipt_service` ولا ملفات كشف الحساب ولا PDF المالك.

## 1) ما هو قائم الآن
### (أ) خريطة حالة العرض (من التسليم الأول، بلا تغيير)
- `lib/domain/models/quotation_flow.dart` (`quotationTransitionAllowed`)؛ المضيف `lib/services/api/data/api_quotation_status.dart` (404/400/409 `invalid_transition`، `approved`⇐`quotes_manage` بفرع المستند، `converted` بفاتورة مبيعات قائمة غير محذوفة، رفض الرابط مع غير converted، الإلغاء كما هو)؛ `putQuotationStatus` استدعاءٌ قصير؛ DAO المحلي `quotations_dao.dart:83-115` + الخريطة `:445`.
- الحالات الأربع المخزَّنة: draft/approved/converted/cancelled. `draft→converted` مسموح لأن المسار الحقيقي للتحويل المباشر وعميل 200 يدفعانه من مسودة (`quotation_conversion_service.dart:144`).

| من \ إلى | draft | approved | converted | cancelled |
|---|---|---|---|---|
| draft | = | ✔ quotes_manage | ✔ فاتورة قائمة | ✔ بسبب |
| approved | ✘ | = | ✔ فاتورة قائمة | ✔ بسبب |
| converted | ✘ | ✘ | = (نفس الفاتورة) | ✘ |
| cancelled | ✘ | ✘ | ✘ | = |

### (ب) إغلاق البابين الخلفيين (DEFECT-145 → مُصلَح)
**الدليل على ما يرسله العميل:** الإنشاء يرسل `draft` دائماً (`drift_quotations_repository.dart:114`، و`quotations_dao.dart:51` يمرّر `?? 'draft'`)؛ والتعديل الكامل يرسل حالةَ العرض الحالية نفسها (`drift_quotations_repository.dart:211` ← `quotations_dao.dart:162`)؛ ولا تنفيذ حقيقيّاً لـ«حفظ واعتماد» في lib. فالقاعدة:
- `POST /api/quotations`: `draft` أو غيابها فقط، وإلا **409 `invalid_initial_status`** ولا صف (`api_data_documents.dart` بعد فك الجسم مباشرةً). الحالة لا تُقرأ من الجسم بعدها.
- `PUT /api/quotations/<id>`: **`status` يُتجاهل كلياً** (لا رفض، كي لا يتعطل طابورُ عميلٍ أرسل حالةً قديمة)؛ تغييرُ الحالة بمسار `/status` وحده.
- لا سماح بـ`approved`/`converted` عند الإنشاء/التعديل، فلا حاجة لـ`quotes_manage` هناك.

### (ج) ما بقي من الاعتماد الذاتي
- **أُزيل** المنع من: المضيف (`api_sales_order_status.dart`)، DAO الطلب (`updateSalesOrderStatus`)، الواجهة القديمة (رسالة الرفض وحوار السبب)، ومعه تمريرُ السبب (`SyncInterceptor`/الوكيل/الاختبار 005 رجعت كما كانت حرفياً بلا فرق عن HEAD) ومفاتيح en.json الثلاثة (الملف مطابق لـHEAD).
- **بقي:** `lib/domain/models/self_approval.dart` (دوال نقية غير مستوردة، بتعليق يوثّق قرار م-14) واختباراتها `test/domain/self_approval_test.dart`؛ و**ختم `sales_orders.user_id` من الجلسة** (`api_data_documents.dart:~203` و`sales_orders_dao.dart:158` ومعامل `userId` في `ISalesOrdersRepository`/`DriftSalesOrdersRepository`، والشاشة القديمة تمرّره عند الإنشاء).
- أثر جانبي معلوم: تمرير `userId` من الشاشة عند الإنشاء يفعّل بوابة `overrideCreditLimit` عند إنشاء الطلب لمن يملكها صراحةً (كانت تتلقى `null`).

### (د) السقف الائتماني عند الاعتماد
- أُزيل فحص `enforceCreditLimit` من `changeSalesOrderStatusOnHost` (وأُزيل استيراده؛ الملف 4787→4166 بايتاً). فحصُ السقف عند ترحيل الفاتورة (`createSalesInvoice`) لم يُمسّ.

## 2) الاختبارات المحوَّلة (لا حذف، بالدليل)
| الملف | كان | صار |
|---|---|---|
| `test/unit/sales_order_self_approval_dao_test.dart` (9→4) | 9 اختبارات تثبت المنع والاستثناء والسجل | 4 تثبت أن المنشئ (عادي أو مدير) **يعتمد بصلاحيته** بلا سجل استثناء، وأن `createSalesOrder` يختم المنشئ |
| `test/integration/sales_order_self_approval_host_test.dart` (8→6) | 403/409 `self_approval_forbidden` | 200 للمنشئ العادي والمدير؛ 403 بلا صلاحية الاعتماد (الصلاحية هي الحارس)؛ مستخدم آخر 200؛ **اعتماد يتجاوز السقف ⇒ 200**؛ وختم `user_id` من الجلسة |
| `test/widget/sales_orders_screen_self_approval_test.dart` (3→2) | رسالة رفض وحوار سبب | استدعاء مباشر بلا حوار ولا رسالة (عادي ومدير) |
| `test/unit/sales_conversion_routes_test.dart` 007 | 409 `credit_limit_exceeded` عند اعتماد 1500>1000 | اعتماد 1500 ⇒ **200**؛ ثم `POST /convert` للطلب نفسه ⇒ **409 `credit_limit_exceeded`** (فحص ترحيل الفاتورة قائم) |
| `test/integration/sales_order_status_host_test.dart` | (عدّلتُه في التسليم الأول ليكون المنشئ آخر) | **أُعيد حرفياً كما في HEAD** وهو يمرّ (المنشئ = المعتمِد) |
- اختبارُ سلسلة سبب الاعتماد الذاتي (الذي أضفتُه في التصحيح الأول) حُذف لأنه جديدٌ من عملي ويثبت سلوكاً ألغاه القرار؛ لا اختبارَ قائماً قبل P5-أ حُذف.

## 3) الاختبارات الحاسمة (البابان الخلفيان) — القديم/الجديد
`test/integration/quotation_status_host_test.dart` (HTTP حقيقي، 20 اختباراً):
- **الجديد: 20/20.**
- **بطفرة** تعيد كتابة الحالة من الجسم في POST وPUT (استُعيد الملف ببصمة مطابقة): **16 نجح / 4 فشل**: 016 POST approved متوقَّع 409 فعلي **200**؛ 017 POST converted+رابط 409⇐**200**؛ 019 PUT approved على مسودة: متوقَّع `draft` فعلي `approved`؛ 020 PUT على معتمد: متوقَّع `approved` فعلي `converted`.
- 018: عميل 200 بحمولته الحقيقية (draft أو بلا حالة) ⇒ 200 والحالة draft.
- (من التسليم الأول) `PUT …/status` القديم: 6 نجح/9 فشل (200 بدل 403، 500 بدل 400…)؛ وطفرة تعطيل الانتقال: 13 نجح/2 فشل.

## 4) الأحجام (بايت LF)
`api_data_documents.dart` 30266→**29972 (−294)**؛ `sales_orders_screen.dart` 33313→**33152 (−161)** (السقف 34205)؛ `api_sales_order_status.dart` 4787→4166؛ `sales_orders_dao.dart` 26738→26947؛ `quotations_dao.dart` 18291→19969؛ جديدة: `quotation_flow.dart`، `self_approval.dart`، `api_quotation_status.dart`. (سقفُ `api_data_documents` كان 454 بايتاً لا 8.)

## 5) سلوك عملاء 200
التحويل المباشر (`converted` + رابط فاتورة حقيقية من مسودة أو معتمد، بـ`sales_edit`) ⇒ 200؛ إعادة الإرسال بنفس الفاتورة ⇒ 200 بلا تغيير. عميل ينشئ/يعدّل عرضاً بحمولته الحقيقية يعمل. يُرفض ما كان يُكتب بلا تحقق (اعتماد بلا `quotes_manage`، انتقال خارج الخريطة، converted بلا فاتورة، حالة ابتدائية غير draft). اعتماد طلب البيع والسقف: لا تغيير على العميل (لا reason ولا فحص سقف عند الاعتماد).

## 6) التحقق (البوابة الرسمية، كل ملف على حدة، حذف sqlite3.dll قبل كل تشغيل، سجلات `D:\qa\p5a\` و`D:\qa\logs\`)
- **picpos:** 52 ملفاً (الجديدة/المعدَّلة + عروض/طلبات/تحويل/صلاحيات/أدوار/إذن التسليم + `client_write_pre_init_buffer` + `offline_sync_worker_journal_dispatch`) + `test/structural` كاملاً (**966**): كلها نجحت. DAO الاعتماد الذاتي وhttp e2e: انظر أدناه.
- **default:** 16 ملفاً ذا صلة + `test/structural` (**966**): كلها نجحت.
- لم أجد ملفات باسم `cwi_*` ولا `server_proxy*` في `test/` (الموجود: `client_write_*` و`offline_sync_worker_*` وسلسلة `sales_order_cancel_reason_chain` التي تغطي الممرّ والوكيل) — ذُكر بصدق.
- لم أشغّل الجولة الكاملة `test/` (تشغّلها أنت).

## 7) ما لم يتحقق
- نتائج `run_http_e2e.ps1` و`flutter analyze lib` و`dart analyze test` بعد التصحيح: تُلحَق أدناه فور اكتمالها (انظر آخر الملف).
- لم أشغّل كل الملفات ذات الصلة تحت default، بل ما يمسّ الشيفرة المعدَّلة.
- DEFECT-144 (حذف العرض ماديّ) باقٍ للمالك. DEFECT-146 ملغى بقرار الشركة.
- حين يُبنى محرك الموافقات: `self_approval.dart` جاهز، ويلزم توصيله وإعادة اعتبار سلسلة السبب للعميل الشبكي.

## 8) ملحق: نتائج ما كان معلَّقاً
- `sales_order_self_approval_dao_test` تحت picpos: **4/4** (default: 4/4).
- `tool/pg/run_http_e2e.ps1` (بلا `-ProjectRoot`): **+63 نجح / 1 فشل**: `J11.2 a sale rung on the cashier appears on the manager device…` (الصنف «صنف أ» غير متوفر في أي مستودع عند بيع الكاشير — هو J11.2 المتذبذب المعروف ولا صلة له بالعروض/الطلبات). السجل `D:\qa\logs\http_e2e_20261128_115335.log`. (التشغيل السابق قبل التصحيح: 64/64.) لم أعد التشغيل (19 دقيقة).
- `flutter analyze lib`: **3 info فقط** (قائمة سابقاً، لا في ملفاتي)، بلا أخطاء ولا تحذيرات.
- `dart analyze test`: **0 أخطاء** (331 ملاحظة/تحذير؛ الزيادة 3 عن السابق ملاحظات `info` أسلوبية في اختباراتي مثل `use_null_aware_elements` في `quotation_status_host_test.dart`).