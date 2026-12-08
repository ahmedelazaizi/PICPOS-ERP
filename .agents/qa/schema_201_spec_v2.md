# وثيقة مخطط Drift 201 المجمَّع: وثيقة مغلقة — النسخة 2

> **قاعدة الإغلاق: لا يُضاف عمود أو جدول بعد هذه النقطة؛ أي إضافة تكلّف دورة build_runner ثانية وتحتاج موافقة المالك.**
> **تاريخ الإغلاق:** 2026-11-24. **ما يُجمَّد بالإغلاق:** الأعمدة والجداول المعرَّفة في Drift (الأرقام في «الحجم النهائي» أدناه). ما يبقى مفتوحاً بعد الإغلاق كود أو اعتماد محاسبي لا يمسّ الأعمدة (الملحق أ، و«أسئلة ما زالت مفتوحة» في آخر الوثيقة).
> **الأساس:** ردّ الشركة الرابع (`D:\qa\company_reply_4\reply.txt` الأسطر 83-94، و-1 إلى و-11)، وتقرير [schema_201_v2_decision_report.md](<schema_201_v2_decision_report.md>)، وقرارات المالك المحسومة 2026-11-24 (م-1 وم-3 وم-6 وم-7 وو-8 الملزم من الشركة). **سجل كل تغيير وتعارض:** [schema_201_spec_v2_changelog.md](<schema_201_spec_v2_changelog.md>).
> **هذه الوثيقة تقوم بذاتها.** النسخة 1 ([schema_201_spec.md](<schema_201_spec.md>)) مرجع تاريخي فقط ولا يُرجَع إليها لتنفيذ شيء. لم تُعدَّل النسخة 1 ولا سجلها.
> **النوع:** تصميم فقط. لم يُعدَّل كود، ولم يُشغَّل flutter ولا PG ولا الهاتف ولا build_runner ولا أي اختبار.
> **الشجرة وقت الكتابة:** HEAD `566fbd1d`، `schemaVersion` = 200 و`kMaxSupportedSchemaVersion` = 200 [قرأت `database.dart:677`، `schema_version_limit.dart:7`]، وفوقها ملفات معدَّلة غير ملتزمة من جلسات أخرى (إزالة الحجز وإصلاح سند الصرف) لم تُمسّ.

**قرارات المالك الملزمة (2026-11-24) المطبَّقة في هذه النسخة:**

| # | القرار | أثره على المخطط |
|---|---|---|
| م-1 | دورتا توليد: **201** (المستندات والأذون والتحويل الجزئي ومنح الصلاحيات الفردية لكل فرع) ثم **202** (محرك سير العمل والمرفقات الموسَّعة). تُسلَّم المستندات قبل 202 | لا جداول سير عمل في 201 (الملحق ب) |
| م-3 | «المدير المالي» يتبع **فروعه المربوطة** فقط. مدير النظام يبقى عاماً لكل الفروع | لا عمود. خطوة بيانات في الترحيل (§9-أ الخطوة 6) وتعديل كود (الملحق أ-10) |
| م-6 | الجهة المزدوجة (عميل ومورد) = **صفّان** في `parties` | **لا عمود** (لا `parties.supplier_account_id`) |
| م-7 | التحويل الجزئي للعرض **عبر طلب البيع فقط**؛ التحويل المباشر عرض ← فاتورة يبقى كلياً برابطه القائم | **لا** `sales_invoices.quotation_id` |
| و-8 | **ملزم من الشركة (مؤكَّد مرتين):** صلاحيات فردية لكل مستخدم ولكل فرع | جدول `user_branch_permissions` (13 عموداً) وعمود `user_branch_access.role_id` |

**ما تغيّر عن النسخة 1** (التفصيل الجدولي في changelog):

- **جدولان يسقطان:** `customer_advances` و`customer_advance_movements` (37 عموداً). العربون سند قبض على حساب العميل العام، لا جدول تخصيص (أ-4 ثم و-5 وو-11).
- **جدول يُضاف:** `user_branch_permissions` (13 عموداً)، وعمود `user_branch_access.role_id`.
- **`delivery_notes`:** يسقط `prep_status` و`approved_at` و`approved_by` (حالتان فقط)، ويُضاف `delivered_by`. `status` بقيمتين `not_delivered`/`delivered` بـCHECK. الإلغاء أعمدة مستقلة وليس حالة ثالثة.
- **`delivery_note_items`:** `delivered_qty` يصير `qty`، وCHECK `qty > 0`.
- **التحويل الجزئي:** `sales_invoices.sales_order_id` و`original_invoice_id`، و`sales_orders.quotation_id`، و`sales_order_items.invoiced_qty`، و`quotation_items.converted_qty`. يسقط `quotations.converted_to_sales_order_id` (رابط مفرد لا يسع التحويل الجزئي).
- **الإلغاء:** `cancelled_at/by` على الطلب والعرض (كانت خارج النسخة 1). **المتابعة التجارية:** `quotations.followup_status`.
- **يسقط `sales_order_items.reserved_qty`** (لا حجز).
- **الصلاحيات:** تسقط أكواد `customer_advances_*` و`delivery_notes_approve/manage` (لم تدخل الكود أصلاً)، وتُضاف أكواد الإصدار والتأكيد والإلغاء وغيرها (§8).
- **الترحيل:** تسقط خطوتا إنشاء جداول السلف ونسخ العرابين. تُضاف خطوتا جدول المنح وربط «المدير المالي» بفروعه.
- **إسقاط جداول الحجوزات:** الشرط 2 يُعاد تعريفه على قيود النقل (§7).
- **الأرقام:** 4 جداول و106 أعمدة ← **3 جداول و89 عموداً** (§0).

**وسوم الدليل:**
- **[قرأت]** فتحته وقرأته بنفسي في جلسة كتابة هذه الوثيقة.
- **[قارئ]** نقله قارئ مساعد أو التقرير بمرجع ملف:سطر ولم أُعِد فتحه.
- **[سابق]** منقول من النسخة 1 أو من `company_reply3_impact_analysis.md` أو من تقريرَي الإصلاح، ولم أُعِد التحقق منه.
- **[استنتجت]** مبني على ما سبق، لم يُختبر.
- **[لم أتحقق]** يحتاج تأكيداً في الجلسة المنفِّذة.

---

## 0) الخلاصة: تصحيحات الكود والحجم النهائي

### 0-أ تصحيحات تحكم التصميم (ما وُجد في الكود فغيّر المخطط أو منع كسراً)

| # | ما وُجد | الأثر على 201 |
|---|---|---|
| F1 | المندوب موجود على الفاتورة كعمود خام `sales_invoices.rep_employee_id` (مع `route_id`) منذ v185، يُختم من مسار العميل، وتقرؤه العمولات [قرأت `distribution_model_schema.dart:19-25,41-46`] | **لا يُضاف `sales_rep_id`.** الاختيار في الفاتورة يكتب الختم القائم عبر `stampDocumentRep(explicit:)`. الختم لا يُستبدل (COALESCE) |
| F2 | `sales_invoices.order_number` موجود ويعني «رقم الطلب اليومي» للمطاعم [قرأت `sales_purchase_tables.dart`] | لا يُستعمل الاسم لرقم طلب البيع. الرابط الجديد `sales_order_id` (§4) |
| F3 | ترتيب السحب: `sales_invoices` ثم `sales_orders` ثم `quotations`، و`employees` في الطبقة 6. `_upsertRow` يسجّل فشل الصف في سجل إعادة المحاولة: تُحجز علامة الجدول ويُعاد خمس مرات بفاصل 30 ثانية ثم رسالة ميتة في `sync_conflict_log` [سابق `delta_pull_service.dart:1213-1222`] | أي FK من جدول في الطبقة 3 إلى `employees`، أو من `sales_invoices` إلى `sales_orders`، **يجمّد علامة الجدول على العميل**. لذلك أعمدة المندوب والروابط المنطقية الجديدة (`sales_order_id` و`original_invoice_id` و`quotation_id` و`cancelled_by`) **بلا FK** |
| F4 | `quotations` يُسحب بعد `sales_orders` | `sales_orders.quotation_id` بلا FK (الأب يُسحب بعد الابن). ويسقط `quotations.converted_to_sales_order_id` |
| F5 | تعديل فاتورة المبيعات يحذف أسطرها ويعيد إدراجها بمعرّفات جديدة [سابق `sales_invoice_edit_dao.dart:180-202`] | `delivery_note_items.invoice_item_id` **بلا FK**. ومع و-2 (منع التعديل بإعداد) يبقى العمود بلا FK لأن السياسة بإعداد |
| F6 | الترحيلات v159 وv161 وv162 تستعمل أصناف Drift للحجوزات مباشرة؛ وعند كل إقلاع `ensureReservationPartiesSchema()`؛ وفهرس الحجز في `onCreate` وفي `ensureSchemaDefaults`. تنصيبة 201 جديدة بلا جداول حجز **تفشل في الإقلاع** لأن «no such table» غير متسامَح [سابق، وقرأت `database_startup.dart:49`] | تعديلات §7-أ إلزامية لإزالة الأصناف |
| F7 | `sales_order_items` و`quotation_items` بلا `unit_name` ولا `quantity_in_base` بخلاف أسطر الفاتورة [سابق] | يُضافان (§5، §6) |
| F8 | `lan_paired_devices` لا يحفظ مخطط الجهاز المعلَن [سابق] | عمود خام `last_client_schema` (لا Drift) لشرط الإسقاط 3 |
| F10 | حدود حجم الملفات (`file_size_ratchet`): `sales_purchase_tables.dart` على خط الأساس بالضبط، و`database.dart` على بُعد بايت واحد، و`role_grant_matrix.dart` 29674 من 30720 [سابق، قياس 2026-11-23] | استخراج قبل الإضافة (§11). **لم يُعَد القياس** في هذه الوثيقة |
| F13 | `POST /api/bookings/apply-deposit` يرد 410 `bookings_retired` دائماً [سابق `api_data_operations.dart:349-350`] | يبقى بديلاً لا يُحذف (§10) |
| **F14** (جديد) | **نموذج الصلاحيات اليوم بلا بُعد فرع:** `userHasPermission(userId, code)` و`getUserPermissionCodes(userId)` يقرآن دور المستخدم وحده [قرأت `permissions_dao.dart:218-296`]، والدور المكتوب بالاسم `مدير النظام` يتجاوز كل غير الحرج [قرأت `:211-215,235-242`] | و-8 يمسّ المحلِّل نفسه لا الجدول وحده (الملحق أ-12) |
| **F15** (جديد) | وصول كل الفروع مكتوب بالاسم في الكود: المستخدم 1 أو دور `مدير النظام` أو `مدير مالي` [قرأت `user_dao.dart:565-571`]. ومن عداهم بلا صفوف `user_branch_access` **يُرفض (fail closed)** [قرأت تعليق `:561-564`] | م-3: يُحذف `مدير مالي` من التجاوز، ويلزم ربط القائمين بفروعهم في الترحيل (§9-أ الخطوة 6) |
| **F16** (جديد) | `user_branch_access`: مفتاحه `(user_id, branch_id)`، **بلا أعمدة مزامنة ولا `id`**، وليس في قوائم السحب العام (delta). يُنقل **لقطةً كاملة** بمسار `/api/user-branch-access` [قرأت `auth_tables.dart:100-106`، `user_branch_access_sync_strategy.dart`] واستراتيجيتها تقرأ `userId` و`branchId` فقط وتحوّل `branchId` بـ`branchGlobalId` | `role_id` يُضاف خاماً عليها بلا أعمدة مزامنة. حمولة اللقطة تحتاج حقلاً للمجموعة (§3-ب) |
| **F17** (جديد) | الدور مرتَّب قبل لقطة الوصول في `buildSyncTiers`: `RoleSyncStrategy` (:66) ثم `UserSyncStrategy` (:76) ثم `UserBranchAccessSyncStrategy` (:85)، والأدوار لا تُحذف صلباً (لا `delete(roles)` في الكود) [قرأت `sync_tiers.dart`، وبحث `delete(roles)`: لا نتائج] | **FK من `user_branch_access.role_id` إلى `roles(id)` آمن** (حُسم هنا، وكان «لم أتحقق» في التقرير) |
| **F18** (جديد) | `DateTime` في Drift/SQLite يُخزَّن عدداً صحيحاً (ثوانٍ). سوابق `ALTER ... ADD COLUMN approved_at INTEGER` و`reopened_at INTEGER` في الشجرة [قرأت `database_startup.dart:206,223`، `epoch_3_v081_v093.dart:57,67`]، و`_dmNow()` بالثواني | أعمدة التاريخ المضافة بـ`ALTER` نوعها SQL `INTEGER` لا `DATETIME` (تصحيح لمسودة التقرير) |

### 0-ب الحجم النهائي للمخطط 201 (النسخة 2)

محسوب من جداول هذه الوثيقة، ويشمل `id` وأعمدة المزامنة الخمسة و`created_at` حيث وُجدت.

**الجداول الجديدة (3 جداول، 50 عموداً):**

| الجدول | الأعمدة | التفصيل |
|---|---|---|
| `delivery_notes` | **23** | 18 خاصة + 5 مزامنة |
| `delivery_note_items` | **14** | 9 خاصة (بلا `created_at`) + 5 مزامنة |
| `user_branch_permissions` | **13** | 8 خاصة + 5 مزامنة |
| **المجموع** | **50** | 23 + 14 + 13 |

**الأعمدة المضافة على جداول قائمة (39 عموداً):**

| الجدول | المضاف | الأعمدة |
|---|---|---|
| `sales_invoices` | **3** | `source`، `sales_order_id`، `original_invoice_id` |
| `sales_orders` | **17** | العشرة (`rep_employee_id`، `payment_method`، `currency_id`، `exchange_rate`، `price_list_id`، `delivery_address`، `delivery_terms`، `customer_ref`، `user_id`، `branch_id`) + `prices_include_tax`، `cancel_reason`، `approved_at`، `approved_by` + `quotation_id`، `cancelled_at`، `cancelled_by` |
| `sales_order_items` | **4** | `unit_name`، `quantity_in_base`، `line_no`، `invoiced_qty` |
| `quotations` | **11** | `currency_id`، `exchange_rate`، `branch_id`، `prices_valid_until_expiry`، `prices_include_tax`، `rep_employee_id`، `customer_ref`، `cancel_reason` + `followup_status`، `cancelled_at`، `cancelled_by` |
| `quotation_items` | **3** | `unit_name`، `quantity_in_base`، `converted_qty` |
| `user_branch_access` | **1** | `role_id` |
| **المجموع** | **39** | 3 + 17 + 4 + 11 + 3 + 1 |

**الإجمالي في Drift: 3 جداول جديدة و89 عموداً (50 + 39).**
- **إزالة خمسة أصناف حجوزات من Drift** (بلا تغيير عن النسخة 1).
- **عمود خام واحد خارج Drift:** `lan_paired_devices.last_client_schema`.
- **فهارس ونقل بيانات وصلاحيات** عبر SQL خام لا تحتاج توليداً.

**المطابقة مع النسخة 1 (تقسيم الفارق):** النسخة 1 = 4 جداول و106 أعمدة (76 + 30). النسخة 2 = 3 جداول و89 (50 + 39). الفارق −17.
- **يسقط 42:** `customer_advances` 19، و`customer_advance_movements` 18، و`sales_order_items.reserved_qty` 1، و`delivery_notes.prep_status` 1، و`delivery_notes.approved_at/by` 2، و`quotations.converted_to_sales_order_id` 1.
- **يُضاف 25:** 13 في الجدول الجديد `user_branch_permissions`، و1 في `delivery_notes` (`delivered_by`)، و11 على جداول قائمة (`sales_invoices` 2، `sales_orders` 3، `sales_order_items` 1، `quotations` 3، `quotation_items` 1، `user_branch_access` 1).
- 106 − 42 + 25 = **89**.

**مبدأ يخفف ضغط «الإغلاق»:** ما يحتاج `build_runner` هو **الجداول والأعمدة المعرَّفة في Drift** فقط. الفهارس الخام (`CREATE INDEX IF NOT EXISTS`) وأكواد الصلاحيات (بيانات `masterList`) والإعدادات والأعمدة الخام خارج Drift تُضاف لاحقاً بلا دورة ثانية، على نمط `distribution_model_schema.dart:5-6` [قرأت]. الإغلاق يجمّد **الأعمدة** وحدها.

---

## 1) أنماط مشتركة (تسري على كل الجداول الجديدة)

**أعمدة المزامنة الخمسة** (لا mixin، كل جدول يكتبها في مكانها):

| العمود | Drift | SQL (SQLite) | الافتراضي | ملاحظة |
|---|---|---|---|---|
| `global_id` | `text().nullable().unique()` | `TEXT UNIQUE` | NULL | UUIDv7. يُكتب عند الإدراج دائماً (`UuidV7.generate()`) |
| `last_modified_at` | `dateTime().nullable()` | `INTEGER` | NULL | يختمه مُشغِّل `<t>_bump_version` على SQLite ومُشغِّل PG |
| `deleted_at` | `dateTime().nullable()` | `INTEGER` | NULL | علامة حذف للمزامنة |
| `origin_client_id` | `text().nullable()` | `TEXT` | NULL | دور «الجهاز» (لا عمود `device_id`) |
| `row_version` | `integer().withDefault(const Constant(0))` | `INTEGER NOT NULL` | 0 | — |

