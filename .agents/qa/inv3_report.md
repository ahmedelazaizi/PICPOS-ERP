# تقرير SEC-3 (inv3): المخزون والميزان وطلبات التوصيل

الشجرة: `D:\PICPOS-lanes\inv3` (فرع `lane/inv3`، الأساس `da56c751`). لا commit. لا مخطط/Drift/`build_runner`/`pubspec.yaml`/`packages/**`/`mobile*/**`، ولا رمز صلاحية جديد، ولا ملف مجمَّد.

## الخلاصة
| البند | الحالة |
|---|---|
| (1) فصل الأرصدة عن الحركات على المضيف (`/api/inventory-balances`، `/api/stock-movements`، `sync/pull`، جداول الويب) | منفَّذ ومختبَر |
| (1) نطاق فرع+مستودع على الواجهات البرمجية | منفَّذ ومختبَر. **شاشات سطح المكتب المحلية والتقارير وبطاقة الصنف: لم تُقيَّد بالمستودع** (انظر «لم يتحقق») |
| (2) الميزان: حراسة كل عملية | منفَّذ في طبقة المستودع/الخدمة المحلية (لا مسار للميزان على المضيف) |
| (2) نطاق فرع الجهاز بلا عمود | منفَّذ عبر مفتاح إعداد `scale_device_branch_<id>`؛ **«يلزم مخطط»** للعمود الحقيقي |
| (3) التوصيل | `pos_delivery` على الخادم عند وسم البيع، وحارس تغيير الحالة بنطاق الفرع. لا شاشة ولا مسار لطلبات التوصيل أصلاً |
| (4) الأدوار الافتراضية | بذور+قوالب (انظر القسم أدناه) |
| **عائق** | إخراج `stock_view`/`stock_audit`/`products_scale_upload`/`delivery_view` من `nonToggleable` يلزمه تعديل `packages/picpos_permissions` (محظور عليّ) — انظر «ما يلزم قراراً» |

## ما وجدتُه (يؤكد/يخالف التحليل)
1. **يؤكد**: `api_get_documents.dart:248-261,293-306` بلا فحص صلاحية، ونطاقه فرعٌ واحد.
2. **يخالف في الموضع**: الرمزان `stock_view` و`products_scale_upload` ليسا في `permission_codes.dart:929/951` «كرموز غير مفعّلة» بل ضمن `nonToggleable` (خريطة أسباب «مغطّى بـ…»)، وهي **مولَّدة** من سجل `packages/picpos_permissions` (اختبار `perm_registry_generated_in_sync_test`). ومصفوفة الصلاحيات واجهة تستبعد كل ما في `nonToggleable` (`permissions_matrix_picpos.dart:165`, `permissions_management_widget.dart:177,823`).
3. **يخالف**: حركات المخزون على الويب (`web_table_policy.dart`) كانت تُفتح بثمانية رموز منها `inventory_view`، وكل مفتاح مخزون يفتح الأرصدة والحركات معاً. وجداول الويب (`/webdb`) بلا تصفية صفوف أصلاً.
4. **يؤكد**: لا مسار ميزان على المضيف؛ العمليات محلية ولا فحص داخلها (`scale_logic_picpos.dart`, `drift_scale_repository.dart`). ترحيل الأصناف يمرّ أيضاً من `categories_picpos_screen.dart:1194` ومن `product_search_header.dart:361` (**مجمَّد**) مباشرة إلى `LabelScaleService.uploadPLUItems`.
5. **يؤكد**: `label_scales` بلا عمود فرع (`scale_tables.dart:9-39`). وبادئات الباركود تُكتب أيضاً عبر `POST /api/settings` بـ`settings_edit` وحدها.
6. **يخالف**: لا مسار تغيير حالة طلب توصيل في الإنتاج؛ `updateSalesDeliveryStatus` (`sales_mutations_dao.dart:1129`) بلا مستدعٍ إلا الاختبارات. و`pos_delivery` كان على العميل فقط (`picpos_cart_permissions.dart:324`).
7. `getWarehouseScopeForUser` يعيد `{}` لغير المميَّز بلا تخصيص مستودع؛ قرار المالك 2026-08-04 (`inventory_providers.dart`) أن ذلك لا يمنع على جهاز مستقل.

