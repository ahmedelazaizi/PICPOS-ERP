# تدقيق الترقيم التسلسلي — قرار المحاسب (28)

> «كل شيء بنشتغل عليه يحمل رقماً تسلسلياً: المبيعات ومردود المبيعات، المشتريات ومردود المشتريات، القيود، القبوضات، المصروفات، وكذلك طلبات البيع وطلب الشراء وسند الإدخال وسند الإخراج وعرض السعر: كلها لها رقم».

الفرع `feat/invoice-designer-phase1-20261108` · HEAD `a111523d` + تعديلات هذه الجلسة (غير مُسلَّمة بـ commit).
**قيد:** لا تغيير مخطط (لا فهرس فريد جديد) ولا تغيير للصيغ المرئية الجارية. لذلك الفرادة تُفرض بالكود (عدّاد `document_sequences` + حارس `isTaken` داخل المعاملة)، لا بقيد قاعدة.

## 0. الآليات الموجودة (قبل هذه الجلسة)

| الآلية | الموضع | الخلاصة |
|---|---|---|
| `generateInvoiceNumber(prefix)` | `lib/data/database/database_numbering.dart:28` | عدّاد لكل بادئة في `document_sequences`، **يرفض الاستدعاء خارج معاملة** (`:36-41`)، `FOR UPDATE` على PG (`:91-96`)، بذرة = أكبر لاحقة (R9) (`:117-160`)، تخطّي المحجوز للفواتير فقط (`:195-205`)، صيغة `<DISPLAY>-<n>` بلا حشو (`:219`). |
| فهرسا الفرادة الجزئيان | `lib/data/database/migrations/invoice_number_unique_index.dart:37-44` | فواتير البيع (غير المردودة، الحيّة) وفواتير الشراء `(invoice_number, supplier_id)`؛ **يُركَّبان فقط إن خلت القاعدة من التكرار** (`:80-119`) — قد لا يوجدان. |
| `nextDocumentNumber` / `maxNumericSuffix` | `lib/core/utils/document_number_utils.dart` | DEFECT-011: أكبر لاحقة + 1 — **بلا عدّاد ولا قفل**، ويعيد استعمال أعلى رقم بعد حذفه. |
| `resolveServerInvoiceNumber` | `lib/services/api/server_invoice_number.dart:29` | R4: الخادم يعطي المتأخر `MAX+1` عند تصادم رقمين بـ`globalId` مختلف. |
| **(جديد)** `allocateDocumentNumber` | `lib/data/database/document_sequence_allocator.dart` | المُخصِّص المعتمد الوحيد لغير الفواتير (انظر §3). |

## 1. الجدول التفصيلي لكل نوع

الرموز: ✅ سليم · ⚠ ثغرة · ✖ لا رقم. «قبل/بعد» = قبل/بعد إصلاحات هذه الجلسة.

### 1.1 فاتورة بيع (sales_invoice)
- (i) نعم. (ii) `generateInvoiceNumber('Receipt'/'INV')` من `sales_transaction_orchestrator.dart:206` (قياسي) و`:947-952` (عميل)؛ العمود `sales_invoices.invoice_number`.
- (iii) `POS-n` / `SINV-n` (البادئة قابلة للتعديل من الإعدادات)؛ عدّاد واحد لكل قاعدة (لا سنة، لا فرع). على الخادم يُسبَق بـ`<BRANCH>-` (أو `CLTCL-` بلا رمز فرع): `api_sales_post_support.dart:67`.
- (iv) معاملة + `FOR UPDATE` على PG + فهرس جزئي فريد (إن ركِّب) + `resolveServerInvoiceNumber` على الخادم. لا إعادة محاولة عند التصادم داخل المولِّد (تخطّي حلقي فقط).
- (v) الفجوات: الحذف الناعم لا يعيد الرقم ✅ (العدّاد لا يتراجع)؛ فشل الإدخال يتراجع بالعدّاد (نقطة حفظ) ✅. **R6 (قبل):** الجهاز يطبع `POS-1` والخادم يخزّن `CAI-POS-1` ⇒ المطبوع ≠ المخزَّن دائماً في وضع العميل — والعميل **لا يتبنّى** رقم الخادم (`cwi_trading_sales.dart:16-62` لا يقرأ الجواب؛ `sales_sync_strategy.dart:163-199` يتخطّى الصف المحلي المطابق). **بعد:** الجهاز يختم الرقم بنفس القاعدة (`client_invoice_number.dart`، `client_sale_numbering.dart`، `sales_transaction_orchestrator.dart:947`) فالمطبوع = المخزَّن إلا عند تصادم حقيقي. **المتبقي (DEFECT-033):** جهازان من فرعٍ واحد لكلٍّ منهما عدّاده المحلي ⇒ يصدران `POS-1` معاً ⇒ الخادم يعيد ترقيم الثاني (يُسجَّل ويُعاد في `invoiceNumberReassignedFrom`).
- (vi) قياسي ✅ / خادم ✅ / عميل ⚠ (أعلاه).
- (vii) اختبارات: `voucher_numbering_atomicity_test`, `numbering_*` (موجودة) + `[NUM-001]`, `[NUM-020]`.
- الشدّة: **S2 → S2 (متبقٍّ في تصادم الأجهزة)**.