- **`created_at`:** `dateTime().withDefault(currentDateAndTime)`، SQL `INTEGER NOT NULL DEFAULT (strftime('%s','now'))`.
- **`updated_at`:** **لا يُضاف** (نمط `SalesOrders` و`Quotations`)؛ `last_modified_at` يكفي [قرأت `quotation_tables.dart:24-29`].
- **المعرّف:** `integer().autoIncrement()()`، ويُسجَّل في `IdNamespaceService.namespacedTables` لأرضية المليار على العميل [قارئ `id_namespace_service.dart:36-48`؛ قرأت وجود `namespacedTables` في `:48`].
- **أنواع SQL:** `dateTime` ⇒ `INTEGER` (F18)؛ `bool` ⇒ `INTEGER NOT NULL DEFAULT 0|1`؛ `real` ⇒ `REAL`؛ `text` ⇒ `TEXT`. على PG تُنشأ الأعمدة بأنواع Drift من `_createAllForPostgres` والمطابقة، لا من عبارات `ALTER`.
- **CHECK:** عبر `customConstraints` على نمط `Bookings` [سابق `booking_tables.dart:212-217`]. **لا CHECK على الأعمدة المضافة بـ`ALTER`** (الإضافة لا تعيد بناء الجدول، فتتفاوت التنصيبة الجديدة عن المرقّاة)؛ القيم تُفرض في الكاتب ويثبتها اختبار. **ولا CHECK على قائمة قيم نصية في جدول مُزامَن** إلا دورة حياة مغلقة بنص الشركة: `delivery_notes.status` وحده (قيمة جديدة من مضيف أحدث تُرفض على عميل أقدم). **ما يُستثنى بقاعدة «ما يتعلق بتماسك صف جديد»:** CHECKات `delivery_notes` الأخرى والـ`qty > 0` تقع على جداول جديدة لا يعرفها عميل 200 أصلاً.
- **الفهارس:** العادية عبر `@TableIndex` فتصلها مطابقة PG. **الفريدة الجزئية** (`WHERE deleted_at IS NULL`) خام في `ensureSchemaV201()` على نمط v167 [سابق `epoch_3_v167_v173.dart:68-75`].
- **قاعدة المفاتيح الأجنبية:** FK الجدول الجديد مسموح فقط إلى جدول يُسحب **قبله** في `DeltaPullService.pullTables`، **ولا يقصّه الخادم بالفرع أضيق من الابن** (`_syncPullBranchColumn`)، **ولا يُحذف صلباً**. ما عدا ذلك عمود `integer` بمرجع منطقي. وأعمدة المندوب والروابط المنطقية على الجداول القائمة في الطبقة 3 **بلا FK**.
- **الوصول:** كل كود جديد يعمل عبر أصناف عادية فوق `AppDatabase` أو extensions داخل `part`. **لا `@DriftAccessor` جديد** (يحتاج دورة توليد ثانية).

---

## 2) سند (إذن) التسليم

**الملف الجديد:** `lib/data/database/tables/delivery_note_tables.dart` (part). لا تصادم أسماء: `delivery_tables.dart` يحوي `DeliveryCompanies` و`Couriers` فقط [سابق]. **ولا شيء بهذا الاسم في الشجرة اليوم** [قرأت: بحث `delivery_notes|DeliveryNotes` في `lib/data/database` لا يُظهر جدولاً].

**دورة الحياة (بنص الشركة، و-1):** يُصدَر الإذن من فاتورة (`not_delivered`) ثم يُؤكَّد تسليمه (`delivered`). **حالتان فقط.** إلغاء الإذن غير المسلَّم **ليس حالة ثالثة**: أعمدة `cancelled_at/by/reason` مستقلة، ويبقى `status = 'not_delivered'`. **لا تعديل بعد الإصدار** (الاستدعاء من الفاتورة فقط، والكميات تُحدَّد عند الإصدار). **لا أثر مالي أو مخزني للإذن** (و-3: الأثر عند ترحيل الفاتورة).

### 2-أ `delivery_notes` (23 عموداً)

| العمود | Drift | SQL | الافتراضي | القيود | المزامنة / ملاحظة القرار |
|---|---|---|---|---|---|
| `id` | `integer().autoIncrement()` | `INTEGER PK AUTOINCREMENT` | — | PK | `namespacedTables` |
| `note_number` | `text().withLength(max: 50)` | `TEXT NOT NULL` | — | NOT NULL؛ فريد جزئي خام `ux_delivery_notes_number` | `allocateDocumentNumber(prefix:'DO-', table:'delivery_notes', column:'note_number', width:7)` داخل معاملة الإصدار على المضيف [سابق `document_sequence_allocator.dart:121-141`]. والبادئة والنطاق من إعدادات الترقيم (الملحق أ-7). على العميل `peekDocumentNumber` ويخصّص الخادم |
| `note_date` | `dateTime()` | `INTEGER NOT NULL` | — | NOT NULL | تاريخ الإصدار |
| `invoice_id` | `integer().references(SalesInvoices, #id)` | `INTEGER NOT NULL REFERENCES sales_invoices(id)` | — | NOT NULL، FK | الفاتورة تُسحب قبله |
| `party_id` | `integer().nullable().references(Parties, #id)` | `INTEGER REFERENCES parties(id)` | NULL | FK | لقطة من الفاتورة. دمج الأطراف يعيد ربطه (`partyFkByTable`) |
| `warehouse_id` | `integer().references(Warehouses, #id)` | `INTEGER NOT NULL REFERENCES warehouses(id)` | — | NOT NULL، FK | لقطة **للفلترة وحصر المستودعات فقط**، ولا يُقرأ لأي حركة |
| `branch_id` | `integer().nullable().references(Branches, #id)` | `INTEGER REFERENCES branches(id)` | NULL | FK | من الفاتورة. **عليه تُفحص صلاحية الفرع** (§3) ويقصّ به الخادم السحب |
| `rep_employee_id` | `integer().nullable().references(Employees, #id)` | `INTEGER REFERENCES employees(id)` | NULL | FK | لقطة من ختم الفاتورة، غير قابلة للتحرير. لقائمة «أذوني» على الهاتف. FK مسموح لأن الجدول يُسحب بعد `employees` (§2-ج) |
| `status` | `text().withDefault(const Constant('not_delivered'))` | `TEXT NOT NULL DEFAULT 'not_delivered'` | `not_delivered` | CHECK `status IN ('not_delivered','delivered')` | دورة حياة مغلقة بنص الشركة (و-1)؛ الاستثناء الوحيد لقاعدة «لا CHECK على قائمة نصية» |
| `delivered_at` | `dateTime().nullable()` | `INTEGER` | NULL | CHECK `status <> 'delivered' OR delivered_at IS NOT NULL` | تاريخ التسليم الفعلي عند التأكيد (م-15 من النسخة 1). **لا `receiver_name`** |
| `delivered_by` **(جديد)** | `integer().nullable().references(Users, #id)` | `INTEGER REFERENCES users(id)` | NULL | FK | من أكّد التسليم. المصدر: «تأكيد التسليم وفق الصلاحيات» (`ans.txt:276`) وسجل المستخدم (`fin.txt:38`) |
| `notes` | `text().nullable()` | `TEXT` | NULL | — | «ملاحظات إذن التسليم». **يُكتب عند الإصدار فقط ثم يُجمَّد.** إظهاره قرار واجهة |
| `delivery_address` | `text().nullable()` | `TEXT` | NULL | — | قرار المالك 2026-11-22: عمود مستقل ولا يُدمج في `notes`. **يُكتب عند الإصدار فقط ثم يُجمَّد.** يُدفع ويُسحب مع بقية أعمدة الجدول |
| `user_id` | `integer().references(Users, #id)` | `INTEGER NOT NULL REFERENCES users(id)` | — | NOT NULL، FK | المُصدِر |
| `cancelled_at` | `dateTime().nullable()` | `INTEGER` | NULL | CHECK `cancelled_at IS NULL OR status = 'not_delivered'` | **الإلغاء ليس حالة ثالثة.** المسلَّم لا يُلغى |
| `cancelled_by` | `integer().nullable().references(Users, #id)` | `INTEGER REFERENCES users(id)` | NULL | FK | — |
| `cancel_reason` | `text().nullable()` | `TEXT` | NULL | CHECK `cancelled_at IS NULL OR cancel_reason IS NOT NULL` | سبب موثَّق إلزامي (و-1) |
| `created_at` | `dateTime().withDefault(currentDateAndTime)` | `INTEGER NOT NULL DEFAULT (strftime('%s','now'))` | الآن | — | — |
| الخمسة | §1 | §1 | §1 | §1 | — |

**الفهارس:**
- `@TableIndex`: `idx_delivery_notes_invoice(invoice_id)`، `idx_delivery_notes_date(note_date)`، `idx_delivery_notes_party(party_id)`.
- خام: `ux_delivery_notes_number` فريد جزئي `(note_number) WHERE deleted_at IS NULL`.

**لا مسار حذف للإذن.** `deleted_at` لأغراض المزامنة فقط.

### 2-ب `delivery_note_items` (14 عموداً)

| العمود | Drift | SQL | الافتراضي | القيود | ملاحظة القرار |
|---|---|---|---|---|---|
| `id` | `integer().autoIncrement()` | `INTEGER PK AUTOINCREMENT` | — | PK | `namespacedTables` |
| `note_id` | `integer().references(DeliveryNotes, #id)` | `INTEGER NOT NULL REFERENCES delivery_notes(id)` | — | NOT NULL، FK | الأب يُسحب قبله مباشرة |
| `invoice_item_id` | `integer()` **بلا FK** | `INTEGER NOT NULL` | — | NOT NULL | مرجع منطقي، يُعاد ربطه عبر `DeltaPullReconcile.parentFks`. **السبب (F5):** تعديل الفاتورة يحذف أسطرها صلباً والمفاتيح مفعّلة. الاعتماد على اللقطات المخزَّنة في الإذن |
| `product_id` | `integer().references(Products, #id)` | `INTEGER NOT NULL REFERENCES products(id)` | — | NOT NULL، FK | لقطة |
| `unit_name` | `text().nullable()` | `TEXT` | NULL | — | لقطة من سطر الفاتورة |
| `quantity_in_base` | `real().withDefault(const Constant(1.0))` | `REAL NOT NULL DEFAULT 1` | 1.0 | — | لقطة |
| `ordered_qty` | `real()` | `REAL NOT NULL` | — | NOT NULL | كمية سطر الفاتورة وقت الإصدار، للطباعة. **الحقيقة تُعاد حسابها** |
| `qty` (كان `delivered_qty`) | `real()` | `REAL NOT NULL` | — | CHECK `qty > 0` | كمية هذا الإذن. تُحدَّد عند الإصدار ولا تُعدَّل. الاسم تغيّر لأن الإذن قد لا يكون مسلَّماً، وليحجز الإذن المفتوح كميته |
| `sort_order` | `integer().withDefault(const Constant(0))` | `INTEGER NOT NULL DEFAULT 0` | 0 | — | — |
| الخمسة | §1 | §1 | §1 | §1 | لا `created_at` (على نمط `SalesInvoiceItems`) |

**الفهارس:** `@TableIndex idx_dni_note(note_id)`، `idx_dni_invoice_item(invoice_item_id)`. خام: `ux_dni_note_item` فريد جزئي `(note_id, invoice_item_id) WHERE deleted_at IS NULL`.

**الحساب (لا يُخزَّن). على المضيف داخل معاملة الإصدار وداخل معاملة التأكيد، مع `SELECT … FOR UPDATE` على صف الفاتورة على PG [استنتجت]:**
- **المطلوب** = كمية السطر − المرتجع المخصَّص له.
  - المرتجع يُحسب بالصنف وبالوحدة الأساسية لا بالسطر [سابق `sales_return_cap_dao.dart:7-46`].
  - قاعدة التخصيص: المرتجع الأساسي للصنف يوزَّع على أسطر الصنف نفسه بترتيب `sort_order` تصاعدياً ثم يُقسم على `quantity_in_base`.
- **المحسوب على الأذون** = Σ `qty` في أذون `cancelled_at IS NULL AND deleted_at IS NULL`، **مسلَّمة ومفتوحة معاً** (المفتوح يحجز كميته).
- **المتبقي** = `max(0, المطلوب − المحسوب)`.
- **الإصدار يُرفض إذا:** كانت الفاتورة ملغاة أو مرتجعاً (`sale_type='return'` أو `status='returned'`)، أو تجاوز أي `qty` المتبقي، أو لم يكن في الإذن سطر بكمية موجبة.
- **التأكيد يعيد الفحص** (قد يقع مردود بعد الإصدار) ويُرفض إن تجاوز المتبقي؛ **الحل إلغاء الإذن (بصلاحية وسبب) وإعادة إصدار.**
- **تقدّم التسليم للفاتورة** رقم مشتق (مسلَّم ÷ مطلوب)، لا حالة مخزَّنة.
- **«لا أثر مخزني ولا محاسبي أبداً»:** لا استدعاء لـ`adjustStock` ولا `createJournalEntry`. يحرسه اختبار حاسم: عدد صفوف `stock_movements` و`journal_entries` و`inventory_balances` قبل الإصدار والتأكيد والإلغاء وبعدها متساوٍ. ويُضاف `DO-` إلى استثناء التدقيق غير المالي [سابق `database_numbering.dart:252`].

**قاعدتان على الفاتورة (كود لا مخطط):** تُحكَمان بسياسة منع التعديل (الملحق أ-3): فاتورة لها إذن غير ملغى لا تُلغى ولا تُعدَّل أصلاً بعد و-2. وعند ضبط الإعداد على غير `locked` يبقى المنع قائماً لكل فاتورة عليها إذن غير ملغى (الرسالة: «ألغِ إذن التسليم أولاً»)، على سابقة المرتجع [سابق `sales_invoice_edit_dao.dart:130-135`].

### 2-ج المزامنة لإذن التسليم

- **الاستراتيجية:** لا استراتيجية جديدة في `buildSyncTiers` (الطبقات الست مصفوفات ثابتة). الجدولان «دلتا فقط» مثل `quotations` و`employees`، فلا يُمسّ ترتيب DEFECT-100 [سابق].
- **`pullTables`:** `delivery_notes` ثم `delivery_note_items` في **الطبقة 6**، بعد `employees` (:191 [قرأت بالبحث]) ومباشرةً بعد `rep_resources`. الآباء `sales_invoices` و`sales_invoice_items` و`users` و`warehouses` كلها قبلهما.
- **التسجيل في القوائم:**

| القائمة | الإضافة |
|---|---|
| `_syncHardenedTables` (`database.dart:683` [قرأت]) | الاثنان. يولّد مشغّلات الختم على SQLite وPG |
| `ApiHandlerSyncPullTables._syncPullTables` و`_transactionalPullTables` | الاثنان (`api_sync_pull_tables.dart`: `:17` و`:192` [قرأت بالبحث]) |
| `DeltaPullService.branchScopedPullTables` (`:308` [قرأت]) | الاثنان. بيانات عمل، وتساوٍ صارم مع الخادم |
| `deltaOnlyTables` (`:443` [قرأت]) | الاثنان. علامتهما المائية لا تُبذَر |
| `namespacedTables` (`id_namespace_service.dart:48`) | الاثنان |
| `web_table_policy` | `anyOf({'delivery_notes_view'})` |
| `DeltaPullReconcile.parentFks` | `delivery_notes{invoice_id→sales_invoices}`، `delivery_note_items{invoice_item_id→sales_invoice_items}` |
| `partyFkByTable` (`delta_pull_service.dart`) | `delivery_notes: party_id` |

- **لا** في `kFinancialSyncTables` (غير مالي) [قرأت `:36`].
- **`_syncPullBranchColumn`:** `'delivery_notes': 'branch_id'`، لأن `sales_invoices` مقصوص بالعمود نفسه. الصف بلا فرع يبقى مرئياً (`OR IS NULL`). أسطر الإذن بلا قصّ، كأسطر الفاتورة اليوم؛ والفحص الميداني لأثرها على عملاء الفروع بند في الملحق أ.
- **الكتابة على المضيف فقط:** لا صف في الصندوق الصادر. مسارات API (الملحق أ-12): `POST /api/delivery-notes` (إصدار)، `POST …/<id>/confirm`، `POST …/<id>/cancel`، `GET`. **لا `PUT`** (لا تعديل بعد الإصدار). وحالة إعادة في `offline_sync_worker_replay_*` لجدول `delivery_notes`، وإلا `StateError('Unknown sync table')` [سابق `offline_sync_worker_replay_admin.dart:383-392`].
- **PG:** `_createAllForPostgres` ينشئ الجدولين من Drift؛ والمطابقة تنشئ الناقص في المرقّى؛ والفهارس الخام من `ensureSchemaV201()`.
- **`server/` السحابي** (`picpos_cloud`، مخطط مستقل) **لا يُمسّ**. الإذن على هاتف المندوب رهن قناته (ش-2، الملحق ب).

---

## 3) صلاحيات فردية لكل مستخدم ولكل فرع (و-8، ملزم)

### 3-أ النموذج (مجموعة لكل فرع + منح ومنع فردي لكل فرع)

1. **المجموعة لكل فرع:** عمود `role_id` على `user_branch_access` القائم (مفتاحه `(user_id, branch_id)`، وهو «ربط المستخدم بفرع أو أكثر» نفسه [قرأت `auth_tables.dart:100-106`]). الفراغ = مجموعة المستخدم العامة `users.role_id`.
2. **الصلاحيات الفردية لكل فرع:** جدول `user_branch_permissions` (مستخدم × فرع × كود صلاحية × أثر `allow`/`deny`). **`branch_id = 0` يعني كل الفروع.**
3. **الصلاحية الفعلية للمستخدم U في الفرع B:**
   - المجموعة R = `user_branch_access(U,B).role_id`، وإلا `users.role_id`.
   - الأساس = `role_permissions(R)`.
   - يُضاف كل `allow` لـ(U,B) ولـ(U,0)، ويُطرح كل `deny` لهما. **المنع يغلب المنح.**
   - العمليات المالية الحرجة (`criticalFinancialOps`) تبقى بصف صريح حتى لمدير النظام، كما اليوم [قرأت `permissions_dao.dart:237-240`، `permission_codes.dart:1013-1020`].
