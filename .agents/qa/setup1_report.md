# SETUP-1 — تقرير المسار `lane/setup1` (الأساس `00be8353f`)

بلا مخطط ولا pubspec، وبلا commit/push.

## 1) تنصيب «مطعم» يُخفي الطاولات

**السبب:** `featureFlagsProvider` يشتق `posTables` من `industry_mode`، ومعالج التشغيل الأول لم يكن يكتبه.

**الإصلاح:**
- `industryModeForSetup` في `industry_tables_policy.dart`: الطاولات مختارة ⇒ `restaurant`، وإلا `supermarket`. يُكتب في الحالتين كي لا تبقى طاولات مطعم سابق عند إعادة المعالج كسوبر ماركت. لا توجد حزمة «كافيه» في المعالج.
- المستقل: `runExtras`. الرئيسي: `ServerSetupWriter` (قاعدة الخادم) و`writeHqLocalBootSettings` (النسخة المحلية).
- الفرع والمرآة لا يكتبان؛ يستلمان المفتاح بالمزامنة. أضيف `industry_mode` إلى `rehydrateRuntimeConfigCache`، وإلا بقيت الطاولات مخفية على الجهاز الفرعي حتى إعادة التشغيل.
- تنصيبة قائمة: `services/setup/industry_mode_backfill.dart` يُستدعى من `main.dart` قبل تحميل الكاش (ليس على العميل/المرآة). يملأ `restaurant` فقط إذا `setup_completed=true` و`feature.pos.tables=true` و`industry_mode` غائب.

**أثر `industry_mode` على غير الطاولات:**
- الباركود: `pos_barcode_input` يقرأ `industryMode` من `PosController` لا من الإعداد، و`setIndustryMode` بلا مستدعٍ. لا أثر.
- `IndustryModeStrategy`: لا يستورده أي ملف. لا أثر.
- طباعة تذكرة المطبخ من البيع السريع: تصير مشغّلة افتراضياً للمطعم ذي الطاولات (قاعدة LITE-2b ف-6 القائمة).
- التوصيل: في غير «لايت» لا أثر.

**ملاحظات تحتاج قرار المالك (لم أغيّرها):**
- في «لايت» يحكم `industry_mode` التوصيلَ: مطعم «طاولات فقط» يظهر له التوصيل الآن رغم اختياره، ومطعم «سفري وتوصيل فقط» لا يظهر له التوصيل (كما كان قبل الإصلاح).
- مطعم «سفري وتوصيل فقط» يبقى `supermarket`: لا تذكرة مطبخ من البيع السريع (كما كان). فصل «مطعم» عن «طاولات» قرار منفصل.
- تنصيبة اختارت ملف مطعم من المعالج القديم ولا تحمل `feature.pos.tables=true` لا يشملها الملء التلقائي.

## 2) «استثناء من قفل التصنيف» لا يُحفظ

- محلياً: `updateProductFromEntity` صار يكتب `isLocked`.
- العميل: `ProductsController.updateProduct` لم يكن يرسله؛ يرسله الآن **فقط حين يتغير**، كي لا تطمس قيمة قديمة قيمة الخادم ولا يُطلب `products_lock` لتعديل عادي.
- الخادم: `PUT /api/products` كان يتجاهله؛ يحفظه الآن، وتغييره يتطلب `products_lock` (403 بلا أي كتابة).
- الصلاحية المحلية القائمة (`_requireLockPermissionIfChanged`) كما هي.
- حدود: موافقة المدير لمستخدم بلا أي منح لا تكفي على الخادم (سياسة الخادم القائمة)؛ ومسار الـupsert حين لا يوجد الصنف على الخادم (`postProduct`) لا يقرأ `isLocked`.

## 3) تغطية `own.isNotEmpty`

حالة جديدة في `safe1_user_drawer_cases.dart`: وردية كاشير بافتتاحي 100 بلا أي حركة منه، المدير يسحب 30 من صندوقه ⇒ المتوقع 70، ويُخزَّن `expectedCash=70` عند الإقفال.

مع الطفرة (`if (own.isNotEmpty && shift.id < 0)`) سقطت: `Expected: Set:[5]  Actual: Set:[]`. أُعيد الملف وبصمته قبل الطفرة وبعد الإعادة واحدة:
`CB18F00E7C6EBD78187FC8F768A44AE69F8486092318CF443BEBF1601041C55D`.

## فشل أولاً (قبل الإصلاح)

`D:\qa\logs\setup1_red.log`: ‏19 ناجح و13 ساقط (اختبارات العيبين 1 و2 وحالة الصندوق تحت الطفرة، وملف الملء التلقائي لا يُصرَّف لغياب الدالة).

## ملفات `lib/presentation/screens/**` المعدّلة

- `first_run/first_run_finish.dart`
- `first_run/first_run_finish_server.dart`

## الفحوص

SQLite مع SQLCipher، ‏`--timeout=8x`، السجلات `D:\qa\logs\setup1_green_{1,2,3}.log`:

| الدفعة | ناجح | متخطّى | ساقط |
|---|---|---|---|
| المتأثرة 1 (83 ملفاً) | 490 | 22 | 1 |
| المتأثرة 2 (83 ملفاً) | 622 | 0 | 0 |
| `test/structural` | 1266 | 6 | 0 |

المتأثرة: كل ملف اسمه يطابق `first_run|setup|industry|product|shift|safe1`، مع `lite2b_lite_delivery` و`quick_sale_kitchen` و`edition_config_not_writable` و`permission_audit` و`permission_enforcement` (عدا `golden`).

**الساقط الوحيد (سابق، لم أصلحه):** `permission_enforcement_coverage_test` — ‏`tables_discount` ما زال في `knownUnenforced` بينما صار منفَّذاً في `api_routes_tables.dart` (من `ab17db13b`). لا يمسّه diff هذا المسار. الإصلاح: حذف السطر من `permission_enforcement_registry.dart`.

PostgreSQL (`run_full_gate.ps1`، حاوية الاختبار وقاعدة مؤقتة): ‏`first_run_industry_mode_pg_test` و`safe1_user_drawer_pg_test` و`first_run_hq_pg_test` — ‏16 ناجح، 0 ساقط، 0 متخطّى. السجل `D:\qa\logs\full_gate_picpos_20261227_092812.log`.

- `dart analyze lib test`: ‏0 أخطاء. تحذيرات ومعلومات قائمة في ملفات أخرى؛ ولا أخطاء ولا تحذيرات في `lib`.
- `verify_delivery.ps1 -Base 00be8353f`: ‏`FAIL=0`. احتاج `-Fix` لإرجاع LF (الـcheckout بـ`core.autocrlf=true`). التحذير: عمليات dart شغّالة وقت الفحص.
- بعد تشغيل الاختبارات تغيّر فقط: نهايات الأسطر، وتعليق في `permission_audit_invariants_test.dart` (صار قوله إن الـAPI يتجاهل `isLocked` خاطئاً)، وحذف استيراد زائد من `product_lock_exemption_test.dart`. لم أُعد تشغيل هذين الملفين.
- لم أشغّل: البوابة الكاملة، `golden`، `http_e2e`، ولا تجربة يدوية على التطبيق المبني. استدعاء الملء التلقائي من `main.dart` مثبت بفحص المصدر، لا بإقلاع فعلي.