## ما غُيّر
**المضيف (القراءة)** — ملف جديد `lib/services/api/stock_read_guard.dart`:
- `GET /api/inventory-balances` ← `inventory_view`؛ `GET /api/stock-movements` ← `stock_view`؛ كلٌّ بنطاق **فرع∩مستودع** (`getWarehouseScopeForUser`؛ مستودعات في فروع شتى تُضمّ ما دامت ضمن فروعه). بلا هوية جلسة: السلوك السابق (صفر صفوف).
- `GET /api/sync/pull?table=stock_movements`: `stock_view` + شرط `warehouse_id IN`.
- `web_table_policy.dart`: `stock_movements` ← `stock_view` وحده؛ ولم يعد `stock_view` يفتح الأرصدة (جدول `warehouses` مرجع للاثنين).
- `POST /api/inventory/adjust`: المستودع المحسوم يُفحص على مستودعات/فروع المستخدم (403 `warehouse_scope`) بدل أخذ الفرع من الجسم.
- سطح المكتب: شاشة «حركة المخزون» وعنصر قائمتها ← `stock_view` (`nav_inventory_items.dart`)، وأُعيد توليد `assets/assistant/kb.json` (مرساة المساعد).

**الميزان** — `lib/services/scale_access_guard.dart`:
- تعريف/تعديل/حذف/تفعيل الأجهزة ← `settings_scale` (`DriftScaleRepository`).
- ترحيل الأصناف ← `products_scale_upload` (في `ScaleProtocolHandler.upload` وفي المستودع) — يغطي الشاشات القديمة والمجمَّدة دون لمسها.
- مسح الذاكرة ← الرمزان معاً + سطر تدقيق `scale_clear_memory`.
- بادئات الباركود (`scale_weight_prefix/price/fallback`) ← `settings_scale` + **نطاق الشركة كلها** (مميَّز أو يملك كل الفروع): محلياً في `SettingsRepositoryImpl.saveSetting` وعلى المضيف كمجموعة حساسة جديدة `scale_barcode` في `sensitive_settings_guard.dart` (الاختبار الحالي `sec1_host_enforcement_test` عُدّل ليقبلها).
- نطاق الجهاز: `scale_device_branch_<id>`=فرع؛ جهاز مربوط لا يمسه إلا من يملك فرعه؛ غير المربوط يبقى كما كان. (لا واجهة لتعيين الربط بعد.)

**التوصيل**:
- `POST /api/sales`: بيع يحمل `deliveryCompanyId`/`courierId`/حالة غير منتهية ← `pos_delivery` (وُضع في `enforceSalePaymentPermissions` لأن `api_sales_handler.dart` عند سقفه).
- `lib/services/delivery_order_guard.dart`: `changeStatus` بـ`delivery_courier_manage` + نطاق فرع الفاتورة. **اخترتُ `delivery_courier_manage` لعدم وجود رمز أقرب؛ الرمز المقترح `delivery_orders_status_change` مؤجَّل مع الميزة — قرار للشركة.** الدالة الخام `updateSalesDeliveryStatus` تبقى بلا حارس (ملف DAO عند سقفه) لكن لا مستدعي لها.
- عرض شركات/مناديب التوصيل: يبقى `delivery_view|manage|courier_manage` على الويب (قائم)؛ لم أحجب قراءة المرجع المحلية لأن نقطة البيع تحتاجها.

## الأدوار الافتراضية (بالضبط)
- **كسبت `stock_view`**: «مخزني»، «مشرف مخزن»، «مدير فرع»، «محاسب متقدم»، «مدير مخزون» (كلها كانت تحمل `inventory_view`) — في بذور `database_seeder_permissions.dart` (عدا «مشرف مخزن» فهو مُنشأ من المصفوفة) وفي `role_grant_matrix.dart`. «مدير النظام» يأخذه بالمنح الشامل.
- **«موظف مخزن» (عدّاد/مستلم)**: لم يُمنح `stock_view` عمداً؛ **يفقد** رؤية حركات المخزون على الويب/المضيف، وعملُه على الهاتف (`/api/m1/wh/*` بـ`inventory_view`) لم يتغير.
- **لا دور افتراضي غير المدير** يحمل `settings_scale` أو `products_scale_upload` أو `delivery_*` أو يحمل التصدير→الترحيل: فلا أحد يفقد ترحيل الميزان/التوصيل بالتفعيل (مغطّى باختبار). «كاشير» يحتفظ بـ`pos_delivery`.
- **أثر الترقية**: تغيّرت بصمة المصفوفة (`f5a4e9ae…`→`6572bdd3…`) ⇒ `grantMissingDefaultsOnce` تعمل مرة على كل تنصيب قائم عند الإقلاع وتعيد منح ما ينقص **كل** الأدوار الافتراضية (ليس `stock_view` وحده) فتدوس أي نزع صريح سابق للمشغّل (سلوك موثَّق في الخدمة). أُجري التحديث بقرار صريح كما يشترط اختبار البصمة.
- أُعيد التقاط `perm_behavior_snapshot.txt` (تغيّرت 1006 سطراً بسبب إزاحة معرّفات صفوف البذر بعد إدراج `stock_view`)، وحُدّثت أعداد `perm_registry_grant_fingerprint_test` (مخزني 25، مشرف 11، مدير فرع 63، محاسب متقدم 20، مدير مخزون 32) وسقف `permission_literal_guard_test` (399→404، 578→583).

