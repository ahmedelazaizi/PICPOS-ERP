# وثيقة مخطط Drift 201 المجمَّع: وثيقة مغلقة — النسخة 1

> **قاعدة الإغلاق: لا يُضاف عمود أو جدول بعد هذه النقطة؛ أي إضافة تكلّف دورة build_runner ثانية وتحتاج موافقة المالك.**
> **تاريخ الإغلاق:** 2026-11-24. الوثيقة مغلقة بعد تطبيق [schema_201_architecture_review.md](<schema_201_architecture_review.md>) (36 تعديلاً حرفياً + البنود أ-1 إلى أ-8) وقرارات المالك المحسومة بتاريخ 2026-11-24 (م-8 إلى م-17 وقرار «العربون بالشيك»). سجل كل تعديل وتعارض: [schema_201_spec_changelog.md](<schema_201_spec_changelog.md>).
> **يُجمَّد بالإغلاق:** الأعمدة والجداول المعرَّفة في Drift (الأرقام في «الحجم النهائي» أدناه). ما يبقى مفتوحاً بعد الإغلاق كود فقط (الملحق أ) وأسئلة لا تمسّ المخطط (changelog §4).

**ما تغيّر عن المسودة (2026-11-21 ← النسخة 1):**
- **جداول:** `delivery_note_items.invoice_item_id` بلا مفتاح أجنبي (الخطأ الكاسر ق-2). حذف CHECK `delivery_notes.prep_status` وCHECK `customer_advances.source`. `customer_advances.created_by` صار `user_id`.
- **أعمدة جديدة:** `delivery_notes.delivered_at` (م-15)؛ `customer_advances`: `payment_method` و`commercial_paper_id` و`sales_order_id` (قرار العربون بالشيك)؛ `sales_orders`: `prices_include_tax` و`cancel_reason` و`approved_at` و`approved_by` (م-9، م-13)؛ `sales_order_items`: `reserved_qty` و`line_no` (م-13)؛ `quotations.cancel_reason` (م-9).
- **قيود:** `customer_advance_movements.kind` بخمس قيم (`apply/refund/forfeit/bounce/void`)؛ إزالة المفاتيح الأجنبية من `customer_advance_movements.invoice_id/journal_entry_id/reversal_entry_id` ومن `quotations.converted_to_sales_order_id`.
- **مزامنة:** `delivery_notes` في `_syncPullBranchColumn`؛ `parentFks` و`partyFkByTable`؛ `sales_orders` و`sales_order_items` إلى «دلتا فقط»؛ أعمدة `ALTER` تُعاد عند كل إقلاع.
- **صلاحيات:** `sales_orders_approve` (مدير النظام ومدير الفرع)، `customer_advances_receive`، `customer_advances_forfeit` (محجوز، بلا واجهة)؛ `quotes_manage` لا للكاشير الأساسي؛ ترقية 201 تمنح الأكواد الجديدة وحدها.
- **نص:** تحديث F3 وF13 وF5 وF10 و§2-ج و§11 والترويسة؛ حذف ثلاثة بنود محسومة من §15؛ إضافة «الملحق أ».