4. **عند غياب الفرع** (استدعاء بلا فرع قابل للاشتقاق): المجموعة العامة `users.role_id` + صفوف `branch_id = 0` فقط [استنتجت]. وطلب كتابة بلا فرع قابل للاشتقاق يُفحص على فرع المستند نفسه.
5. **قاعدة بلا صفوف = السلوك الحالي.** `role_id` فارغ والجدول فارغ ⇒ لا تغيير. فالترحيل من نموذج المجموعة **بلا نقل بيانات**، وثابت اختباري: مجموعة أكواد كل مستخدم قبل الترقية = بعدها.
6. **مدير النظام (م-3):** عام لكل الفروع. و**«المدير المالي» يتبع فروعه المربوطة فقط** (يُحذف من تجاوز `isFullBranchAccessUser`، الملحق أ-10). ولا يغيّر هذا الدلالات أعلاه.

### 3-ب `user_branch_permissions` (جدول جديد، 13 عموداً)

**الملف:** `lib/data/database/tables/user_branch_permission_tables.dart` (part) [استنتجت: ملف مستقل لا يلمس `auth_tables.dart`].

| العمود | Drift | SQL | الافتراضي | القيود | المزامنة / ملاحظة القرار |
|---|---|---|---|---|---|
| `id` | `integer().autoIncrement()` | `INTEGER PK AUTOINCREMENT` | — | PK | `namespacedTables` |
| `user_id` | `integer().references(Users, #id)` | `INTEGER NOT NULL REFERENCES users(id)` | — | NOT NULL، FK | `users` يُسحب قبله (:92 [قرأت بالبحث])، ولا يُحذف صلباً (`deleted_at` موجود في `Users` [قرأت]؛ ولا `delete(users)` في الكود إلا تفريغ النظام `main.dart:716`) |
| `branch_id` | `integer().withDefault(const Constant(0))` **بلا FK** | `INTEGER NOT NULL DEFAULT 0` | `0` | NOT NULL | `0` = كل الفروع. بلا FK لأن الصفر ليس فرعاً، وليتفادى الفهرس الفريد مشكلة NULL |
| `permission_code` | `text().withLength(max: 100)` | `TEXT NOT NULL` | — | NOT NULL | الكود نصاً لا معرّف `permissions.id`: المعرّفات تختلف بين الأجهزة ومزامنة الأدوار تحلّ بالكود [قارئ `role_permission_sync_strategy.dart:77-90`]. `permissions.code` نص بلا حد في Drift [قرأت `auth_tables.dart`]؛ الحد 100 يُفحص في الكاتب |
| `effect` | `text().withDefault(const Constant('allow'))` | `TEXT NOT NULL DEFAULT 'allow'` | `allow` | **بلا CHECK** (تُفرض القيمتان `allow`/`deny` في الكاتب) | المنع يغلب |
| `granted_by` | `integer().nullable().references(Users, #id)` | `INTEGER REFERENCES users(id)` | NULL | FK | من منح أو منع |
| `reason` | `text().nullable()` | `TEXT` | NULL | — | توثيق التغيير |
| `created_at` | `dateTime().withDefault(currentDateAndTime)` | `INTEGER NOT NULL DEFAULT (strftime('%s','now'))` | الآن | — | الصف لا يُحذف صلباً (`deleted_at`)، فالجدول سجلّ نفسه |
| الخمسة | §1 | §1 | §1 | §1 | — |

**الفهارس:** `@TableIndex idx_ubp_user(user_id)`. خام: `ux_ubp_user_branch_code` فريد جزئي `(user_id, branch_id, permission_code) WHERE deleted_at IS NULL`.

**الكتابة:** على المضيف فقط بمسار يحرسه كود `user_permissions_manage`، **بلا صف في الصندوق الصادر**. التبديل بين `allow` و`deny` يعدّل الصف نفسه (فيزيد `row_version`)، والإلغاء `deleted_at`. تغيير المجموعة (`role_id`) يُكتب في `field_audit_logs` القائم [سابق `field_audit_tables.dart:14-45`].

### 3-ج `user_branch_access.role_id` (عمود واحد مضاف)

| العمود | Drift | SQL | الافتراضي | القيود | ملاحظة |
|---|---|---|---|---|---|
| `role_id` | `integer().nullable().references(Roles, #id)` | `INTEGER REFERENCES roles(id)` (ADD COLUMN بقيمة افتراضية NULL، مسموح على SQLite) | NULL | FK (F17: `roles` يُسحب قبل لقطة الوصول ولا يُحذف صلباً) | المجموعة في هذا الفرع. الفراغ = `users.role_id`. **الجدول لقطة كاملة بلا أعمدة مزامنة (F16):** لا يدخل `columnsAddedAt` ولا `_dmAddColumns` المزامَن. حمولة اللقطة تحمل **اسم المجموعة** (الأدوار تُحلّ بالاسم/`global_id`)، واستراتيجية اللقطة تحوّلها إلى المعرّف المحلي كما تحوّل `branchId` بـ`branchGlobalId`؛ وصف لا يُحلّ يُتخطّى كما تُتخطّى الصفوف المعلَّقة اليوم (تعليق DEFECT-054 في الاستراتيجية [قرأت]) |

- **المخاطر والتخفيفات** (الدليل [قارئ] من تقرير المراجِع الخارجي ما لم يُوسَم):

| الخطر | التخفيف |
|---|---|
| **المحلِّل بلا بُعد فرع** (نحو 600 موضع فحص؛ 145 `requirePermission` و239 `PermissionGuard` [قارئ، عدّ مطابقات]) | لا يُمسّ أي موضع نداء. أربعة مفاصل (الملحق أ-12) |
| **التحقق على الخادم بلا فرع موثوق** (`requirePermission` لا يأخذ فرعاً [قارئ `api_user_context.dart:48-100`]) | الفرع يُشتق على الخادم: من اقتران الهاتف (`lanDeviceBranchId`)، ومن `branch_id` المقصوص لسطح المكتب، ومن فرع المستند في مسارات الكتابة. **لا يُقبل فرع من العميل دون مطابقته بفروع المستخدم** |
| **التصعيد الذاتي** (لا فحص يمنع تعديل المجموعة أو منح النفس [قارئ `api_data_users_roles.dart:338-340,70-72`]) | قاعدتان على الخادم: (1) لا يعدّل المستخدم منحه ولا مجموعته هو؛ (2) لا يمنح أحدٌ صلاحية لا يملكها هو في ذلك الفرع. مدير النظام مستثنى من (2) |
| **إعادة منح المسحوب عند الترقية** (`grantMissingDefaults` و`syncAllPermissions` [قارئ `role_grant_preflight_service.dart:172-199,250-288`، `permissions_dao.dart:495-526`]) | م-17: **فرق الأكواد الجديدة فقط** (§9-أ الخطوة 5). صفوف `deny` في الجدول الجديد لا تمسّها ترقية بحكم بنيته |
| **`role_grant_matrix`** (9 أدوار، قرب 30KB) | تبقى افتراضات المجموعة فقط، ولا مصفوفة لكل فرع أو مستخدم. الأكواد الجديدة في `role_grant_matrix_v201.dart` |
| **لا تبديل فرع نشط على المضيف والمستقل** (`activeBranchIdProvider` مشتق، يأخذ أدنى فرع [قارئ `auth_providers.dart:537-554`]) | **شرط سابق لأي معنى لو-8:** مبدّل فرع نشط لمن له أكثر من فرع وإبطال ذاكرة الصلاحيات عند التبديل (الملحق أ-12) |
| **عملاء الشبكة** (`role_permissions` و`user_branch_access` لقطات كاملة، و`grantMode` لا يُرسل [قارئ]) | `user_branch_permissions` دلتا بأعمدة مزامنة ويُضاف إلى `PermissionSyncBridge._permissionTables` (اليوم: `role_permissions`، `users`، `permissions`، `roles` [قرأت `permission_sync_bridge.dart:52-57`]). عميل 200 يتجاهل الجديد، **والخادم هو الحكَم** فلا ثغرة |
| **هاتف الكاشير والمستودع** (حمولة مسطحة من `getUserPermissionCodes(userId)`) | المسار يعرف فرع الجهاز أصلاً فيمرّره للمحلِّل. لا تغيير في عقد الهاتف |
| **تطبيق المالك والسحابة** (`admin_users.permissions JSONB` قائمة واحدة مسطحة [قارئ]) | **يؤجَّل:** يُرسل تقاطع صلاحيات الفروع (الأضيق) حتى يُفتح مخطط `server/`، والتنفيذ على سطح المكتب يعيد الفحص أصلاً |
| **تطبيق المندوب** (لا قائمة صلاحيات فيه) | يدخل مع قناة إذن التسليم (الملحق ب) |
| **فرع محذوف أو مدموج** (لا FK على `branch_id` في الجدول الجديد؛ `branches_dao` يحذف روابط `user_branch_access`، و`branch_dedup_extension` يعيد ربطها [قرأت `branches_dao.dart:210,534`، `branch_dedup_extension.dart:59`]) | تُضاف `user_branch_permissions` إلى إعادة الربط وإلى حذف الفرع: تُنقل صفوف الفرع المدموج إلى الفرع الباقي، وتُلغى (`deleted_at`) صفوف الفرع المحذوف. وإعادة نسخ `user_branch_access` في الدمج تحمل `role_id` (اليوم تنسخ `(user_id, branch_id)` فقط [قرأت `branches_dao.dart:523`]) |
| **تطابق معرّف الفرع بين الأجهزة** (سحب الفروع يتبنّى المعرّف المحلي بمطابقة الاسم [قرأت `delta_pull_service.dart:998-1011`]) | الحال نفسه لكل عمود `branch_id` مسحوب (`sales_invoices.branch_id`…) فلا خطر جديد؛ والخادم هو الحكَم. [لم أتحقق من إعادة الربط على عميل تبنّى معرّفاً محلياً مختلفاً، ويُفحص في اختبار المزامنة] |

### 3-د المزامنة

- **`user_branch_permissions`:** دلتا فقط، **بلا قصّ بالفرع** (كل جهاز يحتاجه للإنفاذ، ولا بيانات عمل فيه). يُسحب بعد `users` (:92) و`branches` (:88) [قرأت بالبحث]. يدخل `_syncHardenedTables` و`_syncPullTables` و`namespacedTables` و`deltaOnlyTables`. **لا** في `kFinancialSyncTables`، **ولا** في `branchScopedPullTables` ولا `_transactionalPullTables` (القائمتان متساويتان حرفياً بحارس). `web_table_policy`: `anyOf({'user_permissions_manage'})`.
- **`user_branch_access`:** لقطة كاملة كما اليوم (`/api/user-branch-access`) وتحمل `roleName` (أو `roleGlobalId`) لكل صف. لا `columnsAddedAt`.
- **حارس ميزات على العميل:** إدارة المنح الفردية معطّلة إن كان `/api/system.schemaVersion < 201`.

---

## 4) `sales_invoices`: ثلاثة أعمدة مضافة

| العمود | Drift | SQL (`ALTER`) | الافتراضي | FK | الفهرس | المزامنة | ملاحظة القرار |
|---|---|---|---|---|---|---|---|
| `source` | `text().nullable()` | `TEXT` | NULL | — | لا فهرس الآن | `columnsAddedAt[201]` | القيم `desktop` و`m1_pos` و`cloud_rep`، والفراغ = قديم أو غير معروف. **بلا CHECK.** يُعرَّف في Drift لا خاماً لأنه يُقرأ في الطباعة والقوائم، ولقاعدة «المختلط في POS فقط» (و-7) |
| `sales_order_id` **(جديد)** | `integer().nullable()` | `INTEGER` | NULL | **لا** (F3: دائرة مع `sales_orders.converted_to_invoice_id` وترتيب سحب) | خام `idx_si_sales_order(sales_order_id)` | `columnsAddedAt[201]` | يتعدد للطلب الواحد (تحويل جزئي). `converted_to_invoice_id` القائم على الطلب **يبقى** ويحمل آخر فاتورة للتوافق مع عميل 200. يُملأ للقائم من `sales_orders.converted_to_invoice_id` |
| `original_invoice_id` **(جديد)** | `integer().nullable()` | `INTEGER` | NULL | **لا** (مرجع ذاتي، وترتيب السحب داخل الجدول غير مضمون) | خام `idx_si_original_invoice(original_invoice_id)` | `columnsAddedAt[201]` | فاتورة الأصل للمردود (و-2: «مردود مرتبط بالأصل»). الرابط اليوم نص في `notes` [سابق `sales_dao.dart:22-41`]. يُملأ للقائم من `notes` **حيث أمكن التحليل بتطابق وحيد**، وإلا يبقى فارغاً [لم أتحقق من صيغة النص] |

- **من يختم `source`** (الخادم وحده، لا يُقبل من العميل): `_m1PosSale` يضع `m1_pos` في الخريطة الآمنة بجانب `userId`؛ `CloudDocumentPoster._postInvoice` يضع `cloud_rep`؛ كل ما عدا ذلك `desktop`، ومنه `/api/sales` من عميل الشبكة المكتبي؛ المرتجع يرث مصدر مساره [سابق `api_routes_m1_pos.dart:406-412`، `cloud_document_poster.dart:171-195`].
- **تنبيه:** `SalesSyncStrategy` (التنزيل الأول) لا تحمل `source`، والصفوف المنزَّلة أولاً تبقى `NULL` على العميل. بند في المزامنة (الملحق أ-14): تحمل الحمولة `source` أو يُعرض الفراغ «غير معروف».
- **المندوب (F1):** لا عمود. `rep_employee_id` الخام القائم يُختم بـ`stampDocumentRep`. **«رقم طلب البيع» في الفاتورة** يُقرأ من `sales_order_id` الجديد (وللقديم من `sales_orders.converted_to_invoice_id`).
- **لا `quotation_id` على الفاتورة (م-7):** التحويل الجزئي للعرض عبر الطلب فقط؛ التحويل المباشر عرض ← فاتورة كلي برابطه القائم `quotations.converted_to_invoice_id`.

---

## 5) طلب البيع (`sales_orders` و`sales_order_items`)

**الموجود فعلاً** [قرأت `sales_purchase_tables.dart:561-606`]:
- `order_number` (`SO-` بعرض 5 [سابق `sales_orders_dao.dart:52-53`])، و`customer_id` و`warehouse_id` و`order_date`، و`expected_date` (= «موعد التسليم المتوقع»)، والمجاميع.
- `status` نص بلا CHECK: draft/sent/confirmed/delivered/cancelled، حيث `delivered` = «مفوتر» [سابق `sales_order_flow.dart:9-39`]. **لا يُغيَّر معنى `sent`** (القيد 2 في الملحق ب).
- `notes` و`cost_center_id` و`converted_to_invoice_id` (FK إلى `sales_invoices`).
- `deliveredQuantity` على الأسطر: مرتبط بالطلب لا بإذن التسليم، **ولا يُعاد توظيفه**.

### 5-أ `sales_orders`: 17 عموداً مضافاً (كلها `ALTER`، قابلة للفراغ ما لم يُذكر، بلا CHECK)

| العمود | Drift | SQL | الافتراضي | FK / المزامنة | سبب الإضافة / القرار |
|---|---|---|---|---|---|
| `rep_employee_id` | `integer().nullable()` | `INTEGER` | NULL | **لا** (F3)، مرجع منطقي إلى `employees.id` | مندوب المبيعات. الافتراضي ختم مسار العميل (`resolveRepStamp`) |
| `payment_method` | `text().nullable()` | `TEXT` | NULL | — | طريقة الدفع **المتوقعة** (لا تثبت قبضاً)، وتُورَّث للفاتورة. **«مختلط» لا يُعرض في الطلب** (و-7). الفراغ = غير محدد، والتحويل الحالي يفرض `credit` [سابق] |
| `currency_id` | `integer().nullable().references(Currencies, #id)` | `INTEGER REFERENCES currencies(id)` | NULL | FK (الطبقة 0) | عملة الطلب |
| `exchange_rate` | `real().nullable()` | `REAL` | NULL | — | سعر الحجز؛ الفراغ = العملة الأساسية |
| `price_list_id` | `integer().nullable().references(PriceLists, #id)` | `INTEGER REFERENCES price_lists(id)` | NULL | FK (يُسحب قبله :89 [سابق]) | «سعر البيع: سعر الجملة» |
| `delivery_address` | `text().nullable()` | `TEXT` | NULL | — | عنوان التسليم |
| `delivery_terms` | `text().nullable()` | `TEXT` | NULL | — | رمز من قائمة ثابتة في الكود (`warehouse_pickup`/`deliver_to_customer`)، **بلا CHECK** |
| `customer_ref` | `text().nullable()` | `TEXT` | NULL | — | مرجع العميل (≤100 في الكاتب) |
| `user_id` | `integer().nullable().references(Users, #id)` | `INTEGER REFERENCES users(id)` | NULL | FK | المنشئ. اليوم لا منشئ والتحويل يأخذ «أول مستخدم» [سابق `sales_orders_dao.dart:270-272`] |
| `branch_id` | `integer().nullable().references(Branches, #id)` | `INTEGER REFERENCES branches(id)` | NULL | FK | لقطة من `warehouses.branch_id` عند الإنشاء؛ يُملأ للقائم في الترحيل. **عليه تُفحص صلاحية الفرع** |
| `prices_include_tax` | `boolean().withDefault(const Constant(false))` | `INTEGER NOT NULL DEFAULT 0` | false | — | لقطة إعداد النظام عند الإنشاء |
| `cancel_reason` | `text().nullable()` | `TEXT` | NULL | — | سبب الإلغاء، يعرضه الطلب على أجهزة الشبكة (`activity_logs` لا يُسحب إلى العملاء). إلزامي على الخادم عند الإلغاء |
| `approved_at` | `dateTime().nullable()` | `INTEGER` | NULL | — | **اكتمال الاعتماد** أياً كان مصدره (مستوى واحد اليوم، ومسار الموافقات في 202). لا «يحجز» (لا حجز) |
| `approved_by` | `integer().nullable()` | `INTEGER` | NULL | **لا** (مرجع منطقي إلى `users.id`، على نمط `rep_employee_id`) | من اعتمد |
| `quotation_id` **(جديد)** | `integer().nullable()` | `INTEGER` | NULL | **لا** (F4: `quotations` يُسحب بعد `sales_orders`) | العرض المصدر. يسع عدة طلبات للعرض الواحد (تحويل جزئي). **لا يُملأ للقائم** (لا رابط قائم من العرض إلى الطلب) |
| `cancelled_at` **(جديد)** | `dateTime().nullable()` | `INTEGER` | NULL | — | «يحفظ النظام الطلب الملغى… مع اسم المستخدم والوقت» (`wf.txt:51`). `activity_logs` لا يُسحب للعملاء |
| `cancelled_by` **(جديد)** | `integer().nullable()` | `INTEGER` | NULL | **لا** (على نمط `approved_by`) | — |