## قبل / بعد
- قبل: أي حامل توكن جلسة يقرأ كل أرصدة/حركات فرعه بلا صلاحية؛ الويب يفتح الحركات بـ`inventory_view`؛ الميزان: `settings_scale` تفتح كل شيء؛ `deliveryStatus` يُوسم بـ`sales_create`.
- بعد: كما فوق؛ مستخدم فرع ب يرى ب فقط؛ تخصيص مستودع يقيّد القراءة.

## الاختبارات
جديدة (22 اختباراً، تنجح): `test/integration/sec3_stock_reads_scope_test.dart` (10) و`test/integration/sec3_scale_delivery_roles_test.dart` (12): رفض بلا الصلاحية، قبول بها، فصل الأرصدة/الحركات (الاتجاهان)، فرع ب لا يرى أ، مستودع واحد، مستودعات في فرعين، sync/pull، سياسة الويب، تسوية خارج النطاق، كل عملية ميزان، ربط الجهاز بفرع، `POST /api/settings`، `pos_delivery`، تغيير الحالة، والأدوار الافتراضية (بذور+قالب).
معدَّلة بسبب تغيير مقصود: `api_branch_scope_residual2_test` (منح الأدوار الرمزين لتبقى تقيس النطاق)، `sec1_host_enforcement_test` (مجموعة `scale_barcode`)، `warehouse_role_grants_test` (مشرف مخزن + `stock_view`)، واختبارات البصمة/اللقطة/الحرفيات.
المنفَّذ: `test/structural` كاملاً (1197 ✓)؛ 125 ملف اختبار مرتبط بالمفاتيح (`stock_movements`, `scale`, `delivery`, `role_grant_matrix`, `database_seeder`, `web_table_policy`، …) في ثلاث دفعات — تنجح بعد التعديلات أعلاه (دفعة أولى أظهرت فشل `sqlite_sync_stamp_triggers_test` مرة واحدة في تشغيل متتابع وجاز في إعادة التشغيل المنفردة؛ لم أحقق سببه). `dart analyze lib` و`dart analyze test`: 0 أخطاء. `verify_delivery.ps1` بلا `-Fix`: FAIL=0 (بعد تحويل 20 ملفاً يدوياً إلى LF).
**لم أشغّل** `test/integration_pg` (تحتاج PostgreSQL، خارج نطاق التعديل) ولا اختبارات `device_lab/http_e2e/e2e_fleet/qa_e2e`.

### الطفرات (SHA-256 يطابق الأصل بعد كل طفرة)
| الطفرة | الملف | قُتلت؟ |
|---|---|---|
| M1 حذف فحص الصلاحية في القراءتين | `stock_read_guard.dart` (698F9018…) | نعم |
| M2 إلغاء نطاق المستودع | نفسه | نعم |
| M3 حركات الويب تُفتح برمز الأرصدة | `web_table_policy.dart` (5E20F8AF…) | نعم |
| M4 مسح الذاكرة برمز واحد | `scale_access_guard.dart` (4AEEFE14…) | نعم |
| M5 بادئات بلا نطاق الشركة | نفسه | نعم |
| M6 بلا فحص `pos_delivery` | `server_delivery_guard.dart` (C93ADCA7…) | نعم |
| M7 بلا نطاق فرع للتوصيل | `delivery_order_guard.dart` (6A28C281…) | نعم |
| M8 حذف `stock_view` من بذرة «مدير مخزون» | `database_seeder_permissions.dart` (DC6B0DA2…) | **لا** — الإقلاع يُرمّم المنح من المصفوفة (`GRANT-SELFHEAL`) فالأثر النهائي واحد؛ التحقق من توافق البذرة والمصفوفة يتم بـ`role_grant_matrix_seeder_agreement_test` الذي نجح |
(وقعت طفرة ملغاة أولى بخطأ ترجمة وتركت `stock_read_guard.dart` معدَّلاً لحظياً؛ استُعيد وتحقق SHA يطابق قبل المتابعة.)