### 1.2 مردود مبيعات
- (i) نعم. (ii) `returns_repository_impl.dart:365` `generateInvoiceNumber('SRET-')` (مردود بفاتورة)؛ `RET-` للمردود السريع (`sales_transaction_orchestrator.dart:206`). العمود `sales_invoices.invoice_number` (نوع `return`) / سند.
- (iii) `SRET-n`/`RET-n`. المرتجعات **مستثناة من الفهرس الفريد** (`invoice_number_unique_index.dart:35`) — الفرادة بالعدّاد فقط.
- (v) كما 1.1. (vi) عميل: نفس مسار 1.1 (`RET-` يُختم برمز الفرع).
- (vii) `[NUM-002]`. الشدّة S3 (عدّاد فقط، لا فهرس).

### 1.3 فاتورة شراء
- (i) **نعم لكن ليس دائماً داخلياً.** (ii) `purchase_dao.dart:239-242`: `invoiceNumber = supplierInvoiceNumber` إن أُدخل رقم المورد، وإلا `generateInvoiceNumber('PUR')`.
- (iii) `PINV-n` أو **نص حرّ من المورد** (غير تسلسلي، قد يتكرر بين الموردين، فرادته بـ`(invoice_number, supplier_id)` فقط).
- (iv) `_assertSupplierInvoiceNumberFree` + الفهرس الجزئي.
- (v) **فاتورة بلا رقم داخلي تسلسلي كلما أُدخل رقم المورد** (وهو الاستعمال العادي، `Phase 5`). تعارض مباشر مع القرار (28). **لم يُصلَح**: عشرات الاختبارات والواجهات تقوم على `invoiceNumber == supplierInvoiceNumber` (`client_issues_4_5_7_investigation_test.dart:235`) وهو قرار منتج سابق ⇒ **DEFECT-032 (قرار مالك)**؛ الحل المقترح: دائماً `PINV-n` في `invoice_number` ورقم المورد في `supplier_invoice_number` (العمود موجود، بلا مخطط).
- (vi) قياسي ✅ / خادم: `api_purchase_handler.dart:239` نفس DAO / عميل: الخادم يخصّص.
- (vii) `client_issue_m4_duplicate_invoice_no_test` + `[NUM-003]` (بلا رقم مورد).
- الشدّة: **S2 (تصميم)**.

### 1.4 مردود مشتريات
- (i) نعم. (ii) `purchases_repository_impl.dart:934`, `api_purchase_handler.dart:418,754`: `generateInvoiceNumber('PRET-')` ⇒ سند `PRET-n`.
- (iii) عدّاد عام. (iv) معاملة + FOR UPDATE PG. (vii) `[NUM-004]`. الشدّة S3.

### 1.5 قيد يومية (journal_entries.entry_number)
- (i) نعم. (ii) `_generateEntryNumber` في `accounting_dao_reads.dart:146` ← `accounting_dao_writes.dart:489`.
- (iii) `JE-YYYY-NNNNN` (سنة **تاريخ القيد** — ACC-009)؛ مفتاح العدّاد `JE-YYYY`.
- (iv) **قبل:** قراءة-ثم-كتابة بلا `FOR UPDATE` على PG؛ إدراج البذرة الأول **غير idempotent** (يفشل بـ23505 ويُسقط معاملة المُستدعي)؛ البذرة بـ`MAX` **نصّي** فيخطئ بعد `99999` (`"99999" > "100000"` نصّياً). **بعد:** المُخصِّص المعتمد (قفل PG، `ON CONFLICT DO NOTHING`، أكبر لاحقة رقمية، حارس `isTaken`).
- (v) قيد مقلوب/محذوف لا يعيد رقمه ✅. عميل: القيود تُولَّد على الخادم وتُسحب برقمها (`journal_sync_strategy.dart:173`، السقوط `SYNC-<id>` فقط لو غاب الرقم) ✅.
- (vi) **PG: غير مُختبَر** (§5).
- (vii) `[NUM-005]` ×3 (تسلسل، تسابق، بذرة > 99999). الشدّة **S2 → S3 (PG غير مُتحقَّق)**.