**الفهارس (خام):** `idx_so_quotation(quotation_id)`؛ `idx_so_converted_invoice(converted_to_invoice_id)` (للبحث العكسي من الفاتورة). الموجودان في Drift: `idx_so_customer`، `idx_so_date`.

### 5-ب `sales_order_items`: 4 أعمدة (كلها `ALTER`)

| العمود | Drift | SQL | الافتراضي | القيود | ملاحظة |
|---|---|---|---|---|---|
| `unit_name` | `text().nullable()` | `TEXT NULL` | NULL | — | الوحدة تُحمل في سلسلة عرض ← طلب ← فاتورة (F7) |
| `quantity_in_base` | `real().withDefault(const Constant(1.0))` | `REAL NOT NULL DEFAULT 1` | 1 | — | — |
| `line_no` | `integer().withDefault(const Constant(0))` | `INTEGER NOT NULL DEFAULT 0` | 0 | — | ترتيب الأسطر. **اسمه `line_no` بقرار المالك** (أسطر الفاتورة والإذن تسمّيه `sort_order`) |
| `invoiced_qty` **(جديد)** | `real().withDefault(const Constant(0))` | `REAL NOT NULL DEFAULT 0` | 0 | بلا CHECK (`ALTER`) | الكمية المفوترة من السطر. يكتبه المضيف وحده داخل معاملة إنشاء الفاتورة بتحديث شرطي `invoiced_qty + ? <= quantity` (`rowsAffected = 0` ⇒ «تم تحويله مسبقاً»). **«إلغاء الجزء غير المفوتر فقط» و«منع تكرار تحويل الكميات»** (`ans.txt:262,268`). **لا يُعاد توظيف `deliveredQuantity`** (اسمه يلتبس بإذن التسليم) |

**يسقط:** `reserved_qty` (لا حجز). **لا يُضاف:** `order_type` (يُشتق «مباشر» أو «من عرض سعر» من `quotation_id`)، و`converted_from_quotation_id`، وعمود ملاحظات ثانٍ.

### 5-ج المزامنة

- مسجَّل أصلاً في كل القوائم: `_syncHardenedTables`، و`pullTables`، و`branchScopedPullTables`، و`namespacedTables` [سابق].
- **`sales_orders` و`sales_order_items` إلى `deltaOnlyTables`، وتُحذف `SalesOrderSyncStrategy` من الطبقة 5** على نمط `quotations`: تحديثها يكتب `status` و`converted_to_invoice_id` فقط، والإدراج لا يحمل الأعمدة الجديدة، وعلامة الجدول تُبذَر بعد التنزيل الأول [سابق `sales_order_sync_strategy.dart:51-56`]. [لم أتحقق: أثر الحذف على `GET /api/sales-orders`، يُفحص أولاً].
- **`ClientSchemaGate.columnsAddedAt[201]`:** الأعمدة الـ17 والـ4 هنا (§9-ج).
- **`delivered` يبقى معناه «مفوتر كلياً»**؛ المفوتر جزئياً يبقى `confirmed` (أو ما قبله) و`invoiced_qty` مشتقه («محوَّل جزئياً» تُشتق من `invoiced_qty`)، دون حالة جديدة.

---

## 6) عرض السعر (`quotations` و`quotation_items`)

**الموجود** [قرأت `quotation_tables.dart`]: `quotation_number` (البادئة `QUOT` من الإعدادات [سابق]، لا `QT-`)، و`customer_id` و`warehouse_id` و`user_id` و`quotation_date` و`validity_date`، و`status` (draft/converted) بلا CHECK، و`converted_to_invoice_id` (FK إلى `sales_invoices`).

### 6-أ `quotations`: 11 عموداً مضافاً (`ALTER`، قابل للفراغ ما لم يُذكر)

| العمود | Drift | SQL | الافتراضي | FK | سبب الإضافة / القرار |
|---|---|---|---|---|---|
| `currency_id` | `integer().nullable().references(Currencies, #id)` | `INTEGER REFERENCES currencies(id)` | NULL | FK | العملة |
| `exchange_rate` | `real().nullable()` | `REAL` | NULL | — | — |
| `branch_id` | `integer().nullable().references(Branches, #id)` | `INTEGER REFERENCES branches(id)` | NULL | FK | لقطة من المستودع، ويُملأ للقائم |
| `prices_valid_until_expiry` | `boolean().withDefault(const Constant(true))` | `INTEGER NOT NULL DEFAULT 1` | true | — | مربع «الأسعار سارية حتى تاريخ الانتهاء». بلا أثر منطقي بعد ج-1 (السعر ثابت دائماً) لكنه في تصميم ص8 المعتمد |
| `prices_include_tax` | `boolean().withDefault(const Constant(false))` | `INTEGER NOT NULL DEFAULT 0` | false | — | **لقطة** من إعداد النظام وقت الحفظ |
| `rep_employee_id` | `integer().nullable()` | `INTEGER` | NULL | **لا** (F3: `quotations` يُسحب قبل `employees`) | «مندوب المبيعات» (قرار المالك 2026-11-23، وو-6). يُنقل إلى `sales_orders.rep_employee_id` عند التحويل |
| `customer_ref` | `text().nullable()` | `TEXT` | NULL | — | «مرجع العميل» (≤100 في الكاتب). يُنقل إلى الطلب عند التحويل (و-6) |
| `cancel_reason` | `text().nullable()` | `TEXT` | NULL | — | سبب إلغاء العرض |
| `followup_status` **(جديد)** | `text().nullable()` | `TEXT` | NULL | — | المتابعة التجارية: `sent` / `accepted` / `rejected` (و-6). الفراغ = بلا متابعة. **منفصل عن `status`** (`ans.txt:268`) ولا يُشترط للتحويل. بلا CHECK |
| `cancelled_at` **(جديد)** | `dateTime().nullable()` | `INTEGER` | NULL | — | تماثل مع الطلب، والمرحلة الأولى من سير العمل تشمل العروض (`wf.txt:40`) |
| `cancelled_by` **(جديد)** | `integer().nullable()` | `INTEGER` | NULL | **لا** | — |

**يسقط:** `converted_to_sales_order_id` وفهرسه `idx_quot_converted_so`. **الحالات الجديدة** («معتمد»، «محوَّل جزئياً/كلياً»، «ملغى»، «منتهٍ تلقائياً») قيم في `status` النصي بلا CHECK، فلا مخطط لها. «محوَّل جزئياً/كلياً» تُشتق من `quotation_items.converted_qty`. **التحويل من «معتمد» فقط، والملغى لا يُحوَّل.**

**الفهارس (خام):** `idx_quot_converted_inv(converted_to_invoice_id)`. الموجودان في Drift: `idx_quotations_date`، `idx_quotations_customer`.

### 6-ب `quotation_items`: 3 أعمدة

| العمود | Drift | SQL | الافتراضي | ملاحظة |
|---|---|---|---|---|
| `unit_name` | `text().nullable()` | `TEXT NULL` | NULL | F7 |
| `quantity_in_base` | `real().withDefault(const Constant(1.0))` | `REAL NOT NULL DEFAULT 1` | 1 | F7 |
| `converted_qty` **(جديد)** | `real().withDefault(const Constant(0))` | `REAL NOT NULL DEFAULT 0` | 0 | الكمية المحوَّلة من السطر إلى طلبات. تحديث شرطي على المضيف كما في `invoiced_qty` («منع تكرار تحويل البنود عند التحويل الجزئي»، `fin.txt:25`) |

### 6-ج ملاحظات

- **عمود `bool`:** Drift يولّد له CHECK `(x IN (0,1))` في الإنشاء؛ أما الإضافة بـ`ALTER` فلا. تفاوت مقبول، تحرسه الكتابة بالمكوّن.
- **«نسخ العرض»:** صف جديد برقم جديد، ولا `copied_from_id`.
- **التحويل الجزئي (م-7):** عرض ← **طلب بيع** فقط يحدّث `converted_qty` ويكتب `sales_orders.quotation_id`. التحويل المباشر عرض ← فاتورة كلي ويكتب `quotations.converted_to_invoice_id` ويحوّل الحالة.
- **المزامنة:** مسجَّل أصلاً في `_syncHardenedTables` و`pullTables`. **ولا استراتيجية له في `buildSyncTiers`**، فهو دلتا فقط [سابق]. يُتحقق أن `updateFullQuotation` يكتب الحقول الحاضرة فقط [سابق `quotations_dao.dart:122-142`].

---

## 7) إزالة جداول الحجوزات من Drift مع إبقائها فعلياً

**الجداول الخمسة:** `BookingResources` و`BookingServices` و`Bookings` و`BookingReminders` [سابق `booking_tables.dart:15-296`]، و`TableReservations` [سابق `restaurant_tables.dart:295-318`]. **`party_dedup_suspects` لا يُمسّ.** الجداول **باقية فعلياً** في القواعد المرقّاة بعد إزالة أصنافها، والإسقاط مؤجَّل ومشروط (§7-ب).

### 7-أ ما يُعدَّل لكي تُزال الأصناف دون كسر

| الموضع | التعديل | السبب |
|---|---|---|
| `database.dart` (`part` وقائمة `tables:`) | حذف `part 'tables/booking_tables.dart'` و`part 'table_reservation_sync.dart'` وأسماء الأصناف الخمسة. يُنقل `TableReservations` خارج `restaurant_tables.dart`. وتُضاف الأصناف الجديدة (`DeliveryNotes`، `DeliveryNoteItems`، `UserBranchPermissions`) | — |
| v159 وv161 وv162 ([سابق `epoch_3_v157_v166.dart:73-214`]) | تبقى الوسوم والحرّاس `from < N` (يشترطها `migration_numbering_test`)، ويصبح الجسم **فارغاً مع تعليق** «متقاعد في v201» | لا أصناف تُشار إليها |
| v167 | يبقى كما هو؛ كل عملية في `try/catch` مستقل [سابق] | — |
| v196 والإقلاع (`database_startup.dart:49`) | `ensureReservationPartiesSchema` تُقسم: (1) `party_dedup_suspects` وتبقى دائماً، (2) عمود `table_reservations.party_id` وفهارس الحجز **مشروطة بوجود الجدول**. ويُحذف `backfillReservationParties` مع `reservation_parties_backfill.dart` | تنصيبة 201 جديدة لا تملك الجداول فيرمي «no such table» ويوقف الإقلاع [سابق `database_migrations.dart:45-63`] |
| `onCreate` و`ensureSchemaDefaults` | حذف `kCreateBookingResourceSlotIndexSql` من الموضعين ومن `database_sql_constants.dart` إن لم يبقَ له مستعمل | — |
| `_syncHardenedTables` | حذف الأسماء الخمسة وإضافة الثلاثة الجديدة | وإلا حاول `ensureSqliteSyncStampTriggers` تركيبها على جدول غير موجود |
| PG: `rawSqlManagedTables` | **إضافة الأسماء الخمسة** حتى الإسقاط | كي لا تشكو المطابقة من جداول فائضة |
| روابط FK من الجداول المتقاعدة إلى الحية (`bookings.party_id/invoice_id/created_by`، …) | الحذف الصلب لطرف أو صنف أو مستخدم أو موظف مُشار إليه **يفشل بـFK 787** ما دامت الصفوف باقية [استنتجت]. يبقى في دمج المكررات إعادة ربط **خام مشروطة بوجود الجدول** | [لم أتحقق: هل الدمج و«تصفير النظام» على SQLite يحذفان صلباً؟] |

**ما لا يكسر (سلوك Drift) [استنتجت، لم أتحقق في مصدر drift]:** Drift لا يتحقق من جداول القاعدة عند الفتح ولا يُسقط ما لا يعرفه. والتحقق في اختبار الترحيل يقارن بالجداول المعرَّفة فقط.

### 7-ب «إصدارا المزامنة» داخل النسخة الواحدة

- **الإصدار N (إصدار المزامنة الأول):** الجداول خارج كل القوائم. الخادم **يرد على سحبها بقائمة فارغة ناجحة** (`{rows:[], hasMore:false, serverTime}`) بمجموعة ثابتة `kRetiredSyncTables` تُفحص **قبل** `_syncPullTables.contains` [سابق: الرد اليوم 403 في `api_get_sync_pull.dart:39-44`]. ومسارا الكتابة بديلان يردّان **410** `bookings_retired` (F13).
- **الإصدار N+1 (داخل 201، لا إصدار تطبيق جديد):** مهمة الإسقاط المؤجَّل. تتحقق شروطها الأربعة مجتمعة عند كل إقلاع، وإلا لا تفعل شيئاً وتكتب سطراً يبيّن الشرط الناقص.

**مفاتيح `settings`** (تُضاف إلى `kDeviceLocalSettingKeys`: حالة جهاز لا تُزامَن [سابق `setting_sync_strategy.dart:94-105`]):

| المفتاح | ما يحمله | من يكتبه |
|---|---|---|
| `v201_retired_tables_pending_drop` | `1` | الترحيل، إن وُجد أي جدول من الخمسة |
| `v201_legacy_deposits_baseline` | `{count, sum}` للعرابين المحتجزة وقت الترقية (جرد قراءة فقط) | الترحيل |
| `v201_legacy_deposits_transfer` | `{transferred_count, transferred_sum, excluded_signed_count, excluded_signed_sum, signed_by, signed_at}` | أداة النقل (الملحق أ-6) |
| `v201_retired_tables_dropped_at` | وقت الإسقاط | مهمة الإسقاط |
| `v201_known_permission_codes` | قائمة الأكواد المعروفة عند آخر ختم (م-17) | الترحيل والإقلاع |
| `v201_finance_manager_branch_link_done` | علم تنفيذ خطوة §9-أ.6 | الترحيل |

**يسقط:** `v201_customer_advances_backfill`.

**الشروط الأربعة، وكيف يُقاس كل منها:**

| # | الشرط | القياس |
|---|---|---|
| 1 | العلامة موجودة | `v201_retired_tables_pending_drop = 1` |
| 2 **(أُعيد تعريفه)** | **كل عربون محتجز له قيد نقل، أو مُدرج في تقرير «بلا عميل» موقَّع من المحاسب** | `count` و`sum(amount)` للعرابين المحتجزة بشرط S1 (`deposit_amount>0 AND deposit_status='held' AND invoice_id IS NULL AND deleted_at IS NULL` على `bookings`) = Σ قيود النقل غير المعكوسة (نوع مرجع `legacy_deposit_transfer`، مرجعها معرّف الحجز) + Σ المُدرجة في التقرير الموقَّع. والمقارنة بالعدد والمجموع معاً. **جرد `count = 0` ⇒ الشرط متحقق.** لا يعتمد على `customer_advances` (سقط) |
| 3 | كل أجهزة الشبكة أعلنت 201 | عمود خام `lan_paired_devices.last_client_schema INTEGER` يُكتب من ترويسة `X-Client-Schema` عند كل طلب موثَّق. الشرط: لا صف `revoked=0` من نوع سطح مكتب (`device_kind IN ('client','mirror')` أو فارغ، أو `legacy_seen=1`) قيمته فارغة أو أقل من 201. الهواتف (`pos` و`warehouse`) مستثناة لأنها لا تحمل مخطط Drift [سابق `lan_pairing_service.dart:207-219`؛ لم أتحقق من أنها لا تسحب الحجوزات]. **الإلغاء** يرفع الحجب |
| 4 | نسخة احتياطية ناجحة | SQLite: `takePreMigrationBackup(this)` بنوعها المحمي قبل `DROP` مباشرة؛ النتيجة `null` = لا إسقاط [سابق `pre_migration_backup.dart:28-46`]. PG: لا `pg_dump` في التطبيق؛ سكربت `scripts/drop_retired_bookings_pg.sql` يشغّله المشغّل بعد `pg_dump` ناجح |

- **الترتيب داخل معاملة واحدة:** `booking_reminders` ← `bookings` ← `booking_services` و`booking_resources` ← `table_reservations`، ثم `idx_bookings_resource_starts_at`. بعدها `dropped_at`، وتُرفع الأسماء من `rawSqlManagedTables`، ويُحدَّث `scripts/reset_system_data.sql` [سابق].
- **عميل الشبكة نفسه:** الشروط على جهازه (1)، ومضيف رأى مخططه ≥ 201، و(4). والشرط 2 يقع على المضيف (الأداة تعمل على المضيف فقط).
- **أثر سقوط `customer_advances`:** الشرط 2 كان في النسخة 1 مقابل `count/sum` من جدول السلف؛ بسقوطه لا يوجد جدول وسيط، فالمرجع الحاكم هو قيد النقل في الأستاذ.