## ما لم يتحقق / يلزم قراراً
1. **يلزم تعديل `packages/picpos_permissions`** (سجل المصدر + `dart run tool/gen_permission_codes.dart`): إخراج `stock_view` و`stock_audit` و`products_scale_upload` و`delivery_view` من `nonToggleable`. حتى ذلك الحين تفرض الأكوادُ لكن **لا يمكن منحها لدور مخصَّص من مصفوفة الصلاحيات** (تُمنح فقط للأدوار الافتراضية/المدير عبر البذور). دور مخصَّص كان يرى الحركات بـ`inventory_view` يفقدها بلا طريق لاستعادتها من الواجهة.
2. **«يلزم مخطط»**: عمود `branch_id` في `label_scales` وتخزين آمن لكلمة مرور FTP (`scale_tables.dart:35-36` ما زالت نصاً صريحاً ومحمَّلة إلى نافذة التعديل). لا واجهة لتعيين `scale_device_branch_<id>`.
3. **قرار تصميم**: غياب تخصيص مستودع (`{}`) لمستخدم غير مميَّز يُبقي حصر الفرع فقط (سلوك ما قبل SEC-3) ولا يقفل مغلقاً — لو أردتم إقفاله على الأجهزة الفرعية كما في `allWarehousesProvider` فهو سطر واحد في `StockReadGuard.allowedWarehouses`، لكنه يحجب مدراء الفروع الذين لم تُخصَّص لهم مستودعات.
4. **لم يُقيَّد بالمستودع**: شاشات سطح المكتب المحلية (الأرصدة، بطاقة الصنف، التقارير، `report_builder`) تقرأ قاعدتها المحلية — والشاشات المجمَّدة؛ وجداول `/webdb` الخام بلا تصفية صفوف؛ وقراءات `/api/products` (`currentStock` إجمالي) و`/api/user-warehouse-access`.
5. **لم يُنفَّذ**: اعتماد الجرد على الكمبيوتر بـ`stock_adjust_approve` (العيب 303، `inventory_dao.dart:1107`) — خارج بنود المهمة المذكورة؛ وإخفاء `ftpPassword` عن نافذة التعديل (شاشة غير مجمَّدة لكنها خارج مهمتي)؛ ووجهة التحويل تبقى مفتوحة بقرار ق-10.
6. لا مسار تغيير حالة/قائمة طلبات توصيل على المضيف ولا شاشة (ميزة لاحقة) — فُعِّلت الحراسة على ما هو قائم فقط. الميزان الحقيقي والهاتف لم يُجرَّبا.
7. حادثة عملية: كتبتُ بالخطأ تعديلاً على ملفين في `D:\PICPOS-ERP` (`web_table_policy.dart`, `scale_protocols.dart`) بسبب مسار نسبي في .NET، وعكستُه فوراً بحرفه؛ التحقق: `git diff --stat` لهما فارغ هناك. تغييرات أخرى في تلك الشجرة (ملفات غير متتبَّعة وPDF معدَّل) ليست مني.
8. تنبيه تداخل مع المسارين الآخرين: عدّلتُ `sensitive_settings_guard.dart` (مجموعة بآخر القائمة) و`server_payment_permission_guard.dart` و`api_data_handler.dart`/`api_handler.dart` (سطر import) — قد يتقاطع دمجها مع `tax2`.

---

## تصحيح بعد المراجعة

**المطلوب:** إخراج `stock_view` و`stock_audit` و`delivery_view` و`products_scale_upload` من `nonToggleable` (استثناء مأذون من حظر `packages/**` بأضيق نطاق).