### 1.6 سند قبض / 1.7 سند صرف ومصروف
- (i) نعم. (ii) `treasury_voucher_dao.dart:74,214,414` ⇒ `RV`→`RCPT-n`, `PV`→`PMT-n`؛ `operational_expenses_dao.dart:503` `PV`؛ `voucher_account_transfer_dao.dart:142`؛ مصروفات HR `hr_extensions.dart:602,850` (`PV`/`ADV`)؛ إلغاء `VD` (`sales_actions_dao.dart:287`، `purchase_void_dao.dart:105`).
- (iii) `<PREFIX>-n` عدّاد عام. (iv) معاملة + FOR UPDATE PG؛ **لا فهرس فريد** على `safe_transactions.voucher_number`.
- (v) عميل: `api_data_treasury.dart:293-297,411-415` الخادم يولّد رقمه (الجهاز لا يرسل رقمه) ⇒ رقم الجهاز المحلي ≠ رقم الخادم (R6) **للسندات** — **لم يُصلَح هنا** (المسار يمر بمزامنة `safe_transactions` والمطبوع غالباً من الجهاز) ⇒ ضمن **DEFECT-033**.
- (vii) `[NUM-006]`. الشدّة S2 (عميل) / S3 (قياسي).
- ملاحظة: `PAY<millis>` في `payment_voucher_picpos_screen.dart:435` و`payment_voucher_dialog*.dart:884/898` هو `payment_allocations.payment_number` وليس رقم السند (السند `PMT-n`)؛ غير تسلسلي (طابع زمني) ⇒ **DEFECT-034 (S3)** لم يُصلَح (ليس مستنداً من قائمة المحاسب).

### 1.8 أمر بيع (sales_orders.order_number) / 1.9 أمر شراء
- (i) نعم. (ii) `_nextSONumber`/`_nextPONumber` (`sales_orders_dao.dart:52`, `purchase_orders_dao.dart:71`)؛ الخادم `api_data_documents.dart:~40,~170`.
- (iii) `SO-NNNNN` / `PO-NNNNN` (5 خانات). (iv) **قبل:** أكبر لاحقة + 1 بلا عدّاد ولا قفل: يعيد استعمال **آخر رقم بعد حذفه**، ويتصادم على PG. **بعد:** المُخصِّص (عدّاد دائم، لا إعادة).
- (v) عميل: الجهاز يرسل رقماً «تلميحاً» (الآن `peekDocumentNumber` لا يحرق عدّاداً) والخادم يحتفظ به إن كان حرّاً وإلا يخصّص التالي؛ لا إدخال محلي في وضع العميل ⇒ الرقم المعتمد هو ما يسحبه الجهاز لاحقاً (`sales_order_sync_strategy.dart:105`). (vii) `[DEFECT-011]` القائم + `[NUM-007]`. الشدّة S2 → S3.

### 1.10 سند إدخال / 1.11 سند إخراج (inventory_bonds، type in/out/opening)
- (i) نعم. (ii) `inventory_service.dart:70,309` `generateInvoiceNumber('BND')` → `BND-n`؛ **مسار الخادم** `api_data_inventory.dart:455` كان `BND-<millis>`.
- (iii) عدّاد `BND` مشترك للإدخال والإخراج (تسلسل واحد للسندات). (iv) معاملة.
- (v) **قبل:** رقم الخادم طابع زمني غير تسلسلي، ورقم الجهاز المحلي لا يُرسَل أصلاً ⇒ المطبوع ≠ المخزَّن. **بعد:** الجهاز يرسل `bondNumber` (`inventory_service.dart` `_bondNumber`) والخادم يحتفظ به إن كان حرّاً وإلا `BND-n` من العدّاد نفسه.
- (vii) `[NUM-012]`. الشدّة S2 → S3.