---

## 8) الصلاحيات

**تُحذف** (من `PermissionCodes` و`masterList` و`categoryNames['bookings']` وكل الأسطح):
- `pos_booking`، والأكواد الأحد عشر `bookings_*`، و`tables_reserve` (مخفي اليوم مع الحجوزات) [سابق].
- **في الترحيل:** حذف صفوفها من `role_permissions` **قبل** `permissions`. لا سابقة لهذا الحذف في الترحيلات [سابق]. على PG يقع في مسار الإقلاع.
- **أسطح تُنظَّف:** `screen_access_resolver.dart:66-78`، `financial_figures_access.dart:11`، قاعدة `_bookings` في `web_table_policy.dart`، `bookings_edit` في `knownUnenforced`، `grantBookingsViewToTablesViewHoldersOnce` [سابق].

**لا تُضاف** (كانت في النسخة 1 ولم تدخل الكود قط: لا `delivery_notes_*` ولا `customer_advances_*` ولا `quotes_manage` في `permission_codes.dart` [قرأت: بحث]): `customer_advances_view/receive/apply/refund/forfeit`، و`delivery_notes_approve`، و`delivery_notes_manage`.

**تُضاف** (الجدول النهائي. مدير النظام يأخذ الكل بـ`syncAllPermissions` عدا `criticalFinancialOps` فبصف صريح). **القاعدة:** الأكواد الحساسة (الإلغاء، التصحيح، الاسترداد، إدارة الصلاحيات) لمدير النظام وحده افتراضاً («لا يمنح التحديث صلاحيات حساسة تلقائياً»، `wf.txt:47`).

| الكود | الفئة | ما يحرسه | المنح الافتراضي المقترح (المصفوفة والبذرة معاً) |
|---|---|---|---|
| `delivery_notes_view` | `distribution` | الشاشة والقراءة والطباعة | مدير النظام، مدير فرع، مدير مخزون، مخزني، مشرف مخزن |
| `delivery_notes_issue` | `distribution` | إصدار الإذن من الفاتورة | مدير النظام، مدير فرع، مدير مخزون، مشرف مخزن |
| `delivery_notes_confirm` | `distribution` | تأكيد التسليم (وتاريخه الفعلي) | مدير النظام، مدير فرع، مدير مخزون، مشرف مخزن |
| `delivery_notes_cancel` | `distribution` | إلغاء إذن غير مسلَّم بسبب | **مدير النظام فقط** |
| `sales_orders_view` | `sales` | **قائم** [قرأت `permission_codes.dart:449`] | مدير فرع، كاشير متقدم، محاسب (+ ما هو قائم) |
| `sales_orders_create` / `_edit` / `_delete` / `_convert` | `sales` | **قائمة فعلاً كصفوف بلا ثوابت** في بذرة v77 ومنحها لمدير النظام وحده [سابق `database_seeder_permissions_v77.dart:11-33,124-141`؛ قرأت: لا ثوابت لها]. تُرسَّم ثوابتَ ومدخلات `masterList`، فالصفوف والمنح القائمة تبقى صالحة | create وedit: مدير فرع، كاشير متقدم. convert: مدير فرع. delete: مدير النظام فقط |
| `sales_orders_approve` | `sales` | الاعتماد والإرجاع إلى مسودة. الاعتماد محصور بمستودعات المستخدم | **مدير النظام ومدير الفرع فقط** (فصل مهام) |
| `sales_orders_cancel` **(جديد)** | `sales` | الإلغاء بسبب إلزامي (كان تحت `_delete`) | مدير النظام فقط |
| `sales_orders_edit_approved` **(جديد)** | `sales` | تعديل الطلب المعتمد بسبب وسجل قبل/بعد | مدير النظام فقط |
| `sales_orders_attach` **(جديد)** | `sales` | إضافة مرفقات الطلب وحذفها (اليوم لا يوجد إلا `salesOrdersView`) | مدير النظام، مدير فرع، كاشير متقدم |
| `quotes_manage` | `sales` | إنشاء العرض وتعديله ونسخه وحذفه واعتماده وإلغاؤه. التحويل إلى طلب يتطلب أيضاً `sales_orders_create` | **كاشير متقدم، مدير فرع** (لا للكاشير الأساسي، يحتفظ بـ`quotes_view` القائم [قرأت `:914`]) |
| `quotes_edit_prices` **(جديد)** | `sales` | تعديل أسعار عرض معتمد (ج-1) بتنبيه وسبب | مدير النظام، مدير فرع |
| `sales_invoice_correct_payment` **(جديد)** | `sales` | تصحيح طريقة الدفع بعد الترحيل (و-2): سبب إلزامي وسجل | **مدير النظام فقط** |
| `customer_refund` **(جديد)** | `customers` | سند صرف للعميل (استرداد العربون) بسبب وسقف «المتاح للاسترداد» | **مدير النظام فقط** [اقتراح: يُدرج في `criticalFinancialOps`، يحسمه المالك، الأسئلة المفتوحة] |
| `user_permissions_manage` **(جديد)** | `admin` | المنح الفردية والمجموعة لكل فرع (و-8) | **مدير النظام فقط** |

**ملاحظات:**
- **الفئات** (`distribution`، `sales`، `customers`، `admin`) اقتراحية، وتُطابَق مع `permission_categories.dart` عند التنفيذ [لم أتحقق]. لا أثر على المخطط.
- **الأدوار:** لا دور «مندوب» في المصفوفة [سابق `role_grant_matrix.dart:54-520`].
- **منح القواعد المرقّاة:** تغيّر بصمة المصفوفة يشغّل `grantMissingDefaults()` عند الإقلاع وتعيد كل منحة نزعها المشغّل [سابق `role_grant_preflight_service.dart:192-198,247-249`]. **في 201 (م-17 وو-8):** تُمنح **الأكواد الجديدة وحدها** (فرق قائمة الأكواد المعروفة المحفوظة في `v201_known_permission_codes`) ثم تُختم البصمة، ولا تُعاد الصلاحيات المنزوعة. اختبار: `role_grants_respect_operator_removal_test` يمتد ليغطي ترقية 201.
- **قيد الحرّاس:** كل كود جديد يجب أن يُنفَّذ في `lib/presentation` أو `lib/core` قبل التسليم، وإلا يُسجَّل في `knownUnenforced` بسبب موثَّق [سابق `permission_enforcement_coverage_test.dart:138-164`].
- **مسارات الخادم:** تستدعي `ApiUserCtx.requirePermission` في كل مسار، وبعد و-8 تمرّر الفرع المشتق (الملحق أ-12).
- **الحجم:** `role_grant_matrix.dart` قرب حد 30KB؛ مجموعات v201 في `role_grant_matrix_v201.dart` (§11).

---

## 9) الترحيل 200 ← 201

### 9-أ خطوات `onUpgrade` (داخل `if (from < 201)` في `epoch_3_v196_v205.dart` [قرأت وجود الملف])

كل خطوة في `_safeMigrate` مستقل بوسم مختلف. السبب أن الترقية **ليست داخل معاملة**: فالإقلاع بعد انقطاع يعيد الخطوات كلها، وخطوة يُبتلع خطؤها الأول تُتخطّى بقيتها [سابق `database_migrations.dart:29-37,45-63`]. **الترتيب:**

1. **`'v201 delivery notes tables'`:** `m.createTable(deliveryNotes)` ثم `m.createTable(deliveryNoteItems)`، كل جدول بغلاف مستقل. `createTable` يُصدر `IF NOT EXISTS` فـ«already exists» متسامَح [سابق].
2. **`'v201 user branch permissions table'`:** `m.createTable(userBranchPermissions)`.
3. **`'v201 sales document columns'`:** `_dmAddColumns` (وهو يفحص `PRAGMA table_info` فيتساوى أثر التكرار [قرأت `distribution_model_schema.dart:52-68`]) على:
   - `sales_invoices` (3): `source TEXT`، `sales_order_id INTEGER`، `original_invoice_id INTEGER`.
   - `sales_orders` (17): `rep_employee_id INTEGER`، `payment_method TEXT`، `currency_id INTEGER REFERENCES currencies(id)`، `exchange_rate REAL`، `price_list_id INTEGER REFERENCES price_lists(id)`، `delivery_address TEXT`، `delivery_terms TEXT`، `customer_ref TEXT`، `user_id INTEGER REFERENCES users(id)`، `branch_id INTEGER REFERENCES branches(id)`، `prices_include_tax INTEGER NOT NULL DEFAULT 0`، `cancel_reason TEXT`، `approved_at INTEGER`، `approved_by INTEGER`، `quotation_id INTEGER`، `cancelled_at INTEGER`، `cancelled_by INTEGER`.
   - `sales_order_items` (4): `unit_name TEXT`، `quantity_in_base REAL NOT NULL DEFAULT 1`، `line_no INTEGER NOT NULL DEFAULT 0`، `invoiced_qty REAL NOT NULL DEFAULT 0`.
   - `quotations` (11): `currency_id INTEGER REFERENCES currencies(id)`، `exchange_rate REAL`، `branch_id INTEGER REFERENCES branches(id)`، `prices_valid_until_expiry INTEGER NOT NULL DEFAULT 1`، `prices_include_tax INTEGER NOT NULL DEFAULT 0`، `rep_employee_id INTEGER`، `customer_ref TEXT`، `cancel_reason TEXT`، `followup_status TEXT`، `cancelled_at INTEGER`، `cancelled_by INTEGER`.
   - `quotation_items` (3): `unit_name TEXT`، `quantity_in_base REAL NOT NULL DEFAULT 1`، `converted_qty REAL NOT NULL DEFAULT 0`.
   - `user_branch_access` (1): `role_id INTEGER REFERENCES roles(id)`.
   - **والنداء نفسه داخل `ensureSchemaV201()` محروساً بـ`!_isPostgres`، فيُعاد عند كل إقلاع:** أعمدة PG تأتي من المطابقة بأنواع Drift (ومنها `boolean`).
4. **`'v201 schema ensure'`:** يستدعي `ensureSchemaV201()`:
   - **الفهارس الخام العادية** `IF NOT EXISTS`: `idx_si_sales_order`، `idx_si_original_invoice`، `idx_so_quotation`، `idx_so_converted_invoice`، `idx_quot_converted_inv`.
   - **الفهارس الخام الفريدة بعد فحص التكرارات:** `ux_delivery_notes_number`، `ux_dni_note_item`، `ux_ubp_user_branch_code`. إن وُجد تكرار يُسجَّل ولا يُنشأ الفهرس (لا يوقف الإقلاع).
   - **`ux_accounts_code`** فريد جزئي على `accounts(code) WHERE deleted_at IS NULL` بعد فحص التكرارات (و-4؛ `accounts.code` بلا قيد فريد اليوم [قرأت `accounting_tables.dart:12`])، وفشل إنشائه يُسجَّل ولا يوقف الإقلاع.
   - **ملء بيانات (كلها `WHERE col IS NULL`/شرطية، تساوي أثر التكرار):**
     - `branch_id` في الطلبات والعروض من المستودع.
     - `sales_order_items.invoiced_qty = quantity` لأسطر طلبات `status='delivered'` القائمة (مفوترة كلياً اليوم).
     - `quotation_items.converted_qty = quantity` لأسطر عروض `status='converted'` القائمة [استنتجت: يتسق مع «محوَّل كلياً»].
     - `sales_invoices.sales_order_id` من `sales_orders.converted_to_invoice_id`.
     - `sales_invoices.original_invoice_id` من `notes` للمردودات حيث التحليل بتطابق وحيد.
     - **لا** ملء لـ`sales_orders.quotation_id` (لا رابط قائم من العرض إلى الطلب).
   - عمود `lan_paired_devices.last_client_schema` الخام.
5. **`'v201 permissions'`:** حذف صفوف الأكواد المحذوفة (`role_permissions` قبل `permissions`). **ومنح الأكواد الجديدة وحدها** (فرق قائمة الأكواد المعروفة) ثم حفظ `v201_known_permission_codes` وختم البصمة، **بلا إعادة منح ما نزعه المشغّل** (م-17). لا نقل بيانات في نموذج الصلاحيات.
6. **`'v201 finance manager branch link'` (م-3):** لكل مستخدم نشط دوره `مدير مالي` **وليس له صفوف `user_branch_access`**: يُدرج صف لكل فرع قائم (`role_id` فارغ). الغرض الإبقاء على وصوله الحالي بعد حذف تجاوز الاسم. على المضيف والمستقل فقط (`network_mode <> 'client'`)، لأن العميل يستلم اللقطة. يكتب `v201_finance_manager_branch_link_done`. اختبار: مجموعة فروع كل مستخدم قبل الترقية = بعدها.
7. **`'v201 retired tables marker'`:** كتابة العلامة إن وُجد أي من الجداول الخمسة، **وجرد العرابين المحتجزة** (قراءة فقط) في `v201_legacy_deposits_baseline`.
8. **لا `DROP`.** **ولا نسخ عرابين** (سقط `customer_advances`)، ولا مساس بـ`parties.balance` ولا بـ2134 في الترقية. النقل أداة يشغّلها المشغّل (الملحق أ-6).

**النداءات خارج `onUpgrade`:**
- **`onCreate`:** يستدعي `ensureSchemaV201()` بعد `createAll` [سابق `database.dart:837-853`].
- **`runBeforeOpen`:** يستدعي `ensureSchemaV201()` والخطوتين 5 و6 **بعد** كتلة مطابقة PG (بعد `database_startup.dart:96`). السبب: PG لا يمرّ بـ`onUpgrade` [سابق `database.dart:857-869`]، وجداوله الجديدة لا توجد قبل المطابقة.
- **السجل والإصدار:** `schemaVersion => 201` (`database.dart:677` اليوم 200 [قرأت])، و`kMaxSupportedSchemaVersion = 201` (`schema_version_limit.dart:7` اليوم 200 [قرأت])، وفقرة v201 في `database_schema_history.dart`.

### 9-ب النسخة الاحتياطية والإصلاح الذاتي قبل الترحيل

- **النسخة الاحتياطية إلزامية بلا تغيير، وتقع قبل أي خطوة على SQLite.**
  - **المسار الأول:** لقطة `VACUUM INTO` على قارئ مستقل.
  - **المسار الاحتياطي:** checkpoint ثم نسخ مفحوص.
  - **فشل المسارين:** `PreMigrationBackupFailedException` فلا تُفتح القاعدة [سابق `database_migrations.dart:121-145`، `pre_migration_backup.dart:28-46`].
- **PG:** لا نسخة تلقائية. `scripts/backup_postgres.ps1` قبل التثبيت كبند في دليل الترقية.
- **الإصلاح الذاتي:** كل خطوة متساوية الأثر (`IF NOT EXISTS`، فحص `PRAGMA table_info`، ملء مشروط)، فانقطاع الترحيل في المنتصف يُستأنف عند الإقلاع التالي. و`ensureSchemaV201()` على كل إقلاع يعيد الأعمدة والفهارس الناقصة. فهرس فريد لم يُنشأ بسبب تكرار يُعاد محاولته عند كل إقلاع ويُسجَّل.

### 9-ج الاختبارات الواجبة (تُكتب فاشلةً أولاً)

| الاختبار | البناء | يتحقق من |
|---|---|---|
| `migration_numbering_test` (قائم) | — | وسوم v201 فريدة، و`schemaVersion` = أكبر حارس [سابق]. ملف epoch جديد يُضاف إلى `test/helpers/epoch3_source.dart:18` |
| جديد `test/integration/schema_v201_migration_test.dart` | `buildV200File` على نمط `buildV199File` [سابق `inventory_locations_v200_test.dart:147-264`]: ملف حقيقي، وجداول حجوزات خام بعربونين محتجزين وعربون مطبَّق وحجز ملغى بعربون وعربون بلا طرف، ثم `PRAGMA user_version=200` | وجود الجداول والأعمدة؛ **`runOnUpgrade(200,201)` مرتين بلا تكرار**؛ عدد `journal_entries` وأرصدة `parties` قبل وبعد متساوية (لا قيد في الترقية)؛ جداول الحجوزات قائمة والجرد في `v201_legacy_deposits_baseline`؛ صلاحيات الحجز محذوفة؛ **أكواد كل مستخدم قبل = بعد** (ما عدا الجديدة الممنوحة)؛ **المنزوعة لا تعود**؛ مجموعة فروع كل «مدير مالي» قبل = بعد؛ تعبئة `invoiced_qty` و`converted_qty` و`sales_order_id`؛ إقلاع قاعدة جديدة (`onCreate`) بلا أي جدول حجز ينجح |
| جديد: ترقية من قاعدة قديمة (مثلاً 158) بعد تفريغ خطوات v159–v162 | المساعد القائم يُعدَّل أو يُستبدل لأنه يقرأ أصناف Drift المحذوفة [سابق `v195_reservations_db.dart:8-34`؛ لم أتحقق من مراجعه] | السلسلة تكتمل بلا جداول حجز |
| جديد `schema_v201_real_encrypted_test.dart` | `test/helpers/sqlcipher_real.dart` تحت `with_sqlcipher.ps1` [سابق] | نسخة قبل الترحيل موجودة ومفتوحة بالمفتاح، والترحيل ناجح، وميزان المراجعة متطابق |
| القاعدة الكبيرة `D:\qa\synthetic_db\l2` | **نسخة** معزولة، ثم حقن حجوزات وعرابين فيها بمساعد `bookings_inventory_fixture` (القاعدة الاصطناعية لا تولّد حجوزات [سابق]) ثم `tool/owner_db/run_upgrade_headless.ps1` ثم `compare_baselines.ps1 -ExpectedUserVersionAfter 201` [سابق `real_db_upgrade_runbook.md`] | الثوابت I1–I10 بلا VIOLATION. الفروق المسموحة تُعرَّف: الجداول والأعمدة الجديدة، وحذف صفوف الصلاحيات، وصفوف المنح. [لم أتحقق: هل يقبل `compare_baselines` تعريف «حذف صفوف مسموح»؟] |
| PG على 55432 فقط | `picpos_qa_v201_fresh` و`picpos_qa_v201_upgrade` | لا جداول ناقصة، ولا فائض غير مسجَّل، والمنح مرة واحدة عبر الإقلاع |
| حرّاس قائمة تُحدَّث | `pg_sync_hardened_tables_guard_test.dart` (مجموعة مثبتة)، و`alter_table_sync_columns_guard_test.dart`، و`sync_column_membership_guard_test.dart`، و`sync_coverage_guard_test.dart`، و`table_reservation_push_wiring_test.dart` (يُحذف)، و`role_grant_matrix_test`، و`api_routes_golden_test` [سابق] | — |
| جديد `older_client_200_compat_test.dart` | §10 | — |
| جديد حاسم للإذن | عدد `stock_movements` و`journal_entries` و`inventory_balances` قبل/بعد الإصدار والتأكيد والإلغاء | لا أثر مالي أو مخزني |
| جديد لـ و-8 | المحلِّل بمعامل الفرع (دالة نقية بلا جدول): `deny` يغلب `allow`، و`branch_id=0`، وطلب بلا فرع، ومنع التصعيد الذاتي | — |