> **التاريخ الأصلي للمسودة:** 2026-11-21. **الشجرة:** HEAD `fbe155a8` (أُعيد القياس 2026-11-23)، وفيها 18 مدخلاً غير ملتزم من جلسات أخرى، ولا يقع أيٌّ منها في نطاق هذه الوثيقة. **النوع:** تصميم فقط. لم يُعدَّل كود، ولم يُشغَّل flutter ولا PG ولا الهاتف ولا build_runner.
> **الاسم:** الخارطة تسمّي هذه الوثيقة `schema_v201_spec.md` ([company_requests_roadmap.md:552](<company_requests_roadmap.md#L552>)). سُمّيت هنا `schema_201_spec.md` بطلب القائد، والمقصود وثيقة واحدة.
> **حالتها:** **مغلقة — النسخة 1.** جلسات 6-أ نُفِّذت للإذن والطلب والعرض ([delivery_note_ui_status.md](<delivery_note_ui_status.md>)، [order_quotation_ui_status.md](<order_quotation_ui_status.md>)). أُغلقت الوثيقة بعد تطبيق `schema_201_architecture_review.md` وموافقة المالك على أسئلته (2026-11-24). لا يُضاف عمود بعد الإغلاق.
> **القرارات المحسومة (لا تُكرَّر هنا كأسئلة):** الحذف الفعلي على إصدارين للمزامنة، (و) دورة توليد واحدة، إذن التسليم تحت «إدارة المندوبين» وعلى سطح المكتب فقط، وتثبيت المستودع ومركز الكلفة للمبيعات فقط.

**وسوم الدليل:**
- **[قرأت]** قرأته بنفسي في هذه الجلسة.
- **[قارئ]** نقله قارئ مساعد بمرجع ملف:سطر، ولم أُعِد قراءته.
- **[استنتاج]** مبني على ما سبق.
- **[لم أتحقق]** يحتاج تأكيداً في الجلسة المنفِّذة.

---

## 0) الخلاصة: ما يغيّره الكود في جدول الخارطة (S6B.1)

جدول الخارطة ([company_requests_roadmap.md:554-563](<company_requests_roadmap.md#L554-L563>)) كُتب قبل قراءة هذه المواضع. ثلاثة عشر تصحيحاً، وكلها تُنقص المخطط أو تمنع كسراً:

| # | ما وجدته | الأثر على 201 |
|---|---|---|
| F1 | المندوب موجود على الفاتورة كعمود خام `sales_invoices.rep_employee_id` (مع `route_id`) منذ v185. يُختم من مسار العميل، وتقرأه العمولات وتقارير المندوبين [قرأت [distribution_model_schema.dart:19-25,41-46](<../../lib/data/database/distribution_model_schema.dart#L19-L46>)، [:517-545](<../../lib/data/database/distribution_model_schema.dart#L517-L545>)؛ قارئ `hr_commission_dao.dart:6-7`] | **لا يُضاف `sales_rep_id`.** عمود ثانٍ يعني حقيقتين تتباعدان، وعمولةً تُحسب من غير ما اختاره المستخدم. الاختيار في الفاتورة يكتب الختم القائم عبر `stampDocumentRep(explicit:)`. الختم لا يُستبدل (COALESCE)، وهذا المطلوب تاريخياً |
| F2 | `sales_invoices.order_number` **موجود** ويعني «رقم الطلب اليومي 1..N» للمطاعم [قرأت [sales_purchase_tables.dart:395-396](<../../lib/data/database/tables/sales_purchase_tables.dart#L395-L396>)] | لا يُستعمل الاسم `order_number` لرقم طلب البيع. «رقم طلب البيع» على الفاتورة يُقرأ من الرابط القائم `sales_orders.converted_to_invoice_id` [قرأت [:578](<../../lib/data/database/tables/sales_purchase_tables.dart#L578>)]. البند 4 يشرح لماذا لا يُضاف `sales_order_id` |
| F3 | ترتيب السحب: `sales_invoices` (:109) ثم `sales_orders` (:112) ثم `quotations` (:114)، أما `employees` ففي الطبقة 6 (:189). `_upsertRow` يسجّل فشل الصف في سجل إعادة المحاولة: تُحجز علامة الجدول، ويُعاد خمس مرات بفاصل 30 ثانية، ثم يُكتب رسالة ميتة في `sync_conflict_log` [`delta_pull_service.dart:1213-1222`، `delta_pull_retry_ledger.dart:66-113`]. مفتاح خلفي يجمّد علامة الجدول ويملأ سجل التعارضات (مراجعة خارجية 2026-11-24، ت-3) [قرأت [delta_pull_service.dart:109-114,186-189](<../../lib/services/delta_pull_service.dart#L109-L189>)] | أي FK من جدول في الطبقة 3 إلى `employees`، أو من `sales_invoices` إلى `sales_orders`، **يجمّد علامة الجدول على العميل ويملأ سجل التعارضات**. لذلك أعمدة المندوب على الجداول القائمة بلا FK (مثل العمود الخام القائم)، ولا `sales_invoices.sales_order_id` بـFK |
| F4 | `quotations` يُسحب بعد `sales_orders` | رابط واحد فقط: `quotations.converted_to_sales_order_id` (الأب يُسحب قبل الابن). لا `sales_orders.converted_from_quotation_id` (كان في الخارطة: :560) |
| F5 | تعديل فاتورة المبيعات **يحذف كل أسطرها ويعيد إدراجها بمعرّفات جديدة** [قرأت [sales_invoice_edit_dao.dart:180-202](<../../lib/data/database/daos/sales_invoice_edit_dao.dart#L180-L202>)] | `delivery_note_items.invoice_item_id` كان سيكسر التعديل أو يتيتّم. **قاعدة إلزامية:** يُمنع تعديل فاتورة عليها إذن تسليم غير ملغى، على نمط منع تعديل الفاتورة ذات المرتجع (:130-135). **والعمود بلا مفتاح أجنبي** (ت-4، قرار المالك ج): أسطر الإذن الملغى تبقى، وتعديل الفاتورة بعد الإلغاء يحذف أسطرها. اللقطات تُبقي الإذن الملغى مقروءاً |
| F6 | الترحيلات v159 وv161 وv162 تستعمل أصناف Drift للحجوزات مباشرة (`m.createTable(bookings)` و`TableMigration(bookings…)`) [قرأت [epoch_3_v157_v166.dart:73-214](<../../lib/data/database/migrations/epoch_3_v157_v166.dart#L73-L214>)]. وعند كل إقلاع: `ensureReservationPartiesSchema()` [قرأت [database_startup.dart:49](<../../lib/data/database/database_startup.dart#L49>)]، وفهرس الحجز في `onCreate` [قرأت [database.dart:829](<../../lib/data/database/database.dart#L829>)] وفي `ensureSchemaDefaults` [قرأت [database_startup.dart:165](<../../lib/data/database/database_startup.dart#L165>)] | إزالة الأصناف **لا تجمّع** بلا تعديل هذه الخطوات. وتنصيبة 201 جديدة (بلا جداول حجز) **تفشل في الإقلاع**، لأن «no such table» ليس خطأً متسامَحاً [قرأت [database_migrations.dart:21-43](<../../lib/data/database/database_migrations.dart#L21-L43>)]. التفصيل في البند 6 |
| F7 | `sales_order_items` و`quotation_items` بلا `unit_name` ولا `quantity_in_base`، بخلاف `sales_invoice_items` [قرأت [sales_purchase_tables.dart:589-606](<../../lib/data/database/tables/sales_purchase_tables.dart#L589-L606>)، [quotation_tables.dart:34-51](<../../lib/data/database/tables/quotation_tables.dart#L34-L51>)، [:452-454](<../../lib/data/database/tables/sales_purchase_tables.dart#L452-L454>)] | ص6 فيها عمود «الوحدة». بدون العمودين تضيع الوحدة في سلسلة عرض ← طلب ← فاتورة. **يُضافان** (لم يذكرهما جدول الخارطة) |
| F8 | `lan_paired_devices` لا يحفظ مخطط الجهاز المعلَن [قرأت [lan_pairing_schema.dart:8-28](<../../lib/data/database/lan_pairing_schema.dart#L8-L28>)]، والترويسة `X-Client-Schema` تُقرأ عند السحب فقط [قارئ `api_get_sync_pull.dart:48-57`] | شرط الحذف (3) «كل الأجهزة أعلنت 201» غير قابل للتقييم اليوم. يُضاف عمود خام `last_client_schema` (لا Drift) |
| F9 | المطلوب «رصيد جزئي». أما الدالة القائمة فتطبّق العربون كاملاً، ولا تمسّ `paid_unallocated` [قارئ [bookings_dao.dart:767-795](<../../lib/data/database/daos/bookings_dao.dart#L767-L795>)]، رغم أن الثابت هو `paid = paid_unallocated + Σ allocations` [قرأت [sales_purchase_tables.dart:319-346](<../../lib/data/database/tables/sales_purchase_tables.dart#L319-L346>)] | جدولان بدل جدول: رأس السلفة وحركاتها. والتطبيق الجديد **يرفع `paid_unallocated` أيضاً**. هذا عيب قائم في مسار الحجز، يُسجَّل ولا يُصلَح هنا |
| F10 | الحجم: `sales_purchase_tables.dart` = 49450 = خط الأساس بالضبط، و`database.dart` = 40456 من 40457 (بايت واحد، أُعيد القياس 2026-11-23)، و`role_grant_matrix.dart` = 29674 (يبقى 1046 بايتاً قبل حد 30KB) [قرأت، قياس LF] | استخراج قبل الإضافة (البند 10). لا رفع لأي حد |
| F11 | العميل في وضع الشبكة نسخة من قاعدة الخادم. ونسخ العرابين محلياً عليه ينشئ سلفاً مكررة بـ`global_id` مختلف [استنتاج] | النسخ يقع فقط حيث `settings.network_mode <> 'client'`. المفتاح محلي للجهاز [قرأت [setting_sync_strategy.dart:105-113](<../../lib/services/sync/strategies/setting_sync_strategy.dart#L105-L113>)]. العميل يستلم السلف بالسحب |
| F12 | القاعدة الاصطناعية **لا تولّد حجوزات ولا طاولات** [قارئ `synthetic_db_howto.md:73`] | اختبار L2 لا يمتحن نسخ العرابين إلا إذا حُقنت حجوزات في **نسخة** من L2 قبل الترقية (البند 8) |
| F13 | **منفَّذ في S6D.1:** المسار `POST /api/bookings/apply-deposit` يرد 410 `bookings_retired` دائماً [`api_data_operations.dart:349-350`] (ت-5) | يبقى بديلاً لا يُحذف في هذه النسخة (البند 9). بهذا لا يصرف عميل 200 العربون مرتين بعد نسخه إلى `customer_advances` |

**الحجم النهائي للمخطط 201 (النسخة 1، محسوب من أعمدة الجداول في هذه الوثيقة، ويشمل `id` وأعمدة المزامنة الخمسة و`created_at`):**
- **أربعة جداول Drift جديدة (76 عموداً):**
  - `delivery_notes`: 25 عموداً (يشمل `delivered_at`).
  - `delivery_note_items`: 14.
  - `customer_advances`: 19 (يشمل `payment_method` و`commercial_paper_id` و`sales_order_id`، و`user_id` بدل `created_by`).
  - `customer_advance_movements`: 18.
- **أعمدة مضافة على جداول قائمة (30 عموداً):**
  - **عمود واحد على `sales_invoices`:** `source`.
  - **أربعة عشر عموداً على `sales_orders`** (العشرة + `prices_include_tax` + `cancel_reason` + `approved_at` + `approved_by`)، **وأربعة على `sales_order_items`** (`unit_name` و`quantity_in_base` و`reserved_qty` و`line_no`).
  - **تسعة أعمدة على `quotations`** (الثمانية، منها `rep_employee_id` و`customer_ref` بقرار المالك 2026-11-23، + `cancel_reason`)، **واثنان على `quotation_items`.**
- **المجموع في Drift: أربعة جداول جديدة و106 أعمدة (76 + 30).**
- **إزالة خمسة أصناف حجوزات من Drift.**
- **عمود خام واحد خارج Drift:** `lan_paired_devices.last_client_schema`.
- **فهارس ونقل بيانات وصلاحيات** عبر SQL خام لا تحتاج توليداً.

**مبدأ يخفف ضغط «الإغلاق»:** ما يحتاج `build_runner` هو **الجداول والأعمدة المعرَّفة في Drift** فقط. أما الفهارس الخام (`CREATE INDEX IF NOT EXISTS`) وأكواد الصلاحيات (بيانات `masterList`) والإعدادات والأعمدة الخام خارج Drift، فتُضاف لاحقاً بلا دورة ثانية، على نمط `distribution_model_schema.dart:5-6` [قرأت]. الإغلاق إذن يجمّد **الأعمدة** وحدها.

---

## 1) أنماط مشتركة (تسري على كل الجداول الجديدة)

**أعمدة المزامنة الخمسة** (لا mixin، كل جدول يكتبها في مكانها) [قرأت [sales_purchase_tables.dart:580-584](<../../lib/data/database/tables/sales_purchase_tables.dart#L580-L584>)، [quotation_tables.dart:24-29](<../../lib/data/database/tables/quotation_tables.dart#L24-L29>)]:

| العمود | Drift | ملاحظة |
|---|---|---|
| `global_id` | `text().nullable().unique()` | UUIDv7. يُكتب عند الإدراج دائماً (`UuidV7.generate()`) |
| `last_modified_at` | `dateTime().nullable()` | يختمه مُشغِّل `<t>_bump_version` على SQLite ومُشغِّل PG |
| `deleted_at` | `dateTime().nullable()` | علامة حذف للمزامنة |
| `origin_client_id` | `text().nullable()` | دور «الجهاز» (لا عمود `device_id`) |
| `row_version` | `integer().withDefault(const Constant(0))` | — |

- **`created_at`:** `dateTime().withDefault(currentDateAndTime)`.
- **`updated_at`:** **لا يُضاف**. نمط `SalesOrders` و`Quotations` بدونه، و`last_modified_at` يكفي [قرأت].
- **المعرّف:** `integer().autoIncrement()`، ويُسجَّل في `IdNamespaceService.namespacedTables` لأرضية المليار على العميل [قرأت [id_namespace_service.dart:36-48](<../../lib/services/id_namespace_service.dart#L36-L48>)].
- **CHECK:** عبر `customConstraints` على نمط `Bookings` [قرأت [booking_tables.dart:212-217](<../../lib/data/database/tables/booking_tables.dart#L212-L217>)]. **لا CHECK على الأعمدة المضافة بـ`ALTER`.** السبب أن الإضافة لا تعيد بناء الجدول، فتتفاوت التنصيبة الجديدة عن المرقّاة. القيم تُفرض في الكاتب، ويثبتها اختبار. **ولا CHECK على قائمة قيم نصية في جدول مُزامَن** إلا دورة حياة مغلقة (`delivery_notes.status`، `customer_advance_movements.kind`): قيمة جديدة من مضيف أحدث تُرفض على عميل أقدم (ت-7، مراجعة خارجية 2026-11-24).
- **الفهارس:** العادية عبر `@TableIndex`، فتصلها مطابقة PG. **الفريدة الجزئية** (`WHERE deleted_at IS NULL`) خام في `ensureSchemaV201()`، على نمط v167 [قرأت [epoch_3_v167_v173.dart:68-75](<../../lib/data/database/migrations/epoch_3_v167_v173.dart#L68-L75>)].
- **قاعدة المفاتيح الأجنبية (من F3):** FK الجدول الجديد مسموح فقط إلى جدول يُسحب **قبله** في `DeltaPullService.pullTables`، **ولا يقصّه الخادم بالفرع أضيق من الابن** (`_syncPullBranchColumn`)، **ولا يُحذف صلباً**. ما عدا ذلك عمود `integer` بمرجع منطقي (ت-8). وأعمدة المندوب على الجداول القائمة في الطبقة 3 **بلا FK**.
- **الوصول:** كل كود جديد يعمل عبر أصناف عادية فوق `AppDatabase` أو extensions داخل `part`. **لا `@DriftAccessor` جديد**، فهو يحتاج دورة توليد ثانية [قرأت [company_requests_roadmap.md:580](<company_requests_roadmap.md#L580>)].

---

## 2) سند (إذن) التسليم

**الملف الجديد:** `lib/data/database/tables/delivery_note_tables.dart` (part). لا تصادم أسماء: `delivery_tables.dart` يحوي `DeliveryCompanies` و`Couriers` فقط [قارئ `delivery_tables.dart:3,18`].

**الاسم:** `delivery_note_items` لا `delivery_note_lines`، اتساقاً مع `*_items` في الجداول الشقيقة ومع الخارطة. إن أصرّ القائد على `_lines` فهو تغيير اسم قبل الإغلاق.

### 2-أ `delivery_notes`

| العمود | Drift | القيود | المصدر/الملاحظة |
|---|---|---|---|
| `id` | int autoIncrement | PK | — |
| `note_number` | `text().withLength(max: 50)` | NOT NULL، وفريد جزئي خام `WHERE deleted_at IS NULL` | `allocateDocumentNumber(prefix:'DO-', table:'delivery_notes', column:'note_number', width:7)` داخل معاملة الإدراج [قارئ `document_sequence_allocator.dart:121-141`]. وعلى العميل `peekDocumentNumber`، والخادم يخصّص الرقم، على نمط `sales_orders_dao.dart:102-110` [قرأت] |
| `note_date` | dateTime | NOT NULL | — |
| `invoice_id` | int `.references(SalesInvoices,#id)` | NOT NULL | الفاتورة تُسحب قبله |
| `party_id` | int nullable `.references(Parties,#id)` | — | لقطة من `invoices.customer_id` |
| `warehouse_id` | int `.references(Warehouses,#id)` | NOT NULL | لقطة **للفلترة وحصر المستودعات**، ولا يُقرأ لأي حركة (ت-10) |
| `branch_id` | int nullable `.references(Branches,#id)` | — | من الفاتورة |
| `rep_employee_id` | int nullable `.references(Employees,#id)` | — | الاسم موحّد مع الختم (F1). FK مسموح لأن الجدول يُسحب بعد `employees` (البند 2-ج). الافتراضي: ختم الفاتورة |
| `status` | `text().withDefault('draft')` | CHECK `IN ('draft','approved','cancelled')` | — |
| `prep_status` | `text().withDefault('preparing')` | **بلا CHECK.** القيم تُفرض في الكاتب (`DeliveryPrepStatus`) (ت-9، أ-7) | «قيد التجهيز / جاهز للتسليم / سُلِّم» (هـ-9). قائمة قابلة للتوسّع في جدول مُزامَن |
| `delivered_at` | `dateTime().nullable()` | بلا CHECK | تاريخ التسليم الفعلي لتقارير التتبع (م-15، قرار المالك 2026-11-24). **لا `receiver_name`**: ليس في تصميم ص7. يُكتب عند `prep_status='delivered'` في الكاتب |
| `notes` | text nullable | — | «ملاحظات إذن التسليم» |
| `delivery_address` | `text().nullable()` | nullable، افتراضي NULL، بلا CHECK | «عنوان التسليم» — نصٌّ حرٌّ متعدّد الأسطر. **قرار المالك 2026-11-22:** عمودٌ مستقلّ على `delivery_notes` ولا يُدمَج في `notes`. تستهلكه الواجهة (`DeliveryNoteDraft.deliveryAddress`، حقل `delivery_note_address`). يلزم دفعُه/سحبُه مع بقية أعمدة الجدول (لا قائمةَ مزامنةٍ مستقلّة) |
| `user_id` | int `.references(Users,#id)` | NOT NULL | المنشئ |
| `approved_at` / `approved_by` | dateTime / int → Users، nullable | CHECK `status <> 'approved' OR approved_at IS NOT NULL` | — |
| `cancelled_at` / `cancelled_by` / `cancel_reason` | nullable | CHECK `status <> 'cancelled' OR cancelled_at IS NOT NULL` | الإلغاء بصلاحية مستقلة |
| `created_at` + أعمدة المزامنة الخمسة | — | — | البند 1 |

**الفهارس:**
- `@TableIndex`: `idx_delivery_notes_invoice(invoice_id)` و`idx_delivery_notes_date(note_date)` و`idx_delivery_notes_party(party_id)`.
- خام: `ux_delivery_notes_number` فريد جزئي.

### 2-ب `delivery_note_items`

| العمود | Drift | القيود | الملاحظة |
|---|---|---|---|
| `id` | int autoIncrement | PK | — |
| `note_id` | int → DeliveryNotes | NOT NULL | — |
| `invoice_item_id` | `integer()` **بلا مفتاح أجنبي** (عمود عادي) | NOT NULL | مرجع منطقي. يُعاد ربطه محلياً عبر `DeltaPullReconcile.parentFks` (ت-11، أ-1). **السبب:** تعديل الفاتورة يحذف أسطرها حذفاً صلباً والمفاتيح الأجنبية مفعّلة، فمفتاح هنا يكسر التعديل بعد إلغاء الإذن (FK 787). الاعتماد على اللقطات المخزَّنة في الإذن |
| `product_id` | int → Products | NOT NULL | لقطة |
| `unit_name` | text nullable | — | لقطة من سطر الفاتورة |
| `quantity_in_base` | `real().withDefault(1.0)` | — | لقطة |
| `ordered_qty` | real | NOT NULL | لقطة للعرض وقت الحفظ. **الحقيقة تُعاد حسابها عند الاعتماد** |
| `delivered_qty` | `real().withDefault(0)` | CHECK `delivered_qty >= 0` | بوحدة السطر |
| `sort_order` | `integer().withDefault(0)` | — | — |
| أعمدة المزامنة الخمسة | — | — | لا `created_at`، على نمط `SalesInvoiceItems` |

**الفهارس:**
- `@TableIndex`: `idx_dni_note(note_id)` و`idx_dni_invoice_item(invoice_item_id)`.
- خام: `ux_dni_note_item` فريد جزئي `(note_id, invoice_item_id) WHERE deleted_at IS NULL`.

**الحساب (لا يُخزَّن، دالة نقية في S6A.1 تُعاد على الخادم عند الاعتماد) [استنتاج]:**
- **المطلوب** = `line.quantity − المرتجع المخصَّص للسطر`.
  - المرتجع يُحسب **بالصنف وبالوحدة الأساسية، لا بالسطر** [قارئ `sales_return_cap_dao.dart:7-46`].
  - قاعدة التخصيص: المرتجع الأساسي للصنف يوزَّع على أسطر الصنف نفسه بترتيب `sort_order` تصاعدياً، ثم يُقسم على `quantity_in_base`.
- **المسلَّم سابقاً** = Σ `delivered_qty` في أذون `status='approved' AND deleted_at IS NULL`. المسودات والملغاة لا تُحسب.
- **المتبقي** = `max(0, المطلوب − المسلَّم سابقاً)`. إن صار سالباً (مرتجع بعد تسليم) يظهر تنبيه، ولا يُرفض شيء بأثر رجعي.
- **الاعتماد يُرفض إذا:**
  - كانت الفاتورة ملغاة أو مرتجعاً (`sale_type='return'` أو `status='returned'`)؛
  - أو كان أي `delivered_qty` أكبر من المتبقي محسوباً **داخل معاملة الاعتماد على المضيف**؛
  - أو لم يكن في الإذن سطر بكمية موجبة.
- **«لا أثر مخزني ولا محاسبي أبداً»:** لا استدعاء لـ`adjustStock` ولا لـ`reserveStock` ولا لـ`createJournalEntry`.
  - يحرسه اختبار S6C.1 الحاسم: عدد صفوف `stock_movements` و`journal_entries` و`inventory_balances` قبل الاعتماد وبعده متساوٍ.
  - ويُضاف `DO-` إلى استثناء التدقيق غير المالي [قارئ `database_numbering.dart:252`].

**قاعدتان على الفاتورة (كود لا مخطط، يملكهما المسار R):**
1. `updateSalesInvoice` و`voidSalesInvoice` يرفضان فاتورة لها إذن `status IN ('draft','approved')` غير محذوف. الرسالة: «ألغِ إذن التسليم أولاً». هذا مطابق لسابقة المرتجع ([sales_invoice_edit_dao.dart:130-135](<../../lib/data/database/daos/sales_invoice_edit_dao.dart#L130-L135>)). إلغاء الفاتورة: انظر السؤال م-3.
2. الفحص في الـDAO على المضيف، فيسري على عميل 200 أيضاً (البند 9).

### 2-ج المزامنة لإذن التسليم
- **`buildSyncTiers`: لا استراتيجية جديدة.** الطبقات الست مصفوفات ثابتة [قرأت [sync_tiers.dart:57-124](<../../lib/services/sync/sync_tiers.dart#L57-L124>)]. الجداول الجديدة «دلتا فقط»، مثل `quotations` و`employees` [قرأت [delta_pull_service.dart:441-469](<../../lib/services/delta_pull_service.dart#L441-L469>)]. بهذا لا يُمسّ ترتيب DEFECT-100 أصلاً.
- **`pullTables` (السحب تسلسلي، والترتيب يحكم المفاتيح):** `delivery_notes` ثم `delivery_note_items` في **الطبقة 6**، بعد `employees` (:189). وهما يقعان أيضاً بعد `sales_invoice_items` (:127) و`users` و`warehouses`. الموضع المقترح: بعد `rep_resources` (:218) مباشرة. [أرقام أسطر `delta_pull_service.dart` تحرّكت سطرين بعد القياس (:111, :114, :116, :175, :191, :220)، وتُعاد قراءتها في أول P1.] لا يشترك أب وابنه في موضع، والسحب تسلسلي أصلاً [قرأت [delta_pull_service.dart:626-628](<../../lib/services/delta_pull_service.dart#L626-L628>)].
- **التسجيل في القوائم** (بنية القوائم: قارئ، ومواضع الحجز: قرأت):

| القائمة | الإضافة |
|---|---|
| `_syncHardenedTables` | الاثنان. يولّد مشغّلات الختم على SQLite وPG |
| `ApiHandlerSyncPullTables._syncPullTables` و`_transactionalPullTables` (`api_sync_pull_tables.dart:17,192`) | الاثنان |
| `DeltaPullService.branchScopedPullTables` | الاثنان. بيانات عمل، وتساوٍ صارم مع الخادم |
| `deltaOnlyTables` | الاثنان. علامتهما المائية لا تُبذَر |
| `namespacedTables` | الاثنان |
| `web_table_policy` | `anyOf({'delivery_notes_view'})` |
| `DeltaPullReconcile.parentFks` (ت-13) | `delivery_notes{invoice_id→sales_invoices}`، `delivery_note_items{invoice_item_id→sales_invoice_items}` |
| `partyFkByTable` (`delta_pull_service.dart:1097`) (ت-13) | `delivery_notes: party_id` |

- **لا** في `kFinancialSyncTables` (غير مالي). **`_syncPullBranchColumn`: `'delivery_notes': 'branch_id'`** (ت-12)، لأن `sales_invoices` مقصوص بالعمود نفسه [`api_sync_pull_tables.dart:155-178`]. الصف بلا فرع يبقى مرئياً (`OR IS NULL`). أسطر الإذن بلا قصّ، كأسطر الفاتورة اليوم (ب-8 مراجعة خارجية: لا `branch_id` على `delivery_note_items`). والفحص الميداني لأثر الأسطر غير المقصوصة على عملاء الفروع يبقى بنداً في الملحق أ.
- **الدفع:** لا دفع عام. مسارات API جديدة (المسار R): `POST /api/delivery-notes` و`PUT …/<id>` و`POST …/<id>/approve` و`POST …/<id>/cancel`، وحالة إعادة في `offline_sync_worker_replay_*` لجدول `delivery_notes`، وإلا تنتهي العملية إلى `StateError('Unknown sync table')` [قارئ `offline_sync_worker_replay_admin.dart:383-392`].

### 2-د الخادم وPG
- **PG جديد:** `_createAllForPostgres` ينشئ الجدولين من Drift [قارئ `database_pg_create.dart:82-139`].
- **PG مرقّى:** المطابقة تنشئ الجداول الناقصة [قارئ `database_pg_parity.dart:226-249`]، والفهارس الخام من `ensureSchemaV201()` (البند 8).
- **`server/` السحابي** (`picpos_cloud`، مخطط مستقل في `server/lib/src/db/migrations.dart`) **لا يُمسّ**، فإذن التسليم لسطح المكتب فقط [قارئ].

---

## 3) طلب البيع (`sales_orders` و`sales_order_items`)

**الموجود فعلاً** [قرأت [sales_purchase_tables.dart:564-606](<../../lib/data/database/tables/sales_purchase_tables.dart#L564-L606>)]:
- `order_number` (`SO-` بعرض 5) [قرأت [sales_orders_dao.dart:52-53](<../../lib/data/database/daos/sales_orders_dao.dart#L52-L53>)].
- `customer_id` و`warehouse_id` و`order_date`، و`expected_date` (= «موعد التسليم المتوقع»)، والمجاميع.
- `status`: draft/sent/confirmed/delivered/cancelled، حيث `delivered` = «مفوتر» [قرأت `sales_order_flow.dart:9-39`].
- `notes` و`cost_center_id` و`converted_to_invoice_id`.
- `deliveredQuantity` على الأسطر، وهو مرتبط بالطلب لا بإذن التسليم، ولا يُمسّ.

**ما يُضاف** (أربعة عشر عموداً على `sales_orders`؛ قابلة للفراغ ما لم يُذكر خلاف ذلك، بلا CHECK، عبر `_dmAddColumns` على نمط [distribution_model_schema.dart:52-68](<../../lib/data/database/distribution_model_schema.dart#L52-L68>)):

| العمود | Drift/SQL | FK | سبب الإضافة (ص6) |
|---|---|---|---|
| `rep_employee_id` | int / `INTEGER` | **لا** (F3)، مرجع منطقي إلى `employees.id` | مندوب المبيعات. الافتراضي ختم مسار العميل (`resolveRepStamp`) |
| `payment_method` | text | — | طريقة الدفع (`cash`/`credit`/`bank`/`click` كما في الفاتورة). الفراغ = غير محدد، والتحويل الحالي يفرض `credit` [قرأت :304] |
| `currency_id` | int | `REFERENCES currencies(id)`. `currencies` في الطبقة 0 فالترتيب سليم | عملة الطلب، على نمط الفاتورة (:316) |
| `exchange_rate` | real | — | سعر الحجز. الفراغ = العملة الأساسية |
| `price_list_id` | int | `REFERENCES price_lists(id)`. يُسحب قبلها (:89) | «سعر البيع: سعر الجملة». أسماء القوائم «جملة، نصف جملة…» [قرأت [commercial_finance_tables.dart:154-158](<../../lib/data/database/tables/commercial_finance_tables.dart#L154-L158>)] |
| `delivery_address` | text | — | عنوان التسليم |
| `delivery_terms` | text | — | شروط التسليم. رمز من قائمة ثابتة في الكود (`warehouse_pickup`/`deliver_to_customer`)، **بلا CHECK** لتبقى القائمة قابلة للتوسعة بلا إعادة بناء |
| `customer_ref` | text (≤100 في الكاتب) | — | مرجع العميل (اختياري) |
| `user_id` | int | `REFERENCES users(id)` | المنشئ. اليوم لا منشئ، والتحويل يأخذ «أول مستخدم» [قرأت [sales_orders_dao.dart:270-272](<../../lib/data/database/daos/sales_orders_dao.dart#L270-L272>)]. الربط (S6C.2) يمرّر المستخدم الحالي |
| `branch_id` | int | `REFERENCES branches(id)` | الفرع، لقطة من `warehouses.branch_id` عند الإنشاء على نمط `SalesInvoices.branchId` (:291-294). يُملأ للقائم في الترحيل |
| `prices_include_tax` | `boolean().withDefault(false)` / `INTEGER NOT NULL DEFAULT 0` | — | لقطة إعداد النظام عند الإنشاء؛ الإجماليات تُحسب بها (`SalesOrderDraft.pricesIncludeTax`) (ت-14، أ-6) |
| `cancel_reason` | text | — | سبب الإلغاء، يعرضه الطلب على أجهزة الشبكة (`activity_logs` لا يُسحب إلى العملاء) (م-9، قرار المالك 2026-11-24). **يُلغي** قرار «سبب الإلغاء في سجل النشاط بلا أعمدة» (س-1). لا `cancelled_at/cancelled_by`: لم توصِ بهما المراجعة، وتاريخ الإلغاء وفاعله في سجل النشاط |
| `approved_at` | dateTime nullable | — | تاريخ اعتماد الطلب (يحجز مخزوناً) لتدقيقه وتقرير «معتمد يحجز منذ X يوماً» (م-13) |
| `approved_by` | int nullable | **لا** (مرجع منطقي إلى `users.id`) | من اعتمد (م-13). بلا FK على نمط `rep_employee_id` في الطلب |

**`sales_order_items`** (أربعة أعمدة، كلها بـ`ALTER`، بلا CHECK):
- `unit_name TEXT NULL`.
- `quantity_in_base REAL NOT NULL DEFAULT 1`. (السبب F7 للاثنين.)
- `reserved_qty REAL NOT NULL DEFAULT 0`: الكمية المحجوزة **فعلاً** لهذا السطر عند الاعتماد، فيحرّر الإرجاع إلى مسودة والتحويل ما حُجز لا الكمية الحالية (م-13، ب-2). اسم العمود `reserved_qty` بقرار المالك (المراجعة سمّته `reserved_quantity`).
- `line_no INTEGER NOT NULL DEFAULT 0`: ترتيب الأسطر (م-13، ب-4). اسم العمود `line_no` بقرار المالك (أسطر الفاتورة والإذن تسمّيه `sort_order`، المراجعة سمّته كذلك).

**لا يُضاف:**
- `order_type`: السؤال م-2.
- `converted_from_quotation_id`: F4.
- «ملاحظات مختصرة» منفصلة: `notes` واحد.
- `cancelled_at/cancelled_by` على الطلب والعرض (يكفي `cancel_reason`).
- عملة على السلفة (م-14).

**المزامنة:**
- مسجَّل أصلاً في كل القوائم: `_syncHardenedTables` (:687-688)، و`pullTables` (:112,135)، و`branchScopedPullTables`، و`namespacedTables` [قرأت].
- **`buildSyncTiers`** (ت-15): تحققتُ أن تحديث `SalesOrderSyncStrategy` يكتب `status` و`convertedToInvoiceId` فقط [`sales_order_sync_strategy.dart:51-56`]، فلا يمسح الأعمدة الجديدة. لكن الإدراج لا يحمل الأعمدة الجديدة، وعلامة الجدول تُبذَر بعد التنزيل الأول. **القرار:** `sales_orders` و`sales_order_items` إلى `deltaOnlyTables`، وتُحذف `SalesOrderSyncStrategy` من الطبقة 5 [sync_tiers.dart:114](<../../lib/services/sync/sync_tiers.dart#L114>) على نمط `quotations`. بلا مخطط. [لم أتحقق: أثر الحذف على `/api/sales-orders` GET — يُفحص أولاً في S6B.3.]
- **`ClientSchemaGate.columnsAddedAt[201]`:** كل الأعمدة أعلاه (البند 9).

---

## 4) عرض السعر الكامل (`quotations` و`quotation_items`)

**الموجود** [قرأت [quotation_tables.dart:6-51](<../../lib/data/database/tables/quotation_tables.dart#L6-L51>)]:
- `quotation_number` (البادئة `QUOT` من الإعدادات [قارئ `database.dart:900`]، لا `QT-`).
- `customer_id` و`warehouse_id` و`user_id` و`quotation_date`، و`validity_date` (= «صالح حتى»).
- `status` (draft/converted) و`converted_to_invoice_id`.

**ما يُضاف** (`_dmAddColumns`، قابل للفراغ ما لم يُذكر):

| العمود | النوع | FK | السبب (ص8) |
|---|---|---|---|
| `currency_id` | INTEGER | currencies | العملة |
| `exchange_rate` | REAL | — | — |
| `branch_id` | INTEGER | branches | لقطة من المستودع، ويُملأ للقائم |
| `converted_to_sales_order_id` | INTEGER | **بلا مفتاح** (الطلب المسودة يُحذف صلباً [`sales_orders_dao.dart:244-247`]). حذف طلب مشتق يفرّغ الرابط ويعيد العرض «معتمد» في المعاملة نفسها (ت-16، أ-8) | زر «تحويل إلى طلب بيع». يمنع التحويل المكرر |
| `prices_valid_until_expiry` | `boolean().withDefault(true)` / `INTEGER NOT NULL DEFAULT 1` | — | مربع «الأسعار سارية حتى تاريخ الانتهاء» |
| `prices_include_tax` | `boolean().withDefault(false)` / `INTEGER NOT NULL DEFAULT 0` | — | مربع «الأسعار تشمل الضريبة»: **لقطة** من `prices_include_tax` وقت الحفظ (السؤال م-1) |
| `rep_employee_id` | int nullable / `INTEGER` | **لا** (F3): `quotations` يُسحب (:114) قبل `employees` (:189) فأي FK يجمّد علامة الجدول ويملأ سجل التعارضات | «مندوب المبيعات» في عرض السعر (`image1`). **قرار المالك 2026-11-23 (س-2): موافق.** يُنقل إلى `sales_orders.rep_employee_id` عند التحويل. مستهلَك من `QuotationDraft.repEmployeeId` |
| `customer_ref` | text / `TEXT` (≤100 في الكاتب) | — | «مرجع العميل» (اختياري)، بنفس نمط `sales_orders.customer_ref` (§3). **قرار المالك 2026-11-23 (س-2).** يُنقل إلى الطلب عند التحويل. مستهلَك من `QuotationDraft.customerRef` |
| `cancel_reason` | text | — | سبب إلغاء العرض (م-9، قرار المالك 2026-11-24). يُلغي «سبب الإلغاء في سجل النشاط بلا أعمدة» (س-1): `activity_logs` لا يُسحب إلى العملاء. لا `cancelled_at/cancelled_by` |

**`quotation_items`:** `unit_name` و`quantity_in_base` (F7).

**ملاحظات:**
- **عمود `bool`:** Drift يولّد له CHECK `(x IN (0,1))` في الإنشاء، أما الإضافة بـ`ALTER` فلا. هذا تفاوت مقبول، وتحرسه الكتابة بالمكوّن.
- **الحالات الجديدة:** «معتمد» و«محوَّل إلى طلب» و«ملغى» (`cancelled`) نص بلا CHECK، فلا مخطط لها. **سببُ الإلغاء في عمود `cancel_reason`** (م-9، قرار المالك 2026-11-24، يحلّ محل قرار س-1 «بلا أعمدة»): تجمعه الواجهة وتمرّره للمنفذ ويُكتب في العمود، وتبقى كتابة `activity_logs` (إجراء `cancel`) للتدقيق. والتحويل من «معتمد» فقط (س-3).
- **«نسخ العرض»:** صف جديد برقم جديد، ولا `copied_from_id`.
- **المزامنة:** مسجَّل أصلاً في `_syncHardenedTables` (:704) و`pullTables` (:114,137). **ولا استراتيجية له في `buildSyncTiers`**، فهو دلتا فقط [قرأت]. يُتحقق أن `updateFullQuotation` يكتب الحقول الحاضرة فقط [قارئ `quotations_dao.dart:122-142`].

---

## 5) المندوب ورقم الطلب ومصدر الفاتورة على `sales_invoices`

| الحقل في الواجهة | التخزين | في 201 |
|---|---|---|
| المندوب | `rep_employee_id` (خام، قائم منذ v185، بلا FK، يُدفع ويُسحب مع الجدول ويُختم بـ`stampDocumentRep`) | **لا عمود**. الكاتب يمرّر `RepStamp(repEmployeeId: المختار, routeId: مسار العميل)`. `distribution_model_schema.dart` (على حدّه 34749) **لا يُعدَّل** |
| رقم طلب البيع | `sales_orders.converted_to_invoice_id` القائم | **لا عمود**. فهرس خام جديد `idx_so_converted_invoice(converted_to_invoice_id)` للبحث العكسي. اختيار الطلب في الفاتورة يكتب ربط الطلب وحالته `delivered` ويحرّر الحجز إن كان `confirmed`، **داخل معاملة إنشاء الفاتورة على المضيف**، على نمط `convertSOToInvoice` [قرأت :314-337] |
| مصدر الفاتورة | **جديد** `source` | `text().nullable()` / `TEXT`، بلا CHECK. القيم: `desktop` و`m1_pos` و`cloud_rep`. الفراغ = قديم أو غير معروف |

**لماذا لا `sales_order_id` على الفاتورة** [استنتاج من F3]:
- المفتاح الأجنبي يكوّن دائرة مع `sales_orders.converted_to_invoice_id`.
- والفاتورة تُسحب قبل الطلب، فصفها على العميل يسقط صامتاً.
- وعمود بلا FK يكرّر الحقيقة نفسها.
- الربط العكسي واحد لواحد، وهو نموذج اليوم.

**لماذا `source` ضروري** (توصية [invoice_layout_code_verification.md:332](<invoice_layout_code_verification.md#L332>)): قاعدة «ختم المندوب غير فارغ = مندوب» **خاطئة**. فواتير سطح المكتب لعملاء المسارات تُختم بالمندوب تلقائياً [قرأت :508-515]، وفاتورة كاشير الهاتف (M1) بلا مندوب.

**من يختم `source` (الخادم وحده، لا يُقبل من العميل):**
- `_m1PosSale` يضع `source:'m1_pos'` في الخريطة الآمنة، بجانب `userId` [قارئ `api_routes_m1_pos.dart:406-412`].
- `CloudDocumentPoster._postInvoice` يضع `cloud_rep` [قرأت [cloud_document_poster.dart:171-195](<../../lib/services/cloud_sync/cloud_document_poster.dart#L171-L195>)].
- كل ما عدا ذلك `desktop`، ومنه `/api/sales` من عميل الشبكة المكتبي.
- المرتجع يرث مصدر مساره.
- **مرشح Drift:** `SalesInvoices.source` يُعرَّف في Drift لا خاماً، لأنه يُقرأ في الطباعة والقوائم. لا فهرس الآن، ويُضاف خاماً لاحقاً عند الحاجة.
- **تنبيه (ق-16):** `SalesSyncStrategy` (التنزيل الأول) لا تحمل `source`، والعلامة تُبذَر بعد التنزيل، فالصفوف المنزَّلة أولاً تبقى `NULL` على العميل. بند في S6B.3: حمولة التنزيل الأول تحمل `source`، أو يُعرض الفراغ «غير معروف» ويُقبل. لا أثر على المخطط.

---

## 6) الرصيد المقدَّم: `customer_advances` و`customer_advance_movements`

**الملف الجديد:** `tables/customer_advance_tables.dart`. لا شيء قائم بهذا الاسم سوى غرض الحساب `customer_advances` = 2134 «عملاء - دفعات مقدمة» [قارئ `account_purpose_registry.dart:343-344`، `database_seeder_accounts.dart:136`]. ولم تُنفَّذ S2.3 [قارئ، Glob].

### 6-أ `customer_advances` (الرأس: مبلغ مستلم مقدَّماً)

| العمود | Drift | القيود | ملاحظة |
|---|---|---|---|
| `id` | autoIncrement | PK | — |
| `party_id` | int → Parties | NOT NULL | العربون بلا طرف لا يُنقل ويُعدّ (انظر الترحيل) |
| `branch_id` | int nullable → Branches | — | من الحجز |
| `amount` | real | NOT NULL، CHECK `amount > 0` | — |
| `source` | text | NOT NULL، **بلا CHECK.** القيم اليوم: `booking_deposit` و`receipt_voucher` (ت-17، أ-4) | قائمة مصادر مفتوحة (رصيد افتتاحي، طلب بيع، تحويل من فائض سند) |
| `source_ref` | text nullable | فريد جزئي خام `(source, source_ref) WHERE source_ref IS NOT NULL` | `bookings.global_id`، أو `'booking:'||id` إن كان فارغاً. هذا **مفتاح idempotency للنقل** |
| `receipt_safe_txn_id` | int nullable → SafeTransactions | — | يُملأ فقط عند مطابقة «دقيقة» بقاعدة أداة S1 [قرأت [bookings_inventory_howto.md:72-77](<bookings_inventory_howto.md#L72-L77>)] |
| `advance_date` | dateTime | NOT NULL | تاريخ السند، أو `bookings.created_at` |
| `notes` | text nullable | — | **لقطة نصية** للحجز (الرقم والخدمة والموعد والاسم والهاتف)، فالسلفة تبقى مفهومة بعد إسقاط الجداول |
| `user_id` | int nullable → Users | — | المنشئ (ت-18؛ كان `created_by`، وبقية الجداول الجديدة تسمّيه `user_id`) |
| `payment_method` | `text().nullable()` | بلا CHECK | `cash` / `cheque` / `bank` / `card` / `click`. للقوائم والتقارير وقاعدة «قابلة للتطبيق». المنقول من الحجوزات = `cash` (ت-19، قرار العربون بالشيك) |
| `commercial_paper_id` | `integer().nullable().references(CommercialPapers, #id)` | **نعم**: `commercial_papers` يُسحب قبله (:120) ولا يقصّه الخادم. **بلا FK خلفي** على `commercial_papers` (الورقة تعرف أنها سلفة بالبحث العكسي) | ربط السلفة بالشيك: منه تُقرأ الحالة وتاريخ الاستحقاق والبنك (ت-19) |
| `sales_order_id` | `integer().nullable()` | **لا** (الطلب المسودة يُحذف صلباً) | «عربون على طلب بضاعة»: يظهر على الطلب، ويُقترح عند تحويله إلى فاتورة. ربط إعلامي لا يقيّد التطبيق (ت-19) |
| `created_at` + أعمدة المزامنة الخمسة | — | — | — |

**الفهارس:** `@TableIndex idx_ca_party(party_id)`. خام: `ux_ca_source_ref` (**لا يستثني `deleted_at`**، وإلا أعاد النسخ إنشاء سلفة ملغاة)، و`ux_ca_paper` فريد جزئي على `commercial_paper_id WHERE commercial_paper_id IS NOT NULL` (سلفة واحدة للشيك)، و`idx_ca_sales_order(sales_order_id)` (ت-20).

**ما تقرّر بقراره (مراجعة خارجية 2026-11-24 + قرارات المالك):**
- **السلفة بالعملة الأساسية فقط** (م-14): لا `currency_id` ولا `exchange_rate` ولا `foreign_amount`. تطبيقها على فاتورة أجنبية بالمبلغ الأساسي المقابل بسعر الفاتورة. إن ورد عربون أجنبي لاحقاً فهو دورة توليد جديدة بموافقة المالك.
- **السلفة على مستوى العميل** (م-16): تُطبَّق على فاتورة في فرع آخر لنفس العميل. لذلك لا `_syncPullBranchColumn` للسلف، ولا مفاتيح أجنبية من الحركات إلى الفواتير والقيود (§6-ب).
- **لا عمود حالة** على السلفة (الباقي والحالة يُحسبان)، **ولا رقم `ADV-`** (مستند السلفة هو سند القبض برقمه `RV`)، **ولا عمود على `commercial_papers`**.
- **سلفة الشيك تُسجَّل عند الاستلام وتصير قابلة للتطبيق عند التحصيل** (م-8) وتظهر رصيداً للعميل من الاستلام. التفصيل في الملحق أ-1.

### 6-ب `customer_advance_movements` (الحركات: تطبيق أو استرداد، جزئياً أو كلياً)

| العمود | Drift | القيود | ملاحظة |
|---|---|---|---|
| `id` | autoIncrement | PK | — |
| `advance_id` | int → CustomerAdvances | NOT NULL | — |
| `kind` | text | CHECK `IN ('apply','refund','forfeit','bounce','void')` | الواجهات تُبنى حسب قرار المالك؛ القيد يسع الخمس (ت-21، أ-3، م-5، م-10): `forfeit` في المخطط بلا واجهة |
| `amount` | real | CHECK `amount > 0` | — |
| `invoice_id` | `integer().nullable()` **بلا مفتاح أجنبي** | CHECK `kind <> 'apply' OR invoice_id IS NOT NULL` | الأب مقصوص بالفرع (ت-22، أ-5). يُعاد ربطه عبر `parentFks` |
| `journal_entry_id` | `integer().nullable()` **بلا مفتاح أجنبي** | — | قيد التطبيق أو قيد سند الاسترداد (ت-22) |
| `safe_txn_id` | int nullable → SafeTransactions | CHECK `kind <> 'refund' OR safe_txn_id IS NOT NULL` | سند الصرف عند الاسترداد |
| `movement_date` | dateTime | NOT NULL | — |
| `user_id` | int nullable → Users | — | — |
| `reversed_at` | dateTime nullable | — | عكس تطبيقٍ عند إلغاء فاتورته (يمنع دورة توليد ثانية لاحقاً) |
| `reversal_entry_id` | `integer().nullable()` **بلا مفتاح أجنبي** | — | (ت-22) |
| `notes` | text nullable | — | — |
| `created_at` + أعمدة المزامنة الخمسة | — | — | — |

**الفهارس:** `idx_cam_advance(advance_id)` و`idx_cam_invoice(invoice_id)`. `advance_id` و`safe_txn_id` يبقيان بمفتاحيهما (الأب يُسحب قبلهما ولا يقصّه الخادم)، و`user_id` كذلك.

**القواعد (كود S6C.6، على المضيف داخل معاملة) [استنتاج]:**
- **الباقي** = `amount − Σ movements(deleted_at IS NULL AND reversed_at IS NULL)`. يُحسب ولا يُخزَّن.
- **القابل للتطبيق** = الباقي إن كانت السلفة بلا شيك أو شيكها `cashed/collected`، وإلا صفر (ت-23، م-8). جدول القيود والحالات الحدّية في [schema_201_architecture_review.md](<schema_201_architecture_review.md>) §2-د و§2-هـ، وجدول الحالات: شيك `pending/in_portfolio/deposited/deposited_for_collection/endorsed` غير محصَّل؛ `cashed/collected` محصَّل؛ `bounced/returned/cancelled` مرتد (الباقي صفر بحركة `bounce` أو `void`).
- **الاسترداد والمصادرة والارتداد من المحصَّل فقط.** المصادرة (`forfeit`): مدين 2134 / دائن إيراد عرابين مصادرة، **حساب الإيراد والمعاملة الضريبية يحدّدهما المحاسب لاحقاً**؛ الواجهة ضمن S6C.6 بعد ذلك (م-10).
- **التطبيق:**
  - الشرط: `amount ≤ الباقي` و`≤ باقي الفاتورة`، والفاتورة للطرف نفسه وغير ملغاة.
  - **القيد:** مدين 2134 / دائن حساب العميل، بنوع مرجع `customer_advance_applied` ومرجعه معرّف الحركة. المحاسبة نفسها في [bookings_dao.dart:769-781](<../../lib/data/database/daos/bookings_dao.dart#L769-L781>) [قارئ].
  - **الفاتورة:** يرتفع `paid` و`paid_unallocated` معاً (F9)، ويُطبَّق `adjustPartyBalance(-amount)`.
- **الاسترداد:** سند صرف بفئة `customer_advance_refund`: مدين 2134 / دائن الخزينة.
- **الإنشاء من العربون:** **بلا قيد** (القرار ب). المال في 2134 أصلاً منذ سند القبض. و`parties.balance` لم يتحرك، لأن السند صدر بـ`skipPartyBalance:true` [قارئ :515-539].
- **التقارير:** لا قارئ اليوم لـ`booking_deposit_applied` خارج موضع الكتابة [قارئ]. فالنوع الجديد لا يكسر تقريراً، لكن مطابقة 2134 في أداة S1 تحتاج سطراً له.

**المزامنة:**
- **`pullTables`:** الطبقة 5، بعد `purchase_returns` (:173): `customer_advances` ثم `customer_advance_movements`. آباؤهما (`parties` و`branches` و`safe_transactions` و`sales_invoices` و`journal_entries` و`users`) كلها قبلهما [قرأت].
- **`kFinancialSyncTables`:** يُضاف الجدولان [قارئ `delta_pull_service.dart:34-42`].
- **بقية القوائم:** مثل إذن التسليم (hardened، وpull، وtransactional، وdeltaOnly، وnamespaced)، و`web_table_policy` بـ`anyOf({'customer_advances_view'})`.
- **ت-24:** `parentFks`: `customer_advance_movements{invoice_id→sales_invoices}`. `partyFkByTable`: `customer_advances: party_id`. **لا** `_syncPullBranchColumn` ولا `branchScopedPullTables` للسلف: السلفة على مستوى الطرف وتُرى في كل الفروع (م-16).
- **تطبيق السلفة واستلامها على المضيف فقط** (ق-32)، بلا صف في الصندوق الصادر.
- **`buildSyncTiers`:** بلا استراتيجية.

---

## 7) إزالة جداول الحجوزات من Drift مع إبقائها فعلياً

**الجداول الخمسة:** `BookingResources` و`BookingServices` و`Bookings` و`BookingReminders` [قارئ `booking_tables.dart:15-296`]، و`TableReservations` [قارئ `restaurant_tables.dart:295-318`]. **`party_dedup_suspects` لا يُمسّ.**

### 7-أ ما يُعدَّل لكي تُزال الأصناف دون كسر قواعد قائمة
| الموضع | التعديل | السبب |
|---|---|---|
| `database.dart:343,345` وقائمة `tables:` | حذف `part 'tables/booking_tables.dart'` و`part 'table_reservation_sync.dart'` وأسماء الأصناف الخمسة. يُنقل `TableReservations` خارج `restaurant_tables.dart` | — |
| v159 وv161 وv162 ([epoch_3_v157_v166.dart:73-214](<../../lib/data/database/migrations/epoch_3_v157_v166.dart#L73-L214>)) | تبقى الوسوم والحرّاس `from < N` (يشترطها `migration_numbering_test`)، ويصبح الجسم **فارغاً مع تعليق**: «متقاعد في v201: قاعدة أقدم من 159 لا تُنشأ لها جداول حجز». نمط الوسم يحرسه [قارئ `migration_numbering_test.dart:42-86`] | لا أصناف تُشار إليها |
| v167 ([epoch_3_v167_v173.dart:52-53](<../../lib/data/database/migrations/epoch_3_v167_v173.dart#L52-L53>)) | يبقى كما هو. كل عملية فيه في `try/catch` مستقل [قرأت :61-121]، فالجدول الغائب يُتخطّى | — |
| v196 ([epoch_3_v196_v205.dart:15-25](<../../lib/data/database/migrations/epoch_3_v196_v205.dart#L15-L25>)) والإقلاع ([database_startup.dart:49](<../../lib/data/database/database_startup.dart#L49>)) | `ensureReservationPartiesSchema` تُقسم: (1) `party_dedup_suspects`، وتبقى دائماً، و(2) عمود `table_reservations.party_id` وفهارس الحجز، **مشروطة بوجود الجدول** (`sqlite_master`/`information_schema`). ويُحذف `backfillReservationParties` مع `reservation_parties_backfill.dart` | تنصيبة 201 جديدة لا تملك الجداول: «no such table» يُعاد رميه فيوقف الإقلاع [قرأت [database_migrations.dart:45-63](<../../lib/data/database/database_migrations.dart#L45-L63>)] |
| `onCreate` ([database.dart:829](<../../lib/data/database/database.dart#L829>)) و`ensureSchemaDefaults` ([database_startup.dart:165](<../../lib/data/database/database_startup.dart#L165>)) | حذف `kCreateBookingResourceSlotIndexSql` من الموضعين، ومن [database_sql_constants.dart:294-296](<../../lib/data/database/database_sql_constants.dart#L294-L296>) إن لم يبقَ له مستعمل | — |
| `_syncHardenedTables` (:727,730) | حذف الأسماء الخمسة. المشغّلات القائمة على الجداول الباقية فعلياً لا تضر، و`DROP` يسقطها لاحقاً [استنتاج] | وإلا حاول `ensureSqliteSyncStampTriggers` تركيبها على جدول غير موجود في التنصيبة الجديدة |
| PG: `rawSqlManagedTables` ([قارئ `database_pg_parity.dart:390-425`]) | **إضافة الأسماء الخمسة** حتى الإسقاط | كي لا تشكو المطابقة من جداول فائضة |
| روابط FK **من** الجداول المتقاعدة إلى الحية (`bookings.party_id/invoice_id/created_by`، و`booking_services.product_id`، و`booking_resources.employee_id`، و`table_reservations.table_id`…) | الحذف الصلب لطرف أو صنف أو مستخدم أو موظف مُشار إليه **يفشل بـFK 787** ما دامت الصفوف باقية [استنتاج]. يبقى في دمج المكررات (`party_dedup_dao:136`) إعادة ربط **خام مشروطة بوجود الجدول** حتى الإسقاط، ولا يُحذف | لم أتحقق: هل الدمج و«تصفير النظام» على SQLite يحذفان صلباً؟ يُختبر في S6B.2 |

**ما لا يكسر (سلوك Drift) [استنتاج، لم أتحقق في مصدر drift]:**
- Drift لا يتحقق من جداول القاعدة عند الفتح، ولا يُسقط ما لا يعرفه. فالجداول الباقية فعلياً غير مرئية للكود وسليمة.
- التحقق من المخطط في اختبار الترحيل الجديد يقارن بالجداول المعرَّفة فقط.

### 7-ب «إصدارا المزامنة» داخل النسخة الواحدة
- **الإصدار N (إصدار المزامنة الأول، أي 201 قبل الإسقاط):**
  - الجداول خارج كل القوائم في البند 2-ج.
  - الخادم **يرد على سحبها بقائمة فارغة ناجحة** (`{rows:[], hasMore:false, serverTime}`)، بمجموعة ثابتة `kRetiredSyncTables` تُفحص **قبل** `_syncPullTables.contains`. السبب أن الرد اليوم 403 [قرأت [api_get_sync_pull.dart:39-44](<../../lib/services/api/routes/api_get_sync_pull.dart#L39-L44>)]. صحيح أن العميل يتسامح معه ولا يقدّم علامته [قرأت [delta_pull_service.dart:702-703](<../../lib/services/delta_pull_service.dart#L702-L703>)]، لكنه يكرّر المحاولة كل دورة.
  - مسارا الكتابة يبقيان **بديلين يردّان 410** `bookings_retired` (F13)، مع سطريهما في `api_routes.txt`.
  - إزالة صف 196 من `columnsAddedAt` غير لازمة، فهو لا يُقرأ لجدول لا يُسحب.
- **الإصدار N+1 (داخل 201، لا إصدار تطبيق جديد):** مهمة الإسقاط المؤجَّل (S6D.2). تتحقق شروطها الأربعة مجتمعة عند كل إقلاع، وإلا لا تفعل شيئاً وتكتب سطراً يبيّن الشرط الناقص.

**مفاتيح `settings`** (تُضاف إلى `kDeviceLocalSettingKeys`، لأنها حالة جهاز لا تُزامَن [قرأت [setting_sync_strategy.dart:94-105](<../../lib/services/sync/strategies/setting_sync_strategy.dart#L94-L105>)]):
- `v201_retired_tables_pending_drop` = `1` (يكتبه الترحيل إن وُجد أي جدول من الخمسة).
- `v201_customer_advances_backfill` = `{count, sum, unconverted}`.
- `v201_retired_tables_dropped_at`.

**الشروط الأربعة، وكيف يُقاس كل منها:**

| # | الشرط | القياس |
|---|---|---|
| 1 | العلامة موجودة | المفتاح أعلاه = `1` |
| 2 | العرابين كلها منقولة | `count` و`sum(amount)` للعرابين المحتجزة (شرط S1: `deposit_amount>0 AND deposit_status='held' AND invoice_id IS NULL AND deleted_at IS NULL`) = `count/sum` من `customer_advances WHERE source='booking_deposit'` **بما فيها المحذوفة منطقياً** (ت-25؛ وإلا عطّل إلغاء سلفة الإسقاط للأبد)، و`unconverted = 0`. العربون بلا `party_id` يعطّل الإسقاط حتى يعالجه المحاسب |
| 3 | كل أجهزة الشبكة أعلنت 201 | عمود خام جديد `lan_paired_devices.last_client_schema INTEGER` يُكتب من ترويسة `X-Client-Schema` عند كل طلب موثَّق. الشرط: لا صف `revoked=0` من نوع سطح مكتب (`device_kind IN ('client','mirror')` أو فارغ، أو `legacy_seen=1`) قيمته فارغة أو أقل من 201. الهواتف (`pos` و`warehouse` [قرأت [lan_pairing_service.dart:207-219](<../../lib/services/api/lan_pairing_service.dart#L207-L219>)]) مستثناة، لأنها لا تحمل مخطط Drift ولا تسحب الحجوزات [لم أتحقق من الثانية]. **الإلغاء** يرفع الحجب |
| 4 | نسخة احتياطية ناجحة | SQLite: `takePreMigrationBackup(this)` نفسها، بنوعها المحمي، قبل `DROP` مباشرة. النتيجة `null` = لا إسقاط [قارئ `pre_migration_backup.dart:28-46`]. PG: لا `pg_dump` في التطبيق [قرأت، Grep] (السؤال م-6) |

- **الترتيب داخل معاملة واحدة:** `booking_reminders` ← `bookings` ← `booking_services` و`booking_resources` ← `table_reservations`، ثم `idx_bookings_resource_starts_at`. بعدها تُكتب `dropped_at`، وتُرفع الأسماء من `rawSqlManagedTables`، ويُحدَّث `scripts/reset_system_data.sql:113` [قارئ].
- **عميل الشبكة نفسه:** الشروط على جهازه هي (1)، ومضيف رأى مخططه ≥ 201 (`/api/system.schemaVersion` [قارئ `api_get_system.dart:26`])، و(4). نسخته مجرد نسخة من بيانات المضيف.

---

## 8) الصلاحيات

**تُحذف** (من `PermissionCodes` و`masterList` و`categoryNames['bookings']` وكل الأسطح):
- `pos_booking` [قارئ `permission_codes.dart:182,1258`].
- الأكواد الأحد عشر `bookings_*` [قارئ :959-974، :1986-2027].
- **و`tables_reserve`**: مخفي اليوم مع الحجوزات [قارئ `permission_categories.dart:12-15`]. يُحذف لأن حجز الطاولات يُسقط.
- **في الترحيل:** حذف صفوفها من `role_permissions` **قبل** `permissions` (ق-36). **لا جدول تجاوزات مستخدم** (مستخدم واحد = دور واحد، ومفتاح `role_permissions` هو `(roleId, permissionId)`) (ق-44، ت-36). لا سابقة لهذا الحذف في الترحيلات [قارئ]. على PG يقع في مسار الإقلاع.
- **أسطح تُنظَّف في S6D.1:**
  - `screen_access_resolver.dart:66-78` و`financial_figures_access.dart:11`.
  - قاعدة `_bookings` في `web_table_policy.dart:143-147,363-366`.
  - `bookings_edit` في `knownUnenforced` [قارئ `permission_enforcement_registry.dart:119`].
  - `grantBookingsViewToTablesViewHoldersOnce` [قارئ `role_grant_preflight_service.dart:176`].

**تُضاف:**

| الكود | الفئة | ما يحرسه | المنح الافتراضي المقترح (المصفوفة والبذرة معاً) |
|---|---|---|---|
| `delivery_notes_view` | `distribution` | الشاشة والقراءة والطباعة | مدير النظام، مدير فرع، مدير مخزون، مخزني، مشرف مخزن |
| `delivery_notes_manage` | `distribution` | إنشاء المسودة وتعديلها، وتحديث حالة التجهيز | مدير النظام، مدير فرع، مدير مخزون، مشرف مخزن |
| `delivery_notes_approve` | `distribution` | الاعتماد | مدير النظام، مدير فرع |
| `delivery_notes_cancel` | `distribution` | إلغاء إذن معتمد | مدير النظام |
| `sales_orders_create` / `_edit` / `_delete` / `_convert` | `sales` | **قائمة فعلاً** في بذرة v77 كصفوف بلا ثوابت، ومنحها لمدير النظام وحده [قارئ `database_seeder_permissions_v77.dart:11-33,124-141`]. تُرسَّم ثوابتَ ومدخلات `masterList` **بدل** اختراع `sales_orders_manage` (الخارطة :563)، فالصفوف والمنح القائمة تبقى صالحة | create وedit: مدير فرع، كاشير متقدم. convert: مدير فرع. delete: مدير النظام فقط. و`sales_orders_view` لمدير فرع وكاشير متقدم ومحاسب |
| `sales_orders_approve` | `sales` | الاعتماد (يحجز المخزون) والإرجاع إلى مسودة (يحرّره). الاعتماد محصور بمستودعات المستخدم. **ت-26، م-12، ق-46** | **مدير النظام ومدير الفرع فقط.** الكاشير المتقدم ينشئ ويعدّل ولا يعتمد (فصل مهام) |
| `quotes_manage` | `sales` | إنشاء العرض وتعديله ونسخه وحذفه واعتماده وإلغاؤه. التحويل إلى طلب يتطلب أيضاً `sales_orders_create` | **كاشير متقدم، مدير فرع** (ت-27، م-11، قرار المالك: **لا للكاشير الأساسي**، يحتفظ بـ`quotes_view`) |
| `customer_advances_view` | `customers` | بطاقة الرصيد المقدَّم | مدير النظام، محاسب، مدير مالي، مدير فرع |
| `customer_advances_receive` | `customers` | استلام سلفة (نقد، شيك، تحويل)، ويكفي لإنشاء ورقة الشيك معها. يحرس مسار المضيف `POST /api/customer-advances` (ت-28؛ سمّته المراجعة `customer_advances_create`، والاسم المعتمد بقرار المالك `customer_advances_receive`) | مدير النظام، مدير مالي، محاسب |
| `customer_advances_forfeit` | `customers` | **مصادرة** سلفة (تحويلها إلى إيراد، `kind='forfeit'`). **المخطط يدعمها والكود يحجز الصلاحية ولا واجهة في هذه النسخة** (م-10، قرار المالك). تُبنى الواجهة لاحقاً ضمن S6C.6 بعد أن يحدد المحاسب حساب الإيراد والمعاملة الضريبية | **مدير النظام والمدير المالي فقط** |
| `customer_advances_apply` | `customers` | التطبيق على فاتورة | مدير النظام، محاسب، مدير مالي، مدير فرع |
| `customer_advances_refund` | `customers` | الاسترداد النقدي | **يُعرَّف فقط إن أُقرّت واجهته** (السؤال م-4): مدير النظام، مدير مالي |

**ملاحظات:**
- **الأدوار:** لا دور «مندوب» في المصفوفة [قارئ `role_grant_matrix.dart:54-520`].
- **منح القواعد المرقّاة تلقائياً:** تغيّر بصمة المصفوفة يشغّل `grantMissingDefaults()` عند الإقلاع [قارئ `role_grant_preflight_service.dart:192-198`]. **وهذه تعيد كل منحة نزعها المشغّل** [`role_grant_preflight_service.dart:247-249`]. في 201 تُمنح **الأكواد الجديدة وحدها** ثم تُختم البصمة، ولا تُعاد الصلاحيات المنزوعة (ت-29، م-17، قرار المالك).
- **`customer_advances_forfeit` بلا واجهة:** لا يُنفَّذ في `lib/presentation` في هذه النسخة، فيُسجَّل في `knownUnenforced` بسبب موثَّق («واجهة المصادرة في S6C.6 بعد قرار المحاسب»).
- **إلغاء الطلب** يبقى تحت `sales_orders_delete` (مدير النظام وحده)، والاعتماد يشمل «الإرجاع إلى مسودة» الذي يحرّر الحجز (ق-48).
- **مدير النظام:** يأخذ الكل بمنح `syncAllPermissions` الشامل.
- **قيد الحرّاس:** كل كود جديد يجب أن يُنفَّذ في `lib/presentation` أو `lib/core` قبل التسليم، وإلا يُسجَّل في `knownUnenforced`، والسجل لا ينمو إلا بسبب موثَّق [قارئ `permission_enforcement_coverage_test.dart:138-164`].
- **مسارات الخادم:** تستدعي `ApiUserCtx.requirePermission` في كل مسار [قارئ `api_user_context.dart:48`].
- **الحجم:** `role_grant_matrix.dart` قرب حد 30KB (البند 10).

---

## 9) الترحيل 200 ← 201

### 9-أ خطوات `onUpgrade` (داخل `if (from < 201)` في `epoch_3_v196_v205.dart`)
كل خطوة في `_safeMigrate` مستقل بوسم مختلف. السبب أن الترقية **ليست داخل معاملة**، فالإقلاع بعد انقطاع يعيد الخطوات كلها، وخطوة يُبتلع خطؤها الأول تُتخطّى بقيتها [قرأت [database_migrations.dart:29-37,45-63](<../../lib/data/database/database_migrations.dart#L29-L63>)].

1. `'v201 delivery notes tables'`: `m.createTable(deliveryNotes)` ثم `deliveryNoteItems`. «already exists» مُتسامَح فيه، لكن كل جدول يحتاج غلافاً مستقلاً.
2. `'v201 customer advances tables'`: الجدولان.
3. `'v201 sales document columns'`: `_dmAddColumns` على `sales_invoices` و`sales_orders` و`sales_order_items` و`quotations` و`quotation_items`. فحص `PRAGMA table_info` يجعلها متساوية الأثر [قرأت [distribution_model_schema.dart:52-68](<../../lib/data/database/distribution_model_schema.dart#L52-L68>)]. الأنواع وعبارات `REFERENCES` تطابق ما يولّده Drift للتنصيبة الجديدة. **والنداء نفسه داخل `ensureSchemaV201()` محروساً بـ`!_isPostgres`، فيُعاد عند كل إقلاع** (ت-30، ق-35): أعمدة PG تأتي من المطابقة بأنواع Drift، ومنها `boolean`.
4. `'v201 schema ensure'`: يستدعي `ensureSchemaV201()`:
   - الفهارس الخام (`ux_delivery_notes_number`، و`ux_dni_note_item`، و`ux_ca_source_ref`، و`idx_so_converted_invoice`، و`ux_ca_paper` و`idx_ca_sales_order` و`idx_quot_converted_so` و`idx_quot_converted_inv`) (ت-31). **الفهارس الفريدة تُنشأ بعد فحص التكرارات** (الملحق أ-6).
   - ملء `branch_id` في الطلبات والعروض من المستودع (`WHERE branch_id IS NULL`).
   - عمود `lan_paired_devices.last_client_schema`.
5. `'v201 customer advances backfill'`: `backfillCustomerAdvancesFromBookings()`:
   - يعمل فقط إذا كان `network_mode <> 'client'` وجدول `bookings` موجود.
   - `INSERT … SELECT` بشرط S1 و`NOT EXISTS` على `(source, source_ref)`، مع `global_id` جديد لكل صف.
   - **لا قيد، ولا مساس بـ`parties.balance`.**
   - يكتب `v201_customer_advances_backfill`.
6. `'v201 retire bookings permissions'`: حذف صفوف الأكواد المحذوفة (`role_permissions` قبل `permissions`). **ومنح الأكواد الجديدة وحدها** (فرق قائمة الأكواد المعروفة) ثم ختم البصمة، بلا إعادة منح ما نزعه المشغّل (م-17).
7. `'v201 retired tables marker'`: كتابة العلامة إن وُجد أي من الجداول الخمسة.
8. **لا `DROP`.**

**النداءات خارج `onUpgrade`:**
- **`onCreate`:** يستدعي `ensureSchemaV201()` بعد `createAll` [قرأت موضع السلسلة [database.dart:837-853](<../../lib/data/database/database.dart#L837-L853>)].
- **`runBeforeOpen`:** يستدعي `ensureSchemaV201()` والخطوة 5 والخطوة 6 **بعد** كتلة مطابقة PG (بعد [database_startup.dart:96](<../../lib/data/database/database_startup.dart#L96>)). السبب أن PG لا يمرّ بـ`onUpgrade` [قارئ `database.dart:857-869`]، وأن جداوله الجديدة لا توجد قبل المطابقة. أما `ensure*` الحالية فتعمل قبلها (:28-49).
- **السجل والإصدار:** `schemaVersion => 201` (:676)، و`kMaxSupportedSchemaVersion = 201` [قارئ `schema_version_limit.dart:7`]، وفقرة v201 في `database_schema_history.dart`.

### 9-ب النسخة الاحتياطية قبل الترحيل
- تبقى إلزامية بلا تغيير، وتقع قبل أي خطوة على SQLite.
- **المسار الأول:** لقطة `VACUUM INTO` على قارئ مستقل.
- **المسار الاحتياطي:** checkpoint ثم نسخ مفحوص.
- **فشل المسارين:** `PreMigrationBackupFailedException`، فلا تُفتح القاعدة [قرأت [database_migrations.dart:121-145](<../../lib/data/database/database_migrations.dart#L121-L145>)؛ قارئ `pre_migration_backup.dart:28-46`]. كلمة «hybrid» غير مستعملة في الكود، والمقصود هذا المسار المزدوج (C1) [قارئ].
- **PG:** لا نسخة تلقائية. `scripts/backup_postgres.ps1` قبل التثبيت، كبند في دليل الترقية.

### 9-ج الاختبارات الواجبة (تُكتب فاشلةً أولاً في S6B.2)
| الاختبار | البناء | يتحقق من |
|---|---|---|
| `migration_numbering_test` (قائم) | — | وسوم v201 فريدة، و`schemaVersion` = أكبر حارس [قارئ :69-145]. ملف epoch جديد إن أُنشئ يُضاف إلى `test/helpers/epoch3_source.dart:18` |
| جديد `test/integration/schema_v201_migration_test.dart` | `buildV200File` على نمط `buildV199File` [قارئ `inventory_locations_v200_test.dart:147-264`]: ملف حقيقي، وجداول حجوزات خام بعربونين محتجزين وعربون مطبَّق وحجز ملغى بعربون وعربون بلا طرف، ثم `PRAGMA user_version=200` | وجود الجداول والأعمدة؛ صفوف `customer_advances` = 3 ومجموعها صحيح، و`unconverted = 1`؛ **`runOnUpgrade(200,201)` مرتين بلا تكرار** (:360-361 نمطاً)؛ عدد `journal_entries` وأرصدة `parties` قبل وبعد متساوية؛ جداول الحجوزات قائمة؛ صلاحيات الحجز محذوفة؛ إقلاع قاعدة جديدة (`onCreate`) بلا أي جدول حجز ينجح؛ عميل `network_mode='client'` لا ينسخ |
| جديد: ترقية من قاعدة قديمة (مثلاً 158) بعد تفريغ خطوات v159–v162 | المساعد القائم يُعدَّل أو يُستبدل، لأنه يقرأ أصناف Drift المحذوفة [قارئ `v195_reservations_db.dart:8-34`؛ لم أتحقق من مراجعه] | السلسلة تكتمل بلا جداول حجز |
| جديد `schema_v201_real_encrypted_test.dart` | `test/helpers/sqlcipher_real.dart` (`createDb` و`openRaw` [قارئ :26-74]) تحت `with_sqlcipher.ps1` | نسخة قبل الترحيل موجودة ومفتوحة بالمفتاح، والترحيل ناجح، وميزان المراجعة متطابق |
| القاعدة الكبيرة `D:\qa\synthetic_db\l2` (تحتوي اليوم `picpos_unified.db` و`backups\` فقط، بلا تقارير توليد [قارئ]) | **نسخة** معزولة، ثم حقن حجوزات وعرابين في النسخة (F12) بمساعد `bookings_inventory_fixture`، ثم أداة S1 قبل الترقية، ثم `tool/owner_db/run_upgrade_headless.ps1` (`Prepare`/`Upgrade`/`Measure`/`Compare`)، ثم `compare_baselines.ps1 -ExpectedUserVersionAfter 201` [قارئ `real_db_upgrade_runbook.md:63,107,126`] | الثوابت I1–I10 بلا VIOLATION. الفروق المسموحة تُعرَّف: الجداول والأعمدة الجديدة، وصفوف `customer_advances`، وحذف صفوف الصلاحيات. والرصيد المقدَّم = `held_deposits.csv`. لم أتحقق: هل يقبل `compare_baselines` تعريف «حذف صفوف مسموح»؟ |
| PG على 55432 فقط | `picpos_qa_v201_fresh` و`picpos_qa_v201_upgrade` | لا جداول ناقصة، ولا فائض غير مسجَّل، والنسخ مرة واحدة عبر الإقلاع |
| حرّاس قائمة تُحدَّث | `pg_sync_hardened_tables_guard_test.dart:96-111` (مجموعة مثبتة فيها الخمسة)، و`alter_table_sync_columns_guard_test.dart:49,52`، و`sync_column_membership_guard_test.dart:227,235`، و`sync_coverage_guard_test.dart:77`، و`table_reservation_push_wiring_test.dart` (يُحذف)، و`role_grant_matrix_test`، و`api_routes_golden_test` [قارئ] | — |
| جديد `older_client_200_compat_test.dart` | البند 10 | — |

---

## 10) التوافق بين الأجهزة

| الحالة | ما يحدث | ما يُبنى |
|---|---|---|
| **مضيف 201 ← عميل مكتبي 200 (سحب)** | العميل يرسل `X-Client-Schema: 200`. الخادم يجرّد الأعمدة الأحدث من صفوف السحب [قرأت [client_schema_gate.dart:30-45](<../../lib/services/api/client_schema_gate.dart#L30-L45>)]. والعميل يسقط أي مفتاح ليس عموداً محلياً، كخط دفاع ثانٍ [قارئ `delta_pull_column_filter.dart:50-60`] | `columnsAddedAt[201]`: `sales_invoices{source}`، و`sales_orders{الأربعة عشر}` (العشرة + `prices_include_tax` و`cancel_reason` و`approved_at` و`approved_by`)، و`quotation_items{unit_name, quantity_in_base}`، و`sales_order_items{unit_name, quantity_in_base, reserved_qty, line_no}`، و`quotations{التسعة}` (الثمانية + `cancel_reason`)، و`delivery_notes` ليس فيها (جدول جديد كله). سحب الجداول المتقاعدة يعيد قائمة فارغة ناجحة. الجداول الجديدة لا يطلبها العميل |
| **عميل 200 ← مضيف 201 (كتابة)** | إنشاء الفاتورة والطلب والعرض بحمولة قديمة يُقبل، والأعمدة الجديدة تبقى فارغة، والمضيف يختم `source`. الحقول غير المعروفة تُتجاهل بصمت أصلاً [قارئ `api_sales_handler.dart:58-71`] | `/api/bookings/apply-deposit` و`/api/table-reservations` يردّان **410 `bookings_retired`** برسالة عربية (F13). تعديل فاتورة عليها إذن يُرفض من DAO المضيف برسالة |
| **رد 410 في صندوق صادر عميل 200** | يُتوقع أن ينتهي إلى قائمة الرسائل الميتة أو الفرز [لم أتحقق من معالجة 4xx في `offline_sync_worker_drain`] | سطر في `older_client_200_compat_test`. والبيع السريع لا يتراجع عند فشل التطبيق، فهو يسجّل ويُعلم المستخدم فقط [قارئ `checkout_controller.dart:356-371`] |
| **مضيف 200 ← عميل 201** | جداول 201 الجديدة: 403، فتُتخطّى بلا تقديم علامة (آمن). حقول الكتابة الجديدة تُتجاهل | **حارس ميزات على العميل:** إذن التسليم والرصيد المقدَّم وحقول الطلب والعرض الجديدة **معطّلة** إذا كان `/api/system.schemaVersion < 201`، مع رسالة «تتطلب ترقية الخادم إلى 201». ترتيب الترقية في دليل التسليم: المضيف أولاً |
| **هاتف الكاشير والمستودع ← مضيف 201** | مسارات M1 بلا تغيير في العقد. `source='m1_pos'` يختمه الخادم | جولة V5 |
| **تطبيق المندوب `mobile/` والسحابة** | يمرّ عبر `server/` ثم `CloudDocumentPoster`، لا عبر `/api/sales` [قرأت :114-209؛ قارئ `app_controller.dart:632-639`] | يُختم `cloud_rep` فقط. لا تغيير في `server/` |
| **عميل الويب** | يقرأ قاعدة المضيف عبر drift-remote بالبناء الذي يقدّمه المضيف نفسه [قارئ `database.dart:600-605`] | لا عمل [استنتاج] |
| **عميل أقدم من 195** | 426 كما اليوم (`minSupported` لا يتغير) | — |
| **عميل 200 يغيّر حالة الطلب** (ت-32، ق-40) | المسار القديم `PUT /api/sales-orders/<id>/status` يكتب الحالة فقط، بلا حجز وبصلاحية `sales_edit` | المضيف يتحقق من الانتقال، ويطلب `sales_orders_approve` عند `confirmed` وعند مغادرته، وينفّذ الحجز والتحرير (الملحق أ-2) |
| **عميل 200 يحذف طلباً مشتقاً من عرض** (ت-32) | — | المضيف يفرّغ `converted_to_sales_order_id` ويعيد العرض «معتمد» في المعاملة نفسها |

---

## 11) الحجم مقابل `file_size_ratchet` (القياس بحذف CR، والحد 30720 للملف غير المسجَّل [قارئ `file_size_ratchet_test.dart:12-59`])

| الملف | الآن / الحد | التغيير | الإجراء |
|---|---|---|---|
| `database.dart` | 40456 / 40457 (بايت واحد، أُعيد القياس 2026-11-23) | −5 أصناف −2 part، +4 أصناف +3 part، تبديل أسماء في `_syncHardenedTables`، +نداء `ensureSchemaV201` [استنتاج: صافٍ +50 إلى +100] | **الاستخراج شرط قبل أي إضافة (لا احتياط)، وتُعاد القياسات في أول P1.** **استخراج أولاً:** نقل `_syncHardenedTables` (:678-780، نحو 4.5KB) إلى part جديد `database_sync_hardened_tables.dart` كثابت أعلى المكتبة الخاص `_kSyncHardenedTables`، ويبقى `syncHardenedTablesForTest` [لم أتحقق من كل المراجع إليه] |
| `tables/sales_purchase_tables.dart` | 49450 / 49450 | +`source` | **نقل `SalesOrders` و`SalesOrderItems` (:557-606، نحو 3.3KB) إلى `tables/sales_order_tables.dart` الجديد** قبل الإضافة. اسم الجدول لا يتغير، فلا أثر على المخطط |
| `tables/quotation_tables.dart` | 2821 / 30720 | +~1.2KB | — |
| جديدة: `delivery_note_tables.dart` و`customer_advance_tables.dart` | — | ~5KB و~4KB | — |
| جديد `schema_v201.dart` (part: `ensureSchemaV201` والنسخ والصلاحيات والعلامة) | — | ~10–14KB | وملف مستقل `retired_bookings_drop.dart` لـS6D.2 |
| `migrations/epoch_3_v196_v205.dart` | 2455 | +~1KB (نداءات فقط) | — |
| `migrations/epoch_3_v157_v166.dart` | غير مسجَّل | **ينقص** (تفريغ 159/161/162) | — |
| `database_startup.dart` | 89352 / 90430 | −فهرس الحجز وتعليقه، +نداءان | — |
| `database_schema_history.dart` | 7402 | +~1.2KB | — |
| `permission_codes.dart` | 92971 / 93672 | +≈1.7KB، −≈3.4KB | **الحذف قبل الإضافة، في الجلسة نفسها** |
| `role_grant_matrix.dart` | 29674 / 30720 (غير مسجَّل) | +≈1.1KB | **خطر تجاوز 30KB.** مجموعات v201 في ملف جديد `role_grant_matrix_v201.dart` تُبسط بـ`...` داخل الثوابت. لم أتحقق: هل يقرأ `role_grant_matrix_test` نص المصفوفة حرفياً فيكسره البسط؟ يُفحص أولاً |
| `database_seeder_permissions.dart` | 60874 / 62492 | +~0.4KB | — |
| `delta_pull_service.dart` | 75711 / 76374 (ت-33؛ كان 75978) | −حجز (~400)، +4×3 أسماء، +`parentFks`/`partyFkByTable`، +نقل `sales_orders` إلى `deltaOnlyTables` | تعليقات سطر واحد، والتفصيل في هذه الوثيقة |
| `api_sales_handler.dart` | 76804 / 77276 | قراءة الطلب المختار و`source` | منطق في ملف جديد `api_sales_v201_fields.dart`، ونداء واحد |
| `api_routes_m1_pos.dart` | 30157 / 30720 | +~40B | — |
| `distribution_model_schema.dart` | 34749 / 34749 | **لا يُمسّ** | — |
| `bookings_dao.dart` | 47401 | **يُحذف** | يُحذف سطره من خط الأساس في 6-د فقط |

---

## 12) ترتيب التنفيذ (بعد إغلاق الوثيقة) وملكية الملفات المشتركة

**توصية للقائد:** تُلغى S2.3 (الرصيد المؤقت فوق صفوف `bookings`). القرار (ز) لا يسلّم شيئاً قبل 201، فهي عمل يُرمى بعد جلستين، وتُستبدل مباشرة بـS6C.6 على الجدول [استنتاج].

| الموجة | العامل 1 | العامل 2 | العامل 3 | البوابة |
|---|---|---|---|---|
| P0 (بلا Drift) | S6A.1 إذن التسليم، الواجهة والحساب النقي (R) | S6A.3 ثم S6A.2 طلب البيع والعرض (O ثم Q) | S6D.1 حذف كود الحجوزات **عدا** أصناف Drift و`bookings_dao` وخطوات الترحيل (C) | **لقطات المالك ← إغلاق هذه الوثيقة** بحذف ما لا تستعمله نماذج العرض |
| P1 (حصري) | S6B.2: الجداول والأعمدة، واستخراجات البند 11، وإزالة الأصناف، وتعديلات F6، و`permission_codes`/المصفوفة/البذرة، والترحيل واختباراته، ثم `build_runner` **مرة واحدة** (S) | تجهيز نسخة L2 بالحجوزات المحقونة وبيئة V6 (بلا قفل Flutter) | — | الترحيل والحرّاس خضراء |
| P2 | S6B.3: المزامنة، و`columnsAddedAt`، و`kRetiredSyncTables`، وبدائل 410، و`last_client_schema` (S) | R: مستودع إذن التسليم في **ملفات جديدة فقط** | — | توافق عميل 200 وPG |
| P3 | S6C.1 الربط وقاعدة منع التعديل والإلغاء (R) | S6C.2 طلب البيع (O) | S6D.2 الإسقاط المؤجَّل (S) | — |
| P4 | S6C.3 العرض (Q) | S6C.4 الفاتورة: المندوب والطلب و`source` (D) | S6C.6 الرصيد المقدَّم (C) | — |
| P5 | S6C.5 التنقل (N) | — | — | المجموعة الكاملة |

**الملفات المشتركة، ومالك كل منها (لا يلمسها غيره في الموجة نفسها):**

| الملف | المالك | الموجة |
|---|---|---|
| `database.dart`، `tables/**`، `migrations/**`، `database_schema_history.dart`، `database_startup.dart`، `schema_v201.dart`، `reservation_parties_*`، `database_sql_constants.dart` | S | P1 فقط |
| `permission_codes.dart`، `role_grant_matrix*.dart`، `database_seeder_permissions*.dart`، `permission_categories.dart` | S | P1 |
| `delta_pull_service.dart`، `api_sync_pull_tables.dart`، `api_get_sync_pull.dart`، `id_namespace_service.dart`، `web_table_policy.dart`، `client_schema_gate.dart`، `setting_sync_strategy.dart` (المفاتيح المحلية)، `lan_pairing_schema.dart`/`lan_pairing_service.dart`، `database_pg_parity.dart` | S | P2 |
| `api_handler.dart` (سطر تسجيل الموجّه) و`test/golden/api_routes.txt` | S في P2 (البدائل)، ثم R في P3 (مسارات الإذن)، ثم C في P4 (مسار التطبيق) | بالتتابع، بسطر لكل جلسة |
| `sales_invoice_edit_dao.dart`، وملف دالة إلغاء الفاتورة (يُحدَّد بالبحث، والمرجّح `sales_actions_dao.dart` [لم أتحقق]) (منع التعديل والإلغاء) | R | P3 |
| `sales_orders_dao.dart` | O | P3 |
| `quotations_dao.dart` | Q | P4 |
| `api_sales_handler.dart` + ملفه الجديد، `api_routes_m1_pos.dart`، `cloud_document_poster.dart`، `sales_mutations_dao.dart` (معامل `source`) | D | P4 |
| `offline_sync_worker_replay_*.dart` | S في P2 (حذف حالات الحجز)، ثم R في P3، ثم C في P4 | بالتتابع |
| `assets/i18n/en.json`، `file_size_baseline.txt` | البروتوكول 1-2 في الخارطة | — |

---

## 13) ما لا يدخل 201 (لكيلا تتضخم الدورة)

- `sales_invoices.sales_rep_id`: يحلّ محله `rep_employee_id` القائم (F1).
- `sales_invoices.sales_order_id`: يحلّ محله الربط العكسي (F2 وF3).
- `sales_orders.converted_from_quotation_id` (F4).
- `sales_orders.order_type`، وعمود ملاحظات ثانٍ، و`approved_at/by` على **العرض** (على الطلب أُضيفا بقرار م-13).
- `cancelled_at/cancelled_by` على الطلب والعرض (يكفي `cancel_reason`).
- `delivery_notes.receiver_name` (م-15)، و`delivery_note_items.branch_id` (ب-8).
- عملة على الرصيد المقدَّم (م-14: السلفة بالعملة الأساسية فقط)، ورقم مستند للسلفة (`ADV-`، ومستندها سند القبض برقمه `RV`)، وعمود «باقي» مخزَّن، وعمود حالة على السلفة.
- `updated_at` على الجداول الجديدة، و`idempotency_key`، ويكفي `global_id`.
- فهرس على `sales_invoices.source`: يُضاف خاماً لاحقاً بلا توليد إن احتيج.
- عمود `copied_from_quotation_id`.
- «إذن استلام» للمشتريات (لم يُطلب).
- أي جدول لتطبيق المندوب على الهاتف (قرار: سطح المكتب فقط).
- تثبيت المستودع على المشتريات (قرار: المبيعات فقط، بلا مخطط أصلاً).
- `CHECK` على أي عمود مضاف بـ`ALTER`.
- تصحيح `paid_unallocated` في مسار `applyBookingDepositToInvoice` القديم: يُحذف المسار نفسه، ويُسجَّل العيب للتاريخ.
- تغيير `server/` (السحابة).

---

## 14) أسئلة المالك وقراراته (م-1 إلى م-7 توصيات المسودة، م-8 إلى م-17 محسومة 2026-11-24)

| # | السؤال | التوصية |
|---|---|---|
| م-1 | مربع «الأسعار تشمل ضريبة المبيعات» في عرض السعر (ص8): هل يغيّر الحساب لكل عرض، أم يعرض إعداد النظام فقط؟ | **يعرض إعداد النظام ويحفظه لقطة، ولا يُعدَّل**، اتساقاً مع هـ-14 في الفاتورة. وضع تسعير لكل مستند يمسّ محرك الحساب كله |
| م-2 | «نوع الطلب» في ص6: هل له قيم غير «طلب بيع مباشر»؟ | **لا عمود.** يُعرض «مباشر» أو «من عرض سعر» مشتقاً من رابط العرض. إن كانت هناك أنواع أخرى فيجب أن تُذكر **قبل الإغلاق** |
| م-3 | إلغاء فاتورة لها إذن تسليم معتمد | **يُمنع حتى تُلغى الأذون** بصلاحية الإلغاء، كما يُمنع التعديل (F5). البضاعة التي خرجت تُعاد بمرتجع لا بالإلغاء |
| م-4 | استرداد الرصيد المقدَّم نقداً: هل يلزم في هذه النسخة؟ | **المخطط يدعمه** (`kind='refund'`). **الواجهة والصلاحية لا تُبنيان** ما لم يطلبهما المالك، فالقرار (ب) ذكر التطبيق على فاتورة فقط |
| م-5 | مصادرة العربون (تحويله إلى إيراد) | **داخل المخطط (`kind='forfeit'`)، خارج الواجهة** (ت-35). **محسوم 2026-11-24 (م-10):** الصلاحية `customer_advances_forfeit` محجوزة (مدير النظام والمدير المالي)، والواجهة في S6C.6 بعد أن يحدد المحاسب حساب الإيراد والمعاملة الضريبية |
| م-6 | إسقاط جداول الحجوزات على تنصيبات PG | **ليس تلقائياً:** سكربت `scripts/drop_retired_bookings_pg.sql` يشغّله المشغّل بعد `pg_dump` ناجح، ثم ينفّذ التطبيق الشروط 1–3 بلا إسقاط. التطبيق لا يملك `pg_dump` |
| م-7 | المنح الافتراضي للصلاحيات الجديدة (جدول البند 8)، ومنه توسيع `sales_orders_*` من مدير النظام وحده إلى مدير الفرع والكاشير المتقدم | **موافقة على الجدول كما هو.** البديل الأضيق: مدير النظام وحده، والباقي يمنحه المدير يدوياً. (يُعدَّل بقراري م-11 وم-12: `quotes_manage` بلا الكاشير الأساسي، و`sales_orders_approve` لمدير النظام ومدير الفرع فقط) |

**قرارات المالك المحسومة بتاريخ 2026-11-24 (ملزمة، بتوصية المراجعة §6):**

| # | القرار | أين طُبِّق |
|---|---|---|
| م-8 | سلفة الشيك **قابلة للتطبيق عند التحصيل**، وتظهر رصيداً للعميل من الاستلام | §6-ب (القابل للتطبيق)، الملحق أ-1 |
| م-9 | عمود `cancel_reason` لطلب البيع وعرض السعر (يُلغي قرار س-1)، بلا `cancelled_at/by` | §3، §4 |
| م-10 | المخطط يدعم `kind='forfeit'`، وتُحجز `customer_advances_forfeit` (مدير النظام والمدير المالي فقط)، **ولا واجهة** في هذه النسخة؛ الواجهة ضمن S6C.6 بعد أن يحدد المحاسب حساب الإيراد والمعاملة الضريبية | §6-ب، §8، الملحق أ-5 |
| م-11 | `quotes_manage` لا للكاشير الأساسي (للمتقدم ومدير الفرع) | §8 |
| م-12 | `sales_orders_approve` لمدير النظام ومدير الفرع فقط | §8 |
| م-13 | `approved_at` و`approved_by` على طلب البيع، و`reserved_qty` و`line_no` على أسطره | §3 |
| م-14 | السلفة بالعملة الأساسية فقط | §6-أ |
| م-15 | `delivery_notes.delivered_at`، و**لا** اسم مستلم | §2-أ |
| م-16 | السلفة على مستوى العميل وتُطبَّق على فاتورة في فرع آخر لنفس العميل | §6-أ، §6 المزامنة |
| م-17 | عند الترقية تُمنح الصلاحيات الجديدة وحدها ولا تُعاد المنزوعة | §8 ملاحظات، §9-أ الخطوة 6، الملحق أ-5 |
| (ب) | مصدر السلفة: `payment_method` و`commercial_paper_id` و`sales_order_id`؛ حركات `apply/refund/forfeit/bounce/void` | §6-أ، §6-ب |
| (ج) | `delivery_note_items.invoice_item_id` بلا مفتاح أجنبي | §2-ب، F5 |

---

## 15) حدود هذه الوثيقة

- **لم يُشغَّل أي اختبار ولا بناء.** «يفشل أولاً» في البند 9 خطة، لا نتيجة.
- **قراءة القرّاء المساعدين** (الموسومة «قارئ») لم أُعِد فتحها. أهمها:
  - أسطر الصلاحيات وبذرة v77؛
  - `bookings_dao` 515–797؛
  - مطابقة PG؛
  - النسخة الاحتياطية؛
  - `file_size_ratchet_test`؛
  - اختبارات الترحيل القائمة؛
  - الملف الذهبي للمسارات.
- **[لم أتحقق] وتُحسم في أول جلسة S6B.2:**
  - هل يحذف دمج الأطراف و«تصفير النظام» على SQLite صلباً، فتصطدم بـFK من الجداول المتقاعدة؟ ودمج عميلين مكررين يعيد ربط `customer_advances.party_id` و`delivery_notes.party_id` [لم أتحقق من دالة الدمج].
  - هل يقرأ `role_grant_matrix_test` نص المصفوفة حرفياً؟
  - معالجة رد 4xx في الصندوق الصادر.
  - موضع `recordSeen` لكتابة `last_client_schema`.
  - هل تسحب تطبيقات الهاتف أياً من جداول الحجز؟
  - أثر حذف `SalesOrderSyncStrategy` على `/api/sales-orders` GET (ت-15).
  - مفردات طريقة الدفع بين الطلب (`bank`) والفاتورة (`card`) عند التحويل.
  - دالة إلغاء الفاتورة وهل تحذف أسطراً.
  - الأثر الميداني لأسطر جداول غير مقصوصة بالفرع على عملاء الفروع.
  - أن مسار تعديل العرض والطلب على المضيف يكتب الحقول الحاضرة فقط لحمولة عميل 200.
- **حُسم وحُذف من هذا البند (ت-36):** `m.createTable` يُصدر `IF NOT EXISTS` (ق-34، الكود يعتمد عليه عند كل إقلاع)؛ أسماء أعمدة `role_permissions` ووجود جدول تجاوزات المستخدم (ق-44: لا جدول)؛ كيف يقصّ الخادم الجداول التعاملية على الفرع (ق-29: `_syncPullBranchColumn`).
- **القيم والأحجام** مقيسة على HEAD `fbe155a8` (2026-11-23). أي تعديل غير ملتزم يلمس هذه الملفات قبل P1 يُعيد القياس.

---

## ملحق أ: ما يلزم تنفيذه من الكود خارج المخطط (قبل ربط الواجهات)

كلها كود في S6B/S6C بلا عمود ولا جدول جديد (لا تفتح دورة توليد). المصدر: مراجعة خارجية 2026-11-24 §2 و§4 والقرارات المحسومة. كل بند يُثبَت باختبار يُكتب فاشلاً أولاً.

**أ-1 مسار الأوراق التجارية لسلفة الشيك (S6C.6)** [المراجعة §2-أ، §2-د]
- اليوم: استلام الشيك الوارد `pending` يقيّد مدين أوراق القبض / دائن حساب العميل ويخفض `parties.balance`، ولا معامل يوجّه الدائن إلى 2134.
- المطلوب: `createCommercialPaper` يقبل معاملاً يجعل قيد `pending` دائنه **2134** ويتخطى `adjustPartyBalance` (**قيد الاستلام لا يخفض رصيد العميل في حالة العربون**).
- عند `bounced` لورقة مرتبطة بسلفة: القيد مدين 2134 لا مدين العميل، وبلا تحريك الرصيد، مع كتابة حركة `bounce` في المعاملة نفسها.
- **مسار ذرّي واحد على المضيف:** `POST /api/customer-advances` ينفّذ **سند القبض + الورقة التجارية + السلفة في معاملة واحدة** (شاشة سند القبض اليوم تكتبها في كتابات منفصلة، ولا يصلح للسلفة). `safe_transactions.reference_type='customer_advance'` و`reference_id` = معرّف السلفة.
- مفتاح القيد الحتمي (`cp` + `global_id` الورقة + الفعل) يبقى. يُمنع: تحصيل جزئي ورقة مرتبطة بسلفة، وإلغاء ورقة مرتبطة بسلفة قبل `void`، وإعادة إيداع شيك سلفة مرتد.
- حد الائتمان (`enforceCreditLimit`) وكشف حساب العميل: تطبيق السلفة مع إنشاء الفاتورة في معاملة واحدة وطرح المطبَّق **المحصَّل** من `newCredit`؛ واستثناء فئة `customer_advance` والأوراق المرتبطة بسلفة من حركة الذمة وعرضها في قسم «سلف» (المراجعة §2-ز).
- منع الصرف المزدوج: التطبيق والاسترداد والارتداد على المضيف فقط، و`SELECT … FOR UPDATE` على صف السلفة على PG (انظر أ-4)، و`global_id` الحركة من العميل، والشاشة تقرأ الباقي من المضيف.
- قاعدة العرابين المنقولة (ق-38): سلفة `booking_deposit` بلا `receipt_safe_txn_id` تُطبَّق بتأكيد صريح وسطر سجل؛ و`payment_method='cash'` للمنقول.

**أ-2 مسار الطلب: عيب `convertSOToInvoice` وثغرة تغيير الحالة (S6C.2)** [المراجعة §2-ح، ق-51]
- **عيب `convertSOToInvoice`:** يُنشئ الفاتورة (فيُخصم المخزون) **قبل** تحرير الحجز (`sales_orders_dao.dart:295-311` ثم `:317-330`)، وشرط الخصم يطرح المحجوز (`inventory_dao.dart:572`)؛ فطلب معتمد حجز كل المتاح يفشل تحويله بـ«الكمية غير كافية». **العلاج:** تحرير الحجز **قبل** إنشاء الفاتورة داخل المعاملة نفسها، ويستعمل `reserved_qty` للتحرير بما حُجز فعلاً.
- **ثغرة المسار القائم** `PUT /api/sales-orders/<id>/status` (`api_data_documents.dart:242-257`): يكتب الحالة فقط، بلا تحقق انتقال، وبلا حجز على المضيف، وبصلاحية `sales_edit`، فيقبل `confirmed` ويتجاوز `sales_orders_approve`. **العلاج:** يتحقق من الانتقال، ويطلب `sales_orders_approve` عند `confirmed` وعند مغادرته، وينفّذ الحجز والتحرير على المضيف (مع كتابة `approved_at/approved_by/reserved_qty`).
- حذف طلب مشتق من عرض يفرّغ `converted_to_sales_order_id` ويعيد العرض «معتمد» في المعاملة نفسها (ت-16، ت-32).
- الاعتماد محصور بمستودعات المستخدم؛ و«إرجاع إلى مسودة» تحت `sales_orders_approve`.

**أ-3 التحديثات الشرطية `rowsAffected` لمنع التحويل المكرر**
- تحويل الطلب إلى فاتورة وتحويل العرض إلى طلب/فاتورة: `UPDATE … WHERE id=? AND status=<المتوقعة> AND converted_to_* IS NULL`، وإن كان `rowsAffected = 0` يُلغى الإجراء ويُرجَع خطأ «تم تحويله مسبقاً» (لا إدراج فاتورة ثانية). المكان: `sales_orders_dao.dart` و`quotations_dao.dart`، داخل المعاملة.

**أ-4 قفل صف الفاتورة على PG**
- عند تطبيق السلفة على فاتورة واعتماد إذن التسليم: `SELECT … FOR UPDATE` على صف الفاتورة (وعلى صف السلفة) أول المعاملة، قبل حساب الباقي وكتابة التطبيق، وإلا قرأت معاملتان الباقي نفسه. على SQLite تكفي المعاملة المتسلسلة.

**أ-5 أكواد الصلاحيات الجديدة وجدول منحها النهائي** [§8 + م-10 إلى م-12 وم-17]
- تُضاف إلى `PermissionCodes` و`masterList` و`role_grant_matrix*` والبذرة معاً (اختبار التطابق)، وتُنفَّذ في `lib/presentation` أو `lib/core` وإلا `knownUnenforced` بسبب موثَّق:

| الكود | الفئة | مدير النظام | مدير فرع | مدير مالي | محاسب | كاشير متقدم | كاشير | مدير مخزون / مشرف مخزن / مخزني |
|---|---|---|---|---|---|---|---|---|
| `delivery_notes_view` | distribution | ✔ | ✔ | — | — | — | — | ✔ (مدير مخزون، مخزني، مشرف مخزن) |
| `delivery_notes_manage` | distribution | ✔ | ✔ | — | — | — | — | ✔ (مدير مخزون، مشرف مخزن) |
| `delivery_notes_approve` | distribution | ✔ | ✔ | — | — | — | — | — |
| `delivery_notes_cancel` | distribution | ✔ | — | — | — | — | — | — |
| `sales_orders_view` | sales | ✔ | ✔ | — | ✔ | ✔ | — | — |
| `sales_orders_create` / `_edit` | sales | ✔ | ✔ | — | — | ✔ | — | — |
| `sales_orders_convert` | sales | ✔ | ✔ | — | — | — | — | — |
| `sales_orders_delete` | sales | ✔ | — | — | — | — | — | — |
| **`sales_orders_approve`** | sales | ✔ | ✔ | — | — | — | — | — |
| **`quotes_manage`** | sales | ✔ (شامل) | ✔ | — | — | ✔ | **—** | — |
| `customer_advances_view` | customers | ✔ | ✔ | ✔ | ✔ | — | — | — |
| **`customer_advances_receive`** | customers | ✔ | — | ✔ | ✔ | — | — | — |
| `customer_advances_apply` | customers | ✔ | ✔ | ✔ | ✔ | — | — | — |
| **`customer_advances_forfeit`** (محجوز، بلا واجهة) | customers | ✔ | — | ✔ | — | — | — | — |
| `customer_advances_refund` | customers | يُعرَّف فقط إن أُقرّت واجهته (م-4): مدير النظام، مدير مالي | | | | | | |

- مدير النظام يأخذ الكل بـ`syncAllPermissions`. `quotes_view` يبقى للكاشير الأساسي.
- **الترقية (م-17):** `grantMissingDefaults()` الحالي يعيد كل منحة نزعها المشغّل لكل الأدوار [`role_grant_preflight_service.dart:192-198,247-249`]. في 201 تُحسب **الأكواد الجديدة وحدها** (فرق قائمة الأكواد المعروفة) وتُمنح لأدوارها، ثم تُختم بصمة المصفوفة؛ ولا يُعاد منح ما نزعه المشغّل. اختبار: `role_grants_respect_operator_removal_test` يمتد ليغطي ترقية 201.

**أ-6 الفهارس الخام الفريدة بعد فحص التكرارات**
- الفهارس الفريدة الخام (`ux_delivery_notes_number`، `ux_dni_note_item`، `ux_ca_source_ref`، `ux_ca_paper`) تُنشأ في `ensureSchemaV201()` **بعد** استعلام تكرارات على البيانات القائمة؛ إن وُجد تكرار يُسجَّل ولا يُنشأ الفهرس (لا يوقف الإقلاع)، فتُعالَج القيم يدوياً. الفهارس العادية (`idx_ca_sales_order`، `idx_quot_converted_so`، `idx_quot_converted_inv`، `idx_so_converted_invoice`) بلا فحص.

**أ-7 `_syncPullBranchColumn` لـ`delivery_notes`**
- تسجيل `'delivery_notes': 'branch_id'` في `api_sync_pull_tables.dart` (مع `sales_invoices`)، وأسطر الإذن بلا قصّ؛ إضافة `parentFks`/`partyFkByTable` (§2-ج، §6)؛ وإعادة `_dmAddColumns` عند كل إقلاع (§9-أ الخطوة 3).

**أ-8 بنود أخرى من المراجعة (كود، بلا مخطط)**
- حمل `source` في حمولة التنزيل الأول أو عرض الفراغ «غير معروف» (ق-16).
- نقل `sales_orders` و`sales_order_items` إلى `deltaOnlyTables` وحذف `SalesOrderSyncStrategy` (ت-15).
- `DeliveryNoteDraft.clientRequestId` (32 خانة سداسية) يُكتب في `global_id` كما هو (ق-31).
- تقرير جديد «كشف سلف العملاء» وتقرير «سلف بشيكات غير محصَّلة» (`due_date`) ومطابقة 2134 = مجموع باقي السلف غير المحذوفة في أداة S1.
- عيوب قائمة في الأوراق التجارية تُسجَّل ولا تُصلَح هنا: إلغاء ورقة `pending` لا يعكس قيدها، و`partialCollection` يكتب فوق `amount`، وإعادة إيداع شيك مرتد تقيّد دائن أوراق القبض مرتين.