### 1.12 عرض سعر (quotations)
- (i) نعم. (ii) `drift_quotations_repository.dart` `_nextNumber`؛ الخادم `api_data_documents.dart:~300-321`.
- (iii) `Q-yyyymmdd-n` **عدّاد يومي**. (iv) **قبل:** أكبر لاحقة+1 (يعيد آخر رقم محذوف) + فحص أصحاب الرقم بعد الإدخال (إعادة ترقيم). **بعد:** عدّاد دائم لكل يوم.
- (vii) `[QUO-001]`, `[DEFECT-011]` + `[NUM-008]`. الشدّة S3.

### 1.13 تحويل مخزني (inventory_bonds type transfer)
- (i) نعم لكن **طابع زمني**: `inventory_transfers_dao.dart:64` `TRF-<millis>` — غير تسلسلي، يتصادم داخل الملّي ثانية، غير مقروء. **بعد:** `TRF-n` تسلسلي (بذرة العدّاد تتجاهل لواحق الـ13 خانة القديمة `kMaxSerialDigits`). المسار المرحلي (`WhDeskTransfers`) له رقمه الخاص (لم يُدقَّق تفصيلاً). (vii) `[NUM-010]`. الشدّة S2 → S3.

### 1.14 طلب توريد مخزني (stock_requisitions)
- `REQ-yyyymmdd-<millis%10000>` من الواجهة (`stock_requisitions_controller.dart:145-147`): **عشوائي** (تصادم بمفارقة أعياد الميلاد). **بعد:** الريبو يستبدله بعدّاد يومي بالصيغة نفسها `REQ-yyyymmdd-NNNN` (`inventory_repository_impl.dart:createStockRequisition`). غير مزامَن (وثيقة محلية). `[NUM-011]`. S2 → S3.

### 1.15 أمر تصنيع
- `manufacturing_dao.dart:311` `MFG-NNNNN` بـ**`count(*)+1`** — يتكرر بعد الحذف. **بعد:** المُخصِّص في معاملة مع الإدخال. `[NUM-009]`. وضع العميل: v166 يحمل `globalId` ولا يعتمد الرقم. S2 → S3.

### 1.16 تذكرة مطبخ (work_orders / KDS)
- `kitchen_dao.dart:57` `WOdd-NNN` بـ`count` ليوم اليوم؛ **`dd` يوم الشهر فقط** ⇒ يتكرر بين الأشهر، و`count` يتكرر بعد حذف/إلغاء. **بعد:** عدّاد يومي بمفتاح التاريخ الكامل + حارس `isTaken` (يتخطّى رقم شهر سابق). طباعة المطبخ نفسها تستعمل رقم الفاتورة/`orderNumber` اليومي (`kitchen_service.dart:75`، `table_pos_kitchen_send.dart:87-122` `WO<stamp>-n` للشريحة). `[NUM-013]`. S3.

### 1.17 وردية (shift)
- رقمها = `shift.id` (`api_data_m1_pos_shifts.dart:90,172,388`) — تسلسلي لكنه **معرّف قاعدة** لا رقم مستند: على جهاز عميل `id` محلي مختلف عن الخادم. لا تغيير. S3.

### 1.18 كشوف حساب عميل/مورد
- لا رقم مستند (تقرير بتاريخ، ليس مستنداً محاسبياً قائماً بذاته). ✖ — **قرار**: لا يلزم إلا لو اعتُبر الكشف مستنداً مُصدَراً.

### 1.19 استبدال (exchange)
- مستنداه: مردود `SRET/RET-n` + فاتورة بيع `POS-n` (`exchange_repository_impl.dart` عبر `SalesTransactionOrchestrator`)؛ ورقم الربط `exchange` على الخادم بحمولة واحدة (`submitExchange`). يرثان 1.1/1.2 (بما فيه ختم الفرع). S3.

## 2. الجدول الموجز