---

## 10) التوافق بين الأجهزة

| الحالة | ما يحدث | ما يُبنى |
|---|---|---|
| **مضيف 201 ← عميل مكتبي 200 (سحب)** | العميل يرسل `X-Client-Schema: 200`. الخادم يجرّد الأعمدة الأحدث من صفوف السحب [قرأت `client_schema_gate.dart:30-45`]. والعميل يسقط أي مفتاح ليس عموداً محلياً، كخط دفاع ثانٍ [سابق] | **`columnsAddedAt[201]` (38 عموداً):** `sales_invoices{source, sales_order_id, original_invoice_id}`، `sales_orders{17}`، `sales_order_items{unit_name, quantity_in_base, line_no, invoiced_qty}`، `quotations{11}`، `quotation_items{unit_name, quantity_in_base, converted_qty}`. **ليس فيه:** `delivery_notes` و`delivery_note_items` و`user_branch_permissions` (جداول جديدة كلها لا يطلبها العميل)، ولا `user_branch_access.role_id` (لقطة خارج السحب العام، F16). سحب الجداول المتقاعدة يعيد قائمة فارغة ناجحة. **القائم اليوم** في `columnsAddedAt` مفتاح 196 فقط [قرأت] |
| **عميل 200 ← مضيف 201 (كتابة)** | إنشاء الفاتورة والطلب والعرض بحمولة قديمة يُقبل، والأعمدة الجديدة تبقى فارغة، والمضيف يختم `source`. الحقول غير المعروفة تُتجاهل بصمت [سابق `api_sales_handler.dart:58-71`] | `/api/bookings/apply-deposit` و`/api/table-reservations` يردّان **410 `bookings_retired`** برسالة عربية (F13). **إلغاء الفاتورة أو تعديلها أو حذفها** من 200 يُرفض برسالة عربية بحسب `invoice_edit_policy` (و-2)؛ معالجة الرفض في صندوقه الصادر [لم أتحقق] |
| **رد 4xx في صندوق صادر عميل 200** | يُتوقع أن ينتهي إلى قائمة الرسائل الميتة أو الفرز [لم أتحقق من `offline_sync_worker_drain`] | سطر في `older_client_200_compat_test`. البيع السريع لا يتراجع عند فشل التطبيق [سابق `checkout_controller.dart:356-371`] |
| **مضيف 200 ← عميل 201** | جداول 201 الجديدة: 403، فتُتخطّى بلا تقديم علامة (آمن). حقول الكتابة الجديدة تُتجاهل | **حارس ميزات على العميل:** إذن التسليم والمنح الفردية وحقول الطلب والعرض الجديدة **معطّلة** إذا كان `/api/system.schemaVersion < 201`، برسالة «تتطلب ترقية الخادم إلى 201». **ترتيب الترقية: المضيف أولاً** |
| **صلاحيات: عميل 200 ← مضيف 201** | عميل 200 يحسب صلاحياته محلياً من الدور فقط (بلا فرع) ويعرض أزراراً أكثر مما يسمح به المضيف | **الخادم هو الحكَم:** يفحص الفرع المشتق من المستند ويرفض برسالة. لا ثغرة |
| **صلاحيات: عميل 201 ← مضيف 200** | لا جدول منح على المضيف | المنح الفردية معطّلة (الحارس أعلاه) |
| **هاتف الكاشير والمستودع ← مضيف 201** | مسارات M1 بلا تغيير في العقد. `source='m1_pos'` يختمه الخادم. الصلاحيات تُحسب لفرع الجهاز | جولة V5 |
| **تطبيق المندوب `mobile/` والسحابة** | يمرّ عبر `server/` ثم `CloudDocumentPoster`، لا عبر `/api/sales` [سابق] | يُختم `cloud_rep` فقط. لا تغيير في `server/` في 201. الإذن على الهاتف ينتظر قناته (الملحق ب) |
| **عميل الويب** | يقرأ قاعدة المضيف عبر drift-remote بالبناء الذي يقدّمه المضيف نفسه [سابق] | لا عمل [استنتجت] |
| **عميل أقدم من 195** | 426 كما اليوم (`minSupported` = 195 [قرأت]) | — |
| **عميل 200 يغيّر حالة الطلب** | المسار القديم `PUT /api/sales-orders/<id>/status` يكتب الحالة فقط وبصلاحية `sales_edit` [سابق] | المضيف يتحقق من الانتقال ويطلب `sales_orders_approve` عند `confirmed` وعند مغادرته، ويكتب `approved_at/approved_by` (الملحق أ-9) |
| **عميل 200 يحذف طلباً مشتقاً من عرض** | — | المضيف يمنع حذف الطلب المرسل أو المعتمد مادياً (الإلغاء بسبب)، وللمسودة المشتقة يخفض `converted_qty` للعرض المصدر في المعاملة نفسها ويُلغي `quotation_id` بحذفها |

---

## 11) الحجم مقابل `file_size_ratchet`

(القياس بحذف CR، والحد 30720 للملف غير المسجَّل [سابق `file_size_ratchet_test.dart:12-59`]. **القيم منقولة من قياس 2026-11-23 على HEAD `fbe155a8` ولم تُعَد قراءتها هنا**، وأي تعديل غير ملتزم يلمسها يُعيد القياس في أول جلسة تنفيذ.)

| الملف | الآن / الحد | التغيير | الإجراء |
|---|---|---|---|
| `database.dart` | 40456 / 40457 | −5 أصناف −2 part، +3 أصناف +part، تبديل أسماء في `_syncHardenedTables`، +نداء `ensureSchemaV201` | **الاستخراج شرط قبل أي إضافة.** نقل `_syncHardenedTables` (`:683` [قرأت]، نحو 4.5KB) إلى part جديد `database_sync_hardened_tables.dart` كثابت خاص، ويبقى `syncHardenedTablesForTest` [لم أتحقق من كل المراجع] |
| `tables/sales_purchase_tables.dart` | 49450 / 49450 | +`source`، `sales_order_id`، `original_invoice_id` | **نقل `SalesOrders` و`SalesOrderItems` (`:561-606`، نحو 3.3KB) إلى `tables/sales_order_tables.dart` الجديد** قبل الإضافة. اسم الجدول لا يتغير |
| `tables/quotation_tables.dart` | 2821 / 30720 | +~1.5KB | — |
| `tables/auth_tables.dart` | غير مفحوص | +سطر `role_id` | — |
| جديدة: `delivery_note_tables.dart`، `user_branch_permission_tables.dart` | — | ~5KB و~2KB | — |
| جديد `schema_v201.dart` (part: `ensureSchemaV201` والملء والصلاحيات والعلامة) | — | ~10–12KB | وملف مستقل `retired_bookings_drop.dart` لمهمة الإسقاط |
| `migrations/epoch_3_v196_v205.dart` | 2455 | +~1KB (نداءات فقط) | — |
| `migrations/epoch_3_v157_v166.dart` | غير مسجَّل | **ينقص** (تفريغ 159/161/162) | — |
| `database_startup.dart` | 89352 / 90430 | −فهرس الحجز، +نداءان | — |
| `database_schema_history.dart` | 7402 | +~1.2KB | — |
| `permission_codes.dart` | 92971 / 93672 | +≈1.8KB (16 كوداً جديداً)، −≈3.4KB | **الحذف قبل الإضافة، في الجلسة نفسها** |
| `role_grant_matrix.dart` | 29674 / 30720 (غير مسجَّل) | +≈1.1KB | **خطر تجاوز 30KB.** مجموعات v201 في `role_grant_matrix_v201.dart` تُبسط بـ`...`. [لم أتحقق: هل يقرأ `role_grant_matrix_test` نص المصفوفة حرفياً؟ يُفحص أولاً] |
| `database_seeder_permissions.dart` | 60874 / 62492 | +~0.5KB | — |
| `delta_pull_service.dart` | 75711 / 76374 | −حجز، +3×3 أسماء، +`parentFks`/`partyFkByTable`، +نقل `sales_orders` إلى `deltaOnlyTables` | تعليقات سطر واحد، والتفصيل في هذه الوثيقة |
| `permissions_dao.dart` / `api_user_context.dart` | غير مفحوص | معامل `branchId` اختياري | منطق الجدول الجديد في ملف جديد `permissions_branch_resolver.dart` |
| `api_sales_handler.dart` | 76804 / 77276 | قراءة الطلب المختار و`source` | منطق في ملف جديد `api_sales_v201_fields.dart`، ونداء واحد |
| `api_routes_m1_pos.dart` | 30157 / 30720 | +~40B | — |
| `distribution_model_schema.dart` | 34749 / 34749 | **لا يُمسّ** | — |
| `bookings_dao.dart` | 47401 | **يُحذف** | يُحذف سطره من خط الأساس |

---

## 12) ترتيب التنفيذ وملكية الملفات المشتركة

(حسب م-1: **201 ثم 202**؛ **تُسلَّم المستندات قبل 202**.)

| الموجة | العامل 1 | العامل 2 | البوابة |
|---|---|---|---|
| **P0 (بلا Drift)** | إذن التسليم: الواجهة والحساب النقي (حالتان، إصدار ثم تأكيد، إلغاء بسبب، المتبقي يطرح المفتوح) | الطلب والعرض: الكمية المفوترة والمحوَّلة والمتابعة والإلغاء الجزئي؛ محلِّل الصلاحيات بمعامل الفرع (دالة نقية) ومبدّل الفرع النشط؛ كود الملحق أ المستقل عن المخطط | **لقطات المالك ← إغلاق هذه الوثيقة (تم)** |
| **P1 (حصري)** | الجداول والأعمدة، والاستخراجات (§11)، وإزالة الأصناف وتعديلات F6، و`permission_codes`/المصفوفة/البذرة، والترحيل واختباراته، ثم **`build_runner` مرة واحدة** | تجهيز نسخة L2 بالحجوزات المحقونة وبيئة V6 | الترحيل والحرّاس خضراء |
| **P2** | المزامنة، و`columnsAddedAt`، و`kRetiredSyncTables`، وبدائل 410، و`last_client_schema` | مستودع إذن التسليم في **ملفات جديدة فقط** | توافق عميل 200 وPG |
| **P3** | إنفاذ الصلاحيات بالفرع (المفاصل الأربعة)، وربط الإذن بالفاتورة، وسياسة منع التعديل، ومسار تصحيح الدفع | الطلب والعرض: تحويل جزئي وإلغاء غير المفوتر وقبل/بعد | — |
| **P4** | «رصيد دائن» والأرصدة والمتاح للاسترداد وضوابط سند الصرف | الترقيم القابل للضبط؛ حساب الجهة المزدوجة والتحذير | — |
| **P5** | واجهة الصلاحيات الفردية لكل فرع؛ أداة نقل العرابين (بعد حسم ش-11 وم-2) | الإسقاط المؤجَّل | المجموعة الكاملة. **ثم تسليم المستندات** |
| **202** | تصميم سير العمل (يبدأ **الآن بالتوازي** وثيقةً)، ثم اعتماد الشركة له، ثم دورة التوليد الثانية | — | الملحق ب |

**الملفات المشتركة، ومالك كل منها (لا يلمسها غيره في الموجة نفسها):** `database.dart`، `tables/**`، `migrations/**`، `database_schema_history.dart`، `database_startup.dart`، `schema_v201.dart`، `permission_codes.dart`، `role_grant_matrix*.dart`، `database_seeder_permissions*.dart` ⇒ **P1 فقط** لعامل واحد. `delta_pull_service.dart`، `api_sync_pull_tables.dart`، `api_get_sync_pull.dart`، `id_namespace_service.dart`، `web_table_policy.dart`، `client_schema_gate.dart`، `permission_sync_bridge.dart`، `lan_pairing_*.dart`، `database_pg_parity.dart` ⇒ **P2**. `api_handler.dart` (سطر تسجيل الموجّه) و`test/golden/api_routes.txt` و`offline_sync_worker_replay_*.dart` ⇒ بالتتابع بسطر لكل جلسة.

---

## 13) ما لا يدخل 201 (لكيلا تتضخم الدورة)

- `sales_invoices.sales_rep_id`: يحلّ محله `rep_employee_id` القائم (F1).
- `sales_invoices.quotation_id` (م-7)، و`sales_orders.converted_from_quotation_id` (يحلّ محله `quotation_id`)، و`sales_orders.order_type`، وعمود ملاحظات ثانٍ، و`approved_at/by` على **العرض**.
- `parties.supplier_account_id` وأي عمود حساب ثانٍ (م-6: صفّان).
- جدولا السلف (`customer_advances`، `customer_advance_movements`) وعمود `reserved_qty` وأعمدة عملة العربون (و-10: العملة الأساسية فقط).
- عملة على `commercial_papers` (و-10؛ [قرأت `commercial_finance_tables.dart`: لا عمود عملة اليوم]).
- `delivery_notes.receiver_name`، و`delivery_note_items.branch_id`، و`prep_status`، و`approved_at/by` على الإذن.
- `updated_at` على الجداول الجديدة، و`idempotency_key`، ويكفي `global_id`.
- فهرس على `sales_invoices.source`: يُضاف خاماً لاحقاً بلا توليد إن احتيج.
- `revision` و`workflow_status` على الطلب والعرض، وأعمدة نسخ المرفقات (`version_no`، `supersedes_global_id`، `is_locked`، `stage`)، وجداول سير العمل: **202** (الملحق ب).
- جدول أجزاء دفع الفاتورة `sales_invoice_payment_parts`: 202 إن أُكّد الشيك أو الرصيد ساقاً في المختلط.
- مزامنة `notifications`، وجداول الإذن في سحابة `server/`: 202 أو رهن قناة الهاتف.
- `CHECK` على أي عمود مضاف بـ`ALTER`. «إذن استلام» للمشتريات. تثبيت المستودع على المشتريات. جدول لتطبيق المندوب على الهاتف. تغيير `server/`.
- تصحيح `paid_unallocated` في مسار الحجز القديم: يُحذف المسار نفسه ويُسجَّل العيب للتاريخ.

---

## 14) قرارات المالك والشركة المحسومة

| # | القرار | أين طُبِّق |
|---|---|---|
| م-1 (2026-11-24) | دورتان 201 ثم 202؛ المستندات قبل 202 | §12، الملحق ب |
| م-3 | مدير مالي بفروعه المربوطة؛ مدير النظام عام | §3-أ، §9-أ.6، الملحق أ-10 |
| م-6 | الجهة المزدوجة صفّان بلا عمود | §13، الملحق أ-8 |
| م-7 | التحويل الجزئي للعرض عبر الطلب فقط | §4، §5، §6 |
| و-8 (الشركة، مؤكَّد مرتين) | صلاحيات فردية لكل مستخدم وفرع | §3 |
| م-8 إلى م-17 (من النسخة 1، ما بقي سارياً) | م-9: `cancel_reason` (يُوسَّع إلى `cancelled_at/by`)؛ م-11 `quotes_manage` للمتقدم والمدير؛ م-12 `sales_orders_approve` للمدير؛ م-13 `approved_at/by` و`line_no`؛ م-15 `delivered_at` بلا اسم مستلم؛ م-17 لا إعادة للمنزوع. **تسقط بسقوط السلفة:** م-8 (شيك السلفة)، م-10 (المصادرة)، م-14 (عملة السلفة)، م-16 (السلفة على مستوى العميل) | §5، §6، §8 |
| (ج) | `delivery_note_items.invoice_item_id` بلا FK | §2-ب |
| و-1 إلى و-11 | الجدول في الملف المرافق | changelog §1 |

---

## 15) حدود هذه الوثيقة