**ما فُعل**
- حُذف الحقلان `nonToggleableOrder` و`nonToggleableReason` فقط من مدخلات الرموز الأربعة في `packages/picpos_permissions/lib/src/data/permission_entries_2.dart` (`products_scale_upload`) و`_3.dart` (`delivery_view`) و`_6.dart` (`stock_view`, `stock_audit`). لم يتغير `legacyCode` ولا الاسم ولا الفئة ولا `critical`. لم أعد ترقيم `nonToggleableOrder` للبقية: الفرز يعتمد `compareTo` فلا يشترط اتصالاً، وبقي `perm_registry_generated_in_sync_test` أخضر.
- `dart run tool/gen_permission_codes.dart` ثم `--check` (exit 0). الملف المولَّد الوحيد المتغيّر: `lib/core/permissions/permission_codes.dart` (−4 أسطر، المدخلات الأربعة من خريطة `nonToggleable`). `perm.dart` لم يتغير (لا ثابت يُضاف أو يُزال). أُعيد توليد `assets/assistant/kb.json` عبر `tool/gen_assistant_kb.dart`.
- `permission_nontoggleable_registry_test.dart`: العدد ٤٢ → ٣٨ (٤٢ ناقص الأربعة المفعَّلة) مع تعليل في التعليق ورسالة الفشل، وأُضيف تأكيد صريح أن الأربعة ليست في `nonToggleable`. لم يُضعَّف أي اختبار. `permission_audit_invariants_test` لا يثبّت عدداً وبقي كما هو.
- **اكتُشف فجوة إنفاذ حقيقية** كشفها `permission_enforcement_coverage_test` / `permission_audit_invariants_test` بعد الإخراج: `delivery_view` بلا إنفاذ في `lib/` غير سياسة الويب. فأُضيف إنفاذ فعلي: سحب جدولَي `delivery_companies` و`couriers` عبر `/api/sync/pull` يتطلب `delivery_view` أو `delivery_manage` أو `delivery_courier_manage` أو `pos_delivery` (الأخير لأن نقطة البيع تحتاجهما)؛ بلا هوية جلسة لا يُفحص (التزويد الأول). الكود في `server_delivery_guard.dart` (`requireDeliveryDefinitionsRead`) وسطر الاستدعاء في `api_get_sync_pull.dart` واستيراد في `api_handler.dart`. بعد ذلك نجح الاختباران.
- **تحفظ صريح على `stock_audit`**: صار قابلاً للمنح ومحسوباً مُنفَّذاً عند الاختبارين عبر سياسة الويب فقط؛ **لم أضف** حارس «فتح جلسة جرد بدل العرض» الذي تصفه المصفوفة (تنفيذه في شاشة الجرد المجمَّدة/الـDAO عند السقف). يبقى مفتاحاً غير مكتمل الوظيفة: يلزم قرار/دفعة.

**التحقق من منح الأدوار المخصَّصة**
- widget: `test/widget/picpos_permissions_matrix_test.dart` يتحقق أن الرموز الأربعة ليست في `nonToggleable` وأن أسماءها تظهر في المصفوفة (أُضيفت للمعطيات الاختبارية).
- المضيف: `sec3_stock_reads_scope_test.dart` «دور مخصَّص مُنح stock_view يرى الحركات، ومن لم يُمنح لا يراها» (200 مقابل 403)، و`sec3_scale_delivery_roles_test.dart` لتعريفات التوصيل (بلا رمز 403؛ `delivery_view` أو `pos_delivery` 200).

**ملاحظتان**
1. `delivery_courier_manage` استُعمل **مؤقتاً** لتغيير حالة طلب التوصيل (`DeliveryOrderGuard`). هذا قرار يحتاج تأكيد الشركة؛ الرمز الأنسب المقترح `delivery_orders_status_change` مؤجَّل مع ميزة طلبات التوصيل ولم أضفه (لا رمز جديد).
2. `sqlite_sync_stamp_triggers_test` منفرداً: نجح 3 من 3 تشغيلات متتابعة؛ ونجح كاملاً ضمن `test/integration_devices` (237 ✓). **فشل مرة أخرى** عند تشغيله ضمن دفعة كبيرة متوازية (الدفعة 0، 125 ملفاً) بنفس الخطأ السابق. لم يتغير فيه ولا في مساره شيء من عملي (يفتح ملف SQLite مؤقتاً خاصاً به ويُرقّيه من v196)، فأرجّح حساسيته للحمل/التوازي، **دون إثبات السبب الجذري**.

**الفحوص بعد التصحيح**
`dart analyze lib` و`dart analyze test`: 0 أخطاء. `test/structural` كاملاً: 1167 ✓. الدفعات الثلاث المرتبطة: ✓ عدا فشل الاختبار أعلاه في الدفعة 0 (نجح الباقي: 299+ ثم 627 و528 في الدفعتين الأخريين). `verify_delivery.ps1` بلا `-Fix`: FAIL=0 WARN=0. الـ`numstat` (LF، `--ignore-cr-at-eol`) يضم الآن `packages/picpos_permissions/lib/src/data/permission_entries_{2,3,6}.dart` (0/2، 0/2، 0/4) و`lib/core/permissions/permission_codes.dart` (0/4) و`assets/assistant/kb.json` (6/6).

**ملاحظة**: تشغيل `scale_barcode_label_pdf_test` يعدّل `docs/plans/scale_label_2026-11-03/scale_label_preview.pdf` (أثر جانبي للاختبار في شجرتي، ليس من التسليم) — لم أستعده امتثالاً لمنع الاستعادة؛ استبعدوه عند الدمج. لم أمسّ `tax2` ولا `D:\PICPOS-ERP`.