| النوع | رقم؟ | مولِّد | قبل | بعد | شدّة متبقية |
|---|---|---|---|---|---|
| فاتورة بيع | ✅ | `generateInvoiceNumber` | R6: مطبوع≠مخزَّن | ختم موحّد | S2 تصادم أجهزة (DEFECT-033) |
| مردود مبيعات | ✅ | `generateInvoiceNumber` | بلا فهرس | = | S3 |
| فاتورة شراء | ⚠ | رقم المورد أو `PUR` | لا رقم داخلي مع رقم المورد | — | **S2 (DEFECT-032 قرار)** |
| مردود مشتريات | ✅ | `generateInvoiceNumber` | — | — | S3 |
| قيد يومية | ✅ | `_generateEntryNumber` | لا قفل PG، بذرة نصّية | مُخصِّص معتمد | S3 (PG غير مُختبَر) |
| سند قبض/صرف/مصروف | ✅ | `generateInvoiceNumber` | عميل: رقم الخادم≠الجهاز | — | S2 عميل (DEFECT-033) |
| أمر بيع/شراء | ✅ | max+1 | يعيد آخر رقم، سباق PG | مُخصِّص | S3 |
| سند إدخال/إخراج | ✅ | `BND` / ملّي ثانية | طابع زمني على الخادم، رقم لا يُرسَل | تسلسلي + احتفاظ برقم الجهاز | S3 |
| عرض سعر | ✅ | max+1 يومي | يعيد آخر رقم | عدّاد | S3 |
| تحويل مخزني | ⚠ | `TRF-<ms>` | غير تسلسلي | `TRF-n` | S3 |
| طلب توريد | ⚠ | عشوائي | تصادم | عدّاد يومي | S3 |
| أمر تصنيع | ✅ | `count+1` | يتكرر | مُخصِّص | S3 |
| تذكرة مطبخ | ✅ | `count` يومي | يتكرر | عدّاد | S3 |
| وردية | ✅ (id) | `shift.id` | — | — | S3 |
| كشف حساب | ✖ | — | — | — | قرار |
| دفعة تخصيص `PAY…` | ⚠ | ms | غير تسلسلي | — | S3 (DEFECT-034) |

## 3. المُخصِّص المعتمد (`allocateDocumentNumber`)
`lib/data/database/document_sequence_allocator.dart` (ملف جديد؛ يُصدَّر عبر `migrations/invoice_number_unique_index.dart` حتى تراه ملفات `part` دون المساس بـ`database.dart`). العقد: معاملة (نقطة حفظ داخل معاملة المُستدعي ⇒ لا حرق عند الفشل) · أول استعمال: بذرة = أكبر لاحقة رقمية + 1 (لواحق > 9 خانات تُهمَل) · على PG `FOR UPDATE` · `ON CONFLICT DO NOTHING` · حارس `isTaken` · لا يتراجع العدّاد ⇒ **رقم محذوف لا يعود**.
`generateInvoiceNumber` يبقى مولّد **الفواتير والسندات** (نفس جدول العدّاد ونفس دلالات `next_value`، فيتشاركان مفتاح `BND` بأمان).

## 4. بوابة «فريد» مقابل «بلا فجوات»
النظام الآن **فريد ومتسلسل بلا إعادة استعمال**، وليس **خالياً من الفجوات**: حذف مستند/إلغاؤه يترك فجوة (متعمَّد: `auditNumberingGaps` يقرأ فقط — القانون الضريبي المصري يمنع إعادة الترقيم). فجوات إضافية قد تنشأ على الخادم عند إعادة ترقيم تصادم. **قرار للمالك** إن أراد التزام «بلا فجوات» لفواتير البيع (يتطلب منع الحذف الناعم + عدّاداً مقفولاً).

## 5. ما لم يُتحقَّق منه
- **PostgreSQL**: لم يُشغَّل شيء على PG. اختبار مطلوب: (أ) 16 تخصيصاً متزامناً على اتصالين لـ`JE-YYYY` و`SO-`/`PO-`/`MFG-`/`TRF-`/`BND` ⇒ 16 رقماً مختلفاً؛ (ب) سباق «أول استعمال» لمفتاح جديد (لا 23505)؛ (ج) صحة `SELECT … FOR UPDATE` عبر `customStatement` مع `?`؛ (د) `ON CONFLICT (prefix) DO NOTHING`.
- مسار التحويل المرحلي `WhDeskTransfers` (رقمه)، وإنشاء القيد اليدوي على جهاز عميل (هل يتولّد محلياً قبل الخادم؟).
- لم يُستعمل `fleet_harness` لاختبار طرف-لطرف عميل↔خادم؛ اختبارات وضع العميل `[NUM-020]` تتحقق من القاعدة المشتركة ومن `resolveServerInvoiceNumber` على قاعدة حقيقية، لا من HTTP كامل.