- **لم يُشغَّل أي اختبار ولا بناء.** «يفشل أولاً» في §9-ج خطة لا نتيجة.
- **ما قرأته بنفسي في هذه الجلسة:** `auth_tables.dart` (الأدوار والمستخدمون والوصول)، و`sales_purchase_tables.dart` (الأطراف والفاتورة والطلب)، و`quotation_tables.dart`، و`client_schema_gate.dart`، و`user_branch_access_sync_strategy.dart`، وأرقام أسطر `sync_tiers.dart` و`delta_pull_service.dart` بالبحث، و`user_dao.dart:535-594`، و`permissions_dao.dart:205-299`، و`permission_codes.dart` (وجود الأكواد)، و`permission_sync_bridge.dart`، و`branch_dedup_extension.dart`، و`distribution_model_schema.dart:1-90`، وسوابق `ALTER … INTEGER`، وملفات الشركة (`reply.txt` 83-94، `ans.txt` 213-290، `fin.txt`، `wf.txt`).
- **قراءة القرّاء المساعدين والتقرير** (الموسومة «قارئ»/«سابق») لم أُعِد فتحها: أسطر المحلِّل خارج ما قرأته (600 موضع، `api_user_context`)، و`role_grant_preflight_service`، والترحيل والنسخة الاحتياطية، والمزامنة وقوائمها، والأوراق التجارية.
- **[لم أتحقق] وتُحسم في أول جلسة تنفيذ:**
  - أثر حذف `SalesOrderSyncStrategy` على `GET /api/sales-orders`.
  - هل يقرأ `getPartyStatement` قيود اليومية، وهل يحرّك القيد اليدوي رصيد الطرف (يحدد شكل نقل العرابين، الملحق أ-6).
  - صيغة نص رابط المردود في `notes` (لملء `original_invoice_id`).
  - ترتيب سحب `roles` على عميل ينشئ جهازاً جديداً قبل اللقطة (المنطق في الاستراتيجية يتخطى الصفوف المعلَّقة).
  - هل يقبل `compare_baselines` تعريف «حذف صفوف مسموح».
  - معالجة رفض 4xx في الصندوق الصادر لعميل 200، وهل تسحب تطبيقات الهاتف جداول الحجز.
  - دالة إلغاء الفاتورة وهل تحذف أسطراً، ودالة دمج الأطراف و«تصفير النظام» مع الجداول المتقاعدة.
  - هل تصل فواتير سطح المكتب إلى السحابة `server/`.
  - الأثر الميداني لأسطر جداول غير مقصوصة بالفرع على عملاء الفروع.
  - أن مساري تعديل العرض والطلب على المضيف يكتبان الحقول الحاضرة فقط لحمولة عميل 200.
- **الأحكام المحاسبية** (توقيت الإيراد، قيد النقل، الضريبة) منقولة عن نص الشركة وليست رأياً محاسبياً. و-3 وو-5 وو-10 وو-11 كلها تشترط اعتماد المحاسب، وهو لم يوقّع. **الرد الرابع غير موقَّع** (اسم المسؤول والتاريخ فارغان في الصفوف الأحد عشر، وسطر الاعتماد فارغ [قرأت `reply.txt:83-95`]).
- **الأعداد في §0** تتغير بعمود واحد لو عُكس أي قرار: م-7 (`sales_invoices.quotation_id`) أو م-6 (`parties.supplier_account_id`).

---

## ملحق أ: الكود خارج المخطط (قبل ربط الواجهات وبعده)

كله كود بلا عمود ولا جدول جديد، فلا يفتح دورة توليد. كل بند يُثبَت باختبار يُكتب فاشلاً أولاً. المراجع [سابق] من التقرير وتقريرَي الإصلاح ما لم يُوسَم خلافه، وأرقام أسطرها قد تحرّكت.

### أ-1 إزالة الحجز (منفَّذ في الشجرة غير الملتزمة وقت الكتابة)

- **الحالة:** حُذفت `reserveStock/releaseStock/reserveStockForOrder` وفرعا الحجز والتحرير، وأُضيف تصفير لمرة واحدة `zeroSalesOrderReservationsOnce()` على المضيف والمستقل فقط بعلم `so_reservation_zeroed_done` [سابق `sales_order_remove_reservation_report.md:9-31`]. الملفات المعدَّلة غير الملتزمة تشمل `sales_orders_dao.dart` و`inventory_dao.dart` و`sales_order_flow.dart` [قرأت `git status`].
- **ما بقي عمداً:** شرط الخصم الذي يطرح المحجوز، والعمود `reserved_quantity` نفسه.
- **ما لم يتحقق** بحسب تقريره: مزامنة التصفير بين مضيف وعميل حقيقيين، PG مضيفاً، قاعدة المالك.
- **المتبقي:** الالتزام بعد اكتمال البوابة الكاملة (قرار م-9 في التقرير)، وسطر في دليل الترقية. **لا يخص المخطط:** `sales_order_items.reserved_qty` سقط.

### أ-2 إصلاح سند الصرف للعميل (قيد التحقق)

- **الحالة:** ثبت العيب (قبض 500 ثم صرف 500 أعطى −1000 بدل 0) وأُصلح للعميل الخالص؛ الطرف المزدوج أُبقي باتجاه المورد [سابق `customer_payment_voucher_defect_report.md:4-7`]. الملفات `treasury_voucher_dao.dart` و`party_transactions_dao.dart` معدَّلة غير ملتزمة [قرأت `git status`].
- **المتبقي:** (1) اختيار الصفة صراحةً في حوار السند للطرف المزدوج القائم. (2) سند التحويل المحاسبي ما زال يطرح رصيد العميل (`voucher_account_transfer_dao.dart:171-174`). (3) حذف سند الخزنة يعكس الخزنة والقيد دون رصيد الطرف (`treasury_reports_dao.dart:351-445`). (4) عند غياب الحساب الفرعي يسقط قيد صرف العميل على الدائنين العام (`treasury_voucher_dao.dart:767-786`). (5) تصحيح السندات القديمة المتأثرة ترحيل يعتمده المحاسب. (6) ضوابط الاسترداد (أ-5).

### أ-3 سياسة منع تعديل وإلغاء الفاتورة (و-2)

إعداد `invoice_edit_policy` (`locked` لهذه الشركة؛ **سياسة بإعداد لا حذف كود**). عند `locked` يُرفض على المضيف وفي الـDAO وتُخفى الأزرار:

| المسار | الدليل [سابق] |
|---|---|
| `voidSalesInvoice` و`deleteSalesInvoice` | `sales_actions_dao.dart:176-421,474` |
| `updateFullSalesInvoice` | `sales_repository_impl.dart:681-865` |
| `updateSalesInvoice` (بلا مستدعٍ إنتاجي) | `sales_invoice_edit_dao.dart:61` |
| `POST /api/sales/void` و`DELETE /api/sales/<id>` | `api_routes_write.dart:23,28` |
| أزرار التعديل والحذف والحذف الجماعي | `sales_invoices_table.dart:679-706`، `sales_batch_action_bar.dart:68-144` |
| عمليات الصندوق الصادر `sales/void`، `sales/delete`، `sales/update` | `offline_sync_worker_replay.dart:34-52` |

- **الاستثناء الوحيد:** `updateSalesInvoicePayment` بعد إكماله: كود `sales_invoice_correct_payment`، سبب إلزامي، سجل في `field_audit_logs`، مجموع السيقان = `paid`، لا `credit` هدفاً أو مصدراً، **دون تغيير إجمالي المدفوع** (نقل بين وسائل قبض فقط)، الخزنة الأصلية لا الافتراضية، معالجة الساق التي تُتخطى بصمت عند غياب خزنة افتراضية، مسار مضيف جديد.
- **لا يمسّه المنع:** الطلبات المعلّقة وطلبات الطاولات قبل الدفع (ليست فواتير).
- **المردود:** يكتب `original_invoice_id` بعد 201. سقف الكمية قائم؛ سقف **القيمة** (`fin.txt:28`) [لم أتحقق].
- **تقرير الوردية:** سطر مستقل «مردود تصحيحي في الوردية نفسها»، وتأكيد قبل الترحيل في POS يعرض الإجمالي وطريقة الدفع.
- **الحكم على الخادم:** عميل 200 يرسل إلغاءً فيُرفض برسالة عربية.

### أ-4 الأرصدة وقسم الشيكات غير المحصلة أسفل الكشف (و-5)

- **القائم [قرأت التقرير؛ سابق]:** الاستلام يخفض `parties.balance` (`commercial_papers_dao.dart:764-766`) والارتداد يعيده (`:792`) والتحصيل يحرّك الخزنة فقط (`:774-781`)؛ **و-5 يطابق القائم**. لا مخطط.
- **المطلوب:** قسم أسفل الكشف **لا يدخل الرصيد الجاري**:
  - **الصفوف:** الأوراق الواردة للطرف غير المحصَّلة: `pending`، `in_portfolio`، `deposited`، `deposited_for_collection` [قائمة الحالات تُراجع مقابل الكود قبل التنفيذ؛ التعليق في `commercial_finance_tables.dart` يذكر `partially_cashed` و`endorsed` أيضاً].
  - **الأعمدة:** الرقم (`paperNumber`)، البنك (`bankName`)، الاستحقاق (`dueDate`)، القيمة (`amount`) [أعمدة قائمة].
  - **التذييل:** العدد والإجمالي.
  - **ثلاثة أرقام لا خمسة** (توفيق ت-1): **الرصيد** (يشمل الشيكات)، **منها شيكات غير محصلة** (بيان لا خصم)، **المتاح للاسترداد** = الدائن − غير المحصل، بحد أدنى صفر.
- **تنبيه:** تصفية الكشف بالفرع لا تشمل الأوراق اليوم؛ `commercial_papers.branch_id` موجود (`:95` [قرأت])، فالتصفية ممكنة بلا مخطط.
- **عيوب أوراق قائمة تدخل صلب و-5** [سابق]: إلغاء ورقة `pending` لا يعكس قيدها؛ التحصيل الجزئي يكتب فوق المبلغ؛ إعادة إيداع مرتد ثم تحصيله يقيّد ثانية؛ والسند مع الورقة غير ذرّيين في شاشة سند القبض. **«التحصيل لا يكرر الأثر»** يحتاج اختبار كل انتقال حالة.
- **«رصيد دائن» طريقةَ دفع (و-7):** `paymentMethod = 'credit_balance'` و`paid = 0`، والقيد وأثر الرصيد كالآجل تماماً، بلا سند ولا حركة خزنة. الشرط على المضيف تحت قفل صف الطرف على PG: الرصيد الدائن ≥ قيمة الفاتورة، وإلا فهي آجلة عادية تخضع للسقف. لا يُرفع `paid` وإلا استُعمل الرصيد مرتين [استنتجت]. الأثر الجانبي: تظهر «غير مدفوعة» في القوائم وأعمار الديون، فيُطبَّق افتراضياً بالأقدم (FIFO) عند القراءة مع شارة «على الحساب». يُوحَّد `mixed`/`multiple` في قيمة واحدة، وتُرفض من غير مصدر POS (تعتمد على `sales_invoices.source`).

### أ-5 استرداد العربون بسند الصرف القائم (و-11)

لا شاشة. الاسترداد سند صرف للعميل برمز `customer_refund`، وضوابطه (صلاحية، سبب إلزامي، سقف «المتاح للاسترداد» بصيغة أ-4) على المضيف تحت قفل صف الطرف. **المصادرة:** لا شيء يُبنى؛ إن احتاجها المحاسب فقيد يومية يدوي (مدين حساب العميل / دائن حساب إيراد يختاره). **تنبيه:** أسطر القيود لا تحمل معرّف طرف، فقيد يدوي على حساب العميل الفرعي لا يحرّك `parties.balance` [سابق]. [لم أتحقق: هل يوفّر القيد اليدوي ربطاً بالطرف؟]. إن لم يوفّر فيلزم مسار «تسوية رصيد طرف» صغير.

### أ-6 نقل العرابين القديمة من 2134 بقيد لكل عربون (و-11)

**أداة يشغّلها المشغّل على المضيف، لا خطوة ترحيل.** الشركة تشترط «قيد معتمد» و«نسخة احتياطية ومطابقة قبل وبعد» واعتماد المحاسب (`reply.txt:94`)؛ ترقية صامتة لا تحقق ذلك. وهي تنقض قرار المالك القديم «دون قيد جديد» (النسخة 1، (ب))، وهذا مقصود بنص و-11.

| المرحلة | ما تفعله |
|---|---|
| 1. جرد (قراءة فقط) | العرابين المحتجزة بشرط S1 (§7-ب). لكل عربون: العميل، المبلغ، التاريخ، رقم سند القبض إن طابق. ورصيد 2134 في الأستاذ. يُصدَّر CSV للمحاسب |
| 2. مطابقة قبل | مجموع الجرد مقابل رصيد 2134. الفرق يُعرض ولا يُخفى. عرابين بلا `party_id` في قائمة مستقلة |
| 3. نسخة احتياطية | SQLite: `takePreMigrationBackup`، وفشلها يوقف. PG: تأكيد يدوي بتشغيل `backup_postgres.ps1` |
| 4. التنفيذ (معاملة لكل عربون) | قيد: مدين 2134 / دائن الحساب الفرعي للعميل، و`adjustPartyBalance(-المبلغ)`. نوع المرجع `legacy_deposit_transfer` ومرجعه معرّف الحجز. البيان يحمل رقم الحجز وتاريخ العربون الأصلي ورقم سند القبض |
| 5. منع الازدواج | قبل كل قيد: هل يوجد قيد بالنوع والمرجع نفسيهما؟ و`global_id` القيد مشتق من `global_id` الحجز فإعادة التشغيل لا تكرر. عميل الشبكة لا يشغّل الأداة |
| 6. مطابقة بعد | 2134 نقص بمجموع المنقول؛ مجموع أرصدة العملاء الدائنة زاد به؛ ميزان المراجعة متزن؛ عدد القيود = عدد المنقول. تقرير موقَّع |

- **تاريخ القيد:** تاريخ التنفيذ (فترة مفتوحة) والتاريخ الأصلي في البيان؛ قيد بتاريخ أصلي قد يقع في فترة مقفلة [استنتجت]. (ش-11 للشركة).
- **بلا عميل:** لا يُنقل؛ يبقى في 2134 ويُدرج في تقرير للمحاسب موقَّع، وهو ما يُحتسب «مُدرجاً» في الشرط 2.
- **مصدر البيانات:** جداول الحجوزات باقية فعلياً بعد إزالة أصنافها، فالأداة تقرؤها بـSQL خام مشروط بوجود الجدول.
- **كيف يظهر في الكشف:** القيد لا يظهر في `getPartyStatement` إن كان الكشف يُبنى من الفواتير والسندات والأوراق فقط [استنتجت، لم أفتح الدالة]. **يُحسم بقراءة الدالة قبل التصميم التفصيلي**: يقرأ الكشف هذا النوع من القيود، أو يُكتب النقل سنداً لا قيداً. لا أثر على الأعمدة في الحالتين.

### أ-7 الترقيم القابل للضبط (هـ-1)

- **القائم:** `document_sequences(prefix PK, next_value)`؛ عدّاد لا يتراجع، تخصيص داخل معاملة، قفل `FOR UPDATE` على PG، المضيف هو المخصِّص [سابق].
- **بلا مخطط:** مفتاح النطاق = نص البادئة (نوع + رمز فرع اختياري + سنة اختيارية، بطول 20). الإعدادات لكل نوع في `settings`: النطاق (شركة/فرع)، الإعادة السنوية، بادئة المستند، رقم البداية.
- **للمستندات الثلاثة الجديدة فقط** (إذن، طلب، عرض): «لا تغيير للأرقام القديمة أو تسلسل الفواتير الضريبية» (`ans.txt:280`). العروض ترقَّم اليوم `Q-yyyymmdd-` وإعداد `prefix_quotation` بلا أثر: يُوحَّد مع المسار الجديد.

### أ-8 الحساب التلقائي للجهة المزدوجة والتحذير قبل الحفظ (و-4، م-6)

- **القائم [قارئ]:** الحساب التلقائي قائم ودائم التشغيل (`insertParty` ينشئ حساباً فرعياً ويكتب `parties.accountId` في معاملة واحدة [قرأت العمود `sales_purchase_tables.dart:90`]): الأب 1121 للذمم المدينة و2111 للدائنة؛ الرقم `CUST-00042` ينعكس `1121-00042`؛ الفرادة بالكود (يزيد اللاحقة حتى 100 مرة) لا بالقاعدة. تكرار الاسم مسموح أصلاً (لا قيد على `name`).
- **المطلوب (كله كود):**
  1. **الجهة المزدوجة الجديدة صفّان** في `parties` بالاسم نفسه: صف عميل (`is_customer`) وصف مورد (`is_supplier`)، لكل منهما حسابه ورصيده وكشفه. **منع إنشاء طرف بالصفتين معاً** (`isCustomer && isSupplier`). التحذير يعرض «موجود كمورد برقم كذا».
  2. **الأطراف المزدوجة القائمة** تبقى كما هي (لا دمج ولا حذف تلقائي) وتظهر في تقرير خاص؛ فصلها يدوي بقيد نقل رصيد يعتمده المحاسب؛ ويلزم اختيار الصفة صراحةً في حوار سند الصرف.
  3. **تحذير قبل الحفظ** يعرض الأسماء المطابقة وأرقام حساباتها، في حواري الإضافة وفي إنشاء POS السريع. **تكرار الاسم مسموح بتحذير.**
  4. **تقرير التكرارات** بأرقام الحسابات في شاشة تقارير، لا أداة إدارية [قارئ `party_dedup_dao.dart:27-55`].
  5. **فهرس `ux_accounts_code`** (§9-أ.4) بعد فحص التكرارات.
  6. **يبقى** تطابق الاسم **والهاتف** معاً حماية من النقر المزدوج في مسار المضيف؛ واستيراد Excel يصير تحذيراً (توصية ش-6 للشركة).
  7. دالة ثانية غير مستعملة تنشئ حسابين بترقيم مختلف ولا تكتب `accountId` (`parties_dao_ext.dart:74-154`) تُحذف أو تُوحَّد.
  8. `updateParty` استبدال صرف: تحويل عميل قائم إلى مورد أيضاً لا ينشئ حساباً (يُمنع بما أن الصفة هي الصف).
- **لا دمج** ولا ميزة دمج في هذه المرحلة.

### أ-9 فحص السقف عند اعتماد الطلب، وتحقق انتقال حالة الطلب (و-5)

- **القائم:** `enforceCreditLimit`: `party.balance + newCredit` مقابل الحد، بسياسة block/warn/off وصلاحية تجاوز (`credit_limit_guard.dart:67-122`) [سابق]. لا يُستدعى عند اعتماد الطلب.
- **المطلوب:** استدعاؤه في مسار `confirmed` على المضيف بـ`newCredit` = قيمة هذا الطلب إن كانت طريقته آجلة، **بلا تراكم** لطلبات أخرى معتمدة (و-5 «دون حجزه بالطلب»). الفحص عند إصدار الفاتورة هو الحاكم. **الشيك غير المحصل يحرّر السقف** لأنه خفض الرصيد عند الاستلام؛ لا تعديل.
- **ثغرة المسار القائم** `PUT /api/sales-orders/<id>/status` (`api_data_documents.dart:242-257`): يكتب الحالة فقط بلا تحقق انتقال وبصلاحية `sales_edit`، فيقبل `confirmed` ويتجاوز `sales_orders_approve`. **العلاج:** يتحقق من الانتقال، ويطلب `sales_orders_approve` عند `confirmed` وعند مغادرته، ويكتب `approved_at/approved_by` على المضيف. *(الجزء الخاص بالحجز يسقط بإزالته.)*
- **التحديثات الشرطية `rowsAffected`** لمنع التحويل المكرر: `invoiced_qty` و`converted_qty` بـ`UPDATE … SET x = x + ? WHERE id=? AND x + ? <= quantity`، و`rowsAffected = 0` ⇒ «تم تحويله مسبقاً»، داخل المعاملة (`sales_orders_dao.dart` و`quotations_dao.dart`).
- **قفل صف على PG:** `SELECT … FOR UPDATE` على صف الفاتورة عند إصدار/تأكيد إذن التسليم، وعلى صف الطرف عند «رصيد دائن» والاسترداد.
- **الإلغاء:** سبب إلزامي على الخادم، منع إلغاء المفوتر كلياً وإلغاء الجزء غير المفوتر فقط، منع حذف الطلب المرسل والمعتمد مادياً (حذف المضيف اليوم بلا فحص حالة [سابق])، ويُكتب `cancelled_at/by`.

### أ-10 م-3: وصول الفروع بالاسم

- تعديل `isFullBranchAccessUser`: يبقى المستخدم 1 ودور `مدير النظام`، ويُحذف `مدير مالي` [قرأت `user_dao.dart:565-571`]. و`getUserAccessibleBranchIds` يقرأ صفوفه من `user_branch_access` وفروع المناطق [قرأت `:576-588`].
- ما بقي من تجاوزات الأسماء (`_isAdminRole` في `permissions_dao.dart:213-215`) يبقى لمدير النظام.
- اختبار: «مدير مالي» بفرع واحد لا يرى غيره؛ ومدير النظام يرى الكل.

### أ-11 أكواد الصلاحيات (بيانات، بلا توليد)

الجدول النهائي في §8. المرحلة تُنفَّذ كالتالي: ثوابت `PermissionCodes` و`masterList` و`role_grant_matrix_v201.dart` والبذرة معاً (اختبار التطابق)، حذف الأكواد المتقاعدة قبل إضافة الجديدة في الجلسة نفسها، تنفيذ كل كود في `lib/presentation` أو `lib/core` وإلا `knownUnenforced` بسبب موثَّق. المنح الافتراضي للأكواد الحساسة المقترحة (`customer_refund`، `sales_invoice_correct_payment`، `user_permissions_manage`، `sales_orders_cancel`، `sales_orders_edit_approved`) لمدير النظام وحده.

### أ-12 نقاط عمل المحلِّل بلا بُعد فرع: المفاصل الأربعة لمعالجة ~600 موضع فحص (و-8)

**لا يُمسّ أي موضع نداء.** التعديل في أربعة مفاصل:

| # | المفصل | التعديل |
|---|---|---|
| 1 | `PermissionsDao.userHasPermission(userId, code)` و`getUserPermissionCodes(userId)` [قرأت `permissions_dao.dart:218,251`] | معامل `branchId` اختياري. بلا معامل = السلوك الحالي (المجموعة العامة + صفوف `branch_id=0`). المنطق النقي في `permissions_branch_resolver.dart` يُختبر بلا جدول |
| 2 | `ApiUserCtx.requirePermission` [سابق `api_user_context.dart:48-100`] | يستخرج الفرع **مرة واحدة** من الطلب: اقتران الهاتف (`lanDeviceBranchId`)، أو `branch_id` المقصوص لسطح المكتب (`api_branch_scope.dart:105-120`)، أو فرع المستند في مسارات الكتابة (الفاتورة، الإذن). **لا يُقبل فرع من العميل دون مطابقته بفروع المستخدم.** طلب بلا فرع قابل للاشتقاق ⇒ الصلاحية المطلوبة يجب أن تتحقق في فرع المستند |
| 3 | `currentUserPermissionsProvider` [سابق] | يراقب `activeBranchIdProvider`، وتُبطَل ذاكرته عند تبديل الفرع. **شرط سابق:** مبدّل فرع نشط لمن له أكثر من فرع على المضيف والمستقل (اليوم الفرع مشتق: أدنى فرع [سابق `auth_providers.dart:537-554`]) |
| 4 | حمولات الهواتف الثلاث [سابق `api_routes_m1_pos.dart:139-151`، `wh_read_handlers.dart:102-105`] | المسار يعرف فرع الجهاز فيمرّره للمحلِّل؛ لا تغيير في العقد |

**توابع المفاصل (كود):** قاعدتا منع التصعيد الذاتي (§3-ج)؛ إضافة `user_branch_access` و`user_branch_permissions` إلى `PermissionSyncBridge._permissionTables`؛ إعادة ربط `user_branch_permissions` في دمج الفروع وحذفها، ونسخ `role_id` في دمج `user_branch_access`؛ مسارات إدارة المنح (`GET/PUT /api/user-branch-permissions`، `PUT /api/user-branch-access/<user>/<branch>/role`) بكود `user_permissions_manage` مع كتابة `granted_by` و`reason` و`field_audit_logs`؛ اختبار «الصلاحية الفعلية» (تقرير لمستخدم وفرع)، و«نسخ صلاحيات فرع إلى فرع» في الواجهة. **واجهة الصلاحيات الفردية تدخل التسليم الأول** (و-8 مؤكَّد مرتين).

### أ-13 مرفقات طلب البيع (و-6) بالسياسة القائمة

القائم [سابق]: جدولا `attachments` و`attachment_blobs` منذ v176، الربط متعدد الأشكال `entityType` + `entityGlobalId`، التخزين داخل القاعدة، 5 ميغا للملف و10 ملفات للمستند، صور (jpeg/png/webp/gif/bmp) وPDF فقط. **بلا مخطط:** (1) إضافة كيان `sales_order` إلى `attachment_policy.dart` (واختبار العدّ من 9 إلى 10)؛ (2) تركيب `PicPosAttachmentsPanel` في `sales_order_form_picpos.dart`؛ (3) كود `sales_orders_attach`؛ (4) **فحص البايتات السحرية على المضيف** للأنواع المسموحة (اليوم المضيف يثق بـ`mimeType` العميل)؛ (5) سطر في دليل التشغيل: على تنصيبات PG لا نسخة احتياطية تلقائية للمرفقات.

### أ-14 بنود أخرى (كود، بلا مخطط)

- حمل `source` في حمولة التنزيل الأول أو عرض الفراغ «غير معروف».
- نقل `sales_orders` و`sales_order_items` إلى `deltaOnlyTables` وحذف `SalesOrderSyncStrategy`.
- `DeliveryNoteDraft.clientRequestId` (32 خانة سداسية) يُكتب في `global_id` كما هو.
- مطابقة `2134` في أداة S1 بسطر للنوع `legacy_deposit_transfer`.
- قبل التوليد: تقرير قراءة فقط على قاعدة حقيقية: العرابين المحتجزة في 2134، الأطراف المزدوجة، الأسماء المكررة، أرقام الحسابات المكررة.
- عيوب قائمة في الأوراق التجارية تُسجَّل (أ-4) ولا تُصلَح هنا.

---

## ملحق ب: ما يؤجَّل إلى 202 وما يجب ألا يتعارض معه 201

### ب-1 ما يؤجَّل إلى 202

| البند | السبب |
|---|---|
| **محرك سير العمل والموافقات V3** (9 إلى 11 جدولاً [سابق]: تعريف المسار وإصداراته، المراحل والانتقالات والشروط، تعيين الأدوار والمستخدمين، نسخة تشغيل المستند، مهام الموافقة، سجل القرارات والتفويضات والتنبيهات) | و-9: بعد المستندات، والتصميم يُقدَّم أولاً. القائم أبسط من المطلوب: أربعة جداول موافقات خطية بمستويات وعتبة مبلغ [قرأت التقرير `enterprise_tables.dart:94-181`] |
| **نسخ المرفقات والمرحلة والقفل** (`version_no`، `supersedes_global_id`، `is_locked`، `stage`) | لا معنى لـ«مرفق معتمد» قبل المحرك (`wf.txt:55`) |
| **Word وExcel في المرفقات** | يعاكس قرار «صورة وPDF» ويحتاج قراراً أمنياً؛ «أنواع المرفقات وحجمها وعددها ضمن التصميم» (`reply.txt:92`) |
| **`revision`** على الطلب والعرض (تجميد النسخة، `wf.txt:37`) و**`workflow_status`** | بلا محرك لا قارئ لهما، وإضافتهما بافتراضي 0 لا تفقد شيئاً. والأرجح أن `workflow_status` يعيش في جدول نسخة التشغيل |
| **`sales_invoice_payment_parts`** (أجزاء دفع الفاتورة) | **إن** أكدت الشركة الشيك أو الرصيد الدائن ساقاً داخل المختلط في POS (و-7 «للتأكيد»). التوصية ألا يُدرجا (الشيك بسند قبض، والرصيد طريقة مستقلة). المختلط القائم ثلاث سيقان |
| **عملة الشيك** (`commercial_papers.currency_id`…) | و-10: العربون بالعملة الأساسية فقط. «تفاصيل الشيكات الأجنبية والتسديد بعملة مختلفة تحتاج اعتماداً محاسبياً» [قرأت: لا عمود عملة اليوم]. إن أُقرّت فهي عمود في 202 |
| **مزامنة `notifications`** | إشعارات الارتداد تكفيها الشاشة في 201 |
| **جداول الإذن في السحابة `server/`** وقناة هاتف المندوب | رهن ش-2 |
| **مرفقات الهاتف** | لا عميل لـ`/api/attachments` على الهاتف |
| **تطبيق خريطة صلاحيات لكل فرع في السحابة** (`admin_users.permissions`) | يتطلب تغيير `server/` |
| **حقول التوقيع الإلكتروني للإذن** | د-1: توقيع ورقي حالياً |

### ب-2 قيود يجب ألا يتعارض معها 201 مستقبلاً

| # | القيد | الحالة في 201 |
|---|---|---|
| 1 | حالة المستند التجارية نص **بلا CHECK** على الطلب والعرض، فتسع «محوَّل جزئياً» و«مغلق» | متحقق (§5، §6) |
| 2 | **حالة سير العمل لا تدخل `status`** (`wf.txt:24`). لا تُستعمل `sent` القائمة بمعنى «قيد الموافقة»، ولا حالة ثالثة لإذن التسليم | قاعدة كود |
| 3 | كل مستند له `global_id`، والمحرك يشير إليه بـ(نوع الكيان + `global_id`) على نمط `attachments`. **تنبيه:** `approval_requests` القائم يشير بـ`entityId` رقماً محلياً [قرأت التقرير `enterprise_tables.dart:147-148`] وهذا لا يصلح بين الأجهزة، ويُصحَّح في 202 | متحقق |
| 4 | `approved_at/by` تعني «اكتمال الاعتماد» أياً كان مصدره، لا «اعتمده شخص واحد» | متحقق |
| 5 | لا قيد فريد ولا منطق يفترض معتمِداً واحداً | متحقق |
| 6 | الإلغاء يحفظ المستخدم والوقت والسبب على الصف نفسه (`wf.txt:51`) | `cancelled_at/by/reason` على الطلب والعرض والإذن |
| 7 | الصلاحية العامة منفصلة عن تعيين المهمة، «يجب تحقق الشرطين معاً» (`wf.txt:35`). «نطاق المرحلة» يُحمل على تعيين المهمة في المحرك لا على جدول المنح | `user_branch_permissions` بلا عمود مرحلة؛ `permission_code` نص فيصلح مرجعاً من المحرك |
| 8 | **لا إعادة منح ولا منح تلقائي للصلاحيات الحساسة** عند أي ترقية (`wf.txt:47`) | م-17 (§8) |
| 9 | أي جدول في 202 يشير إلى الطلب/العرض بـ(نوع + `global_id`) لا بمعرّف محلي، ولا يضيف FK إلى جداول المستندات في الطبقة 3 | قاعدة F3 |
| 10 | لا يُعاد توظيف `deliveredQuantity` ولا `followup_status` ولا `invoiced_qty` ولا `converted_qty` لأغراض المحرك | — |

---

## أسئلة ما زالت مفتوحة (لا تمس الأعمدة)

**بنود تحتاج اعتماد المحاسب أو الشركة** (و-3 وو-5 وو-10 وو-11 تشترطه نصاً، والملفات الثلاثة بلا توقيع):

| # | البند | الجهة | يعوق دورة التوليد؟ | يعوق بعدها |
|---|---|---|---|---|
| 1 | **و-3:** المعالجة المحاسبية للأثر عند ترحيل الفاتورة (توقيت الإيراد والتكلفة، الفوترة الإلكترونية) | المحاسب | **لا** | المراجعة المحاسبية للكود |
| 2 | **و-5:** صيغة «المتاح للاسترداد» وضوابط الاسترداد (ش-4، ش-5) | المحاسب والشركة | **لا** (تُبنى بالصيغة الأضيق وتُرخى) | واجهة الاسترداد |
| 3 | **و-10:** الشيكات الأجنبية والتسديد بعملة مختلفة | المحاسب | **لا**، لكن قد يضيف عموداً في 202 | — |
| 4 | **و-11:** قيد النقل والمعالجة الضريبية والتاريخ (ش-11) واعتماد القيود | المحاسب | **لا** | **تشغيل أداة النقل** وإسقاط الجداول (الشرط 2) |
| 5 | **التوقيع:** اسم المسؤول والتاريخ واعتماد الإدارة والمحاسب على الملفات الثلاثة (ش-13) | الشركة | **لا** (إجرائي) | «اعتماد نهائي» |
| 6 | **م-2:** موافقة المالك على نقل كل عربون بقيد (ينقض قراره (ب) القديم) | المالك | **لا** | أداة النقل |
| 7 | **ش-1:** هل يدخل الشيك أو الرصيد ساقاً في المختلط؟ | الشركة | **لا** | جدول أجزاء الدفع في 202 |
| 8 | **ش-2:** الإذن على هاتف المندوب دون اتصال، وقناته | الشركة | **لا** | قناة الهاتف و`server/` |
| 9 | **ش-3:** تصحيح «نقدي بدل آجل» يخرج من الاستثناء ويُعالج بمردود | الشركة | **لا** | — |
| 10 | **ش-6، ش-7:** الدمج الصامت بالاسم والهاتف؛ الجهات المزدوجة القائمة | الشركة | **لا** | — |
| 11 | **ش-8:** سند القبض الأجنبي كعربون | الشركة | **لا** | — |
| 12 | **ش-9:** أنواع المرفقات وحجمها وعددها (صور وPDF، 5MB، 10) | الشركة | **لا** | Word/Excel في 202 |
| 13 | **ش-10:** (أ) المنع يغلب المنح؟ (ب) فرع نشط واحد؟ (ج) مدير النظام عام؟ | الشركة | **لا** (الدلالة محسومة هنا بنعم للثلاثة) | الواجهة |
| 14 | **ش-12:** ملاحظات الإذن وعنوانه: عند الإصدار ثم تُجمَّد | الشركة | **لا** (العمودان باقيان) | — |
| 15 | إدراج `customer_refund` و`sales_invoice_correct_payment` في `criticalFinancialOps` | المالك | **لا** | إنفاذ الصلاحيات |
| 16 | المنح الافتراضي للأكواد الجديدة (§8) | المالك | **لا** (بيانات) | البذرة |
| 17 | هل يقرأ `getPartyStatement` القيود اليدوية؟ | قراءة كود | **لا** | تصميم أداة النقل |

**ما يعوق دورة التوليد وما لا يعوق:**

| الفئة | البنود |
|---|---|
| **يعوق دورة التوليد** | **لا شيء مفتوح.** حُسمت قرارات المالك الملزمة (م-1، م-3، م-6، م-7) وقرار و-8. شرط التنفيذ المادي الوحيد: **استخراج الملفات (§11)** قبل الإضافة، وحسم «هل يقرأ `role_grant_matrix_test` النص حرفياً» لبسط المصفوفة |
| **لا يعوق التوليد** | كل ما في الجدول أعلاه (1 إلى 17)؛ والملحق أ كله كود |
| **يعوق ما بعد التوليد** | أداة النقل (4، 6، 17)، وإسقاط الجداول (شرطا 2 و3)، وقناة الهاتف (8)، وجدول أجزاء الدفع (7)، وعمود عملة الشيك (3) إن أُقرّ |

**أي بند من هذه يتحول إلى عمود أو جدول بعد الإغلاق يحتاج موافقة المالك ودورة ثانية** (ويُرجَّح أن يركب دورة 202).
