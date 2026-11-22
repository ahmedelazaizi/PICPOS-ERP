# حالة واجهتَي طلب البيع وعرض السعر (P0 / S6A.3 ثم S6A.2)

> **النطاق:** واجهة ومسودات نقية فقط. لا Drift ولا جداول ولا ترحيل ولا مزامنة ولا API.
> الشاشتان **غير مربوطتين** بالتنقل ولا بمسار حفظ (الربط في S6C.2 وS6C.3).
> المرجع: ص6 (طلب البيع) وص8 (عرض السعر) وص2 من `D:\qa\company_requests_pdf\`، ووثيقة المخطط [schema_201_spec.md](<schema_201_spec.md>) القسمان 3 و4.

## 1) ما نُفِّذ

### النماذج النقية (`lib/domain/models/`)
- `sales_document_line.dart`: سطر مشترك (`SalesDocumentLine`) فيه `unit_name` و`quantity_in_base` (= الكمية × معامل الوحدة)، وخصم السطر نسبةً مع تحويل «بالقيمة» بلا تقريب (`withDiscountAmount`)، وإجماليات `SalesDocumentTotals.compute` **عبر `FinancialUtils.calculateInvoiceTotals` وحدها** (الخصم قبل الضريبة، ثلاث خانات، شامل/غير شامل)، وفحص الأسطر المشترك.
- `sales_order_draft.dart`: `SalesOrderDraft`، و«نوع الطلب» **مشتق** من `sourceQuotationId` (مباشر / من عرض سعر) بلا عمود، والتحقق، وشروط التسليم (`warehouse_pickup`/`deliver_to_customer`) وطرق الدفع، و`canConvertToInvoice` عبر `salesOrderCanConvert` القائمة.
- `quotation_draft.dart`: `QuotationDraft`، ولقطة `pricesIncludeTax` **لا يعدّلها `copyWith`** (تُثبَّت عند الإنشاء بـ`withNewTaxSnapshot` ثم تبقى)، و`pricesValidUntilExpiry`، والصلاحية، و`canConvertToSalesOrder`/`canConvertToInvoice`، و`copyForNew` (نسخ العرض = صف جديد بلا رقم ولا روابط).

### الواجهات (`lib/presentation/`)
- `sales_orders_picpos/`: `sales_order_form_picpos.dart` (بطاقتا «بيانات العميل وشروط البيع» و«بيانات الطلب»، بحث العميل النصي، موعد التسليم المتوقع، الأسطر، ملاحظات الطلب، الشريط السفلي)، و`sales_order_form_repository.dart` (واجهة مجردة: `saveDraft`/`approve`/`convertToInvoice`).
- `quotations_picpos/`: `quotation_form_picpos.dart` (شريط بيانات العرض، الأسطر، بطاقتا «شروط العرض» و«ملاحظات»، شريط «ملخص العرض»، أزرار: رجوع، معاينة، تحويل إلى طلب بيع، تحويل إلى فاتورة، نسخ العرض، حفظ كمسودة، حفظ واعتماد)، و`quotation_form_repository.dart` (مجردة: `saveDraft`/`saveAndApprove`/`convertToSalesOrder`/`convertToInvoice`/`copyQuotation`).
- **لبنات مشتركة** (في `sales_orders_picpos/` لأن الطلب أولاً، ويستوردها العرض): `picpos_doc_widgets.dart` (حقول وبطاقات وأزرار بكثافة الفاتورة)، `picpos_doc_lines_card.dart` (بحث الصنف والماسح وجدول الأسطر)، `picpos_doc_bar.dart` (الشريط السفلي، وحارس الشاشة المتسخة `PicPosDocDirtyGuard`، والمعاينة)، `picpos_doc_lookups.dart` (أنواع الاختيار النقية)، `picpos_doc_issue_text.dart`.
- **المُعاد استعماله من الفاتورة المعتمدة بدل النسخ:** `PicPosInvoiceDensity` وحدود الجدول والترويسة (`picPosTableMinWidth`، `picPosHeaderIsThreeColumns`)، و`PicPosPartySearchField` (بحث العميل النصي)، و`PicPosScanCapture` (الماسح من أي حقل)، و`UnifiedProductSearchField`، و`DirtyScreensRegistry` (فهرسا الشاشتين `-7010` و`-7011`)، وأنواع `PicPos*Option`.
- **ما لم يُعَد استعماله ولماذا:** ترويسة/جدول/شريط الفاتورة ملفات `part of` خاصة مربوطة بحالة `_PicPosInvoiceFormState` ولا يمكن استيرادها من خارجها؛ فبُنيت لبنات جديدة بالكثافة والحدود نفسها (لم يُنسَخ منطق مالي). كذلك `PicPosLineDiscountField` مربوط بـ`PicPosInvoiceLine`، فصُنع حقل خصم مقابل يبدّل % / ¤ فوق `SalesDocumentLine`.

### قراراتا المالك
- **مربع «الأسعار تشمل ضريبة المبيعات»** مقفل (`onChanged: null`)؛ يعرض إعداد النظام للعرض الجديد، ويعرض اللقطة المحفوظة للعرض القائم، ويحفظها لقطة. اختباراته: يعرض المفعَّل، ويعرض المعطَّل، ولا يتغير بالنقر، ويحفظ لقطة النظام عند الإنشاء، ويحفظ لقطة قديمة رغم تغيّر الإعداد.
- **«نوع الطلب»** يُعرض «مباشر» أو «من عرض سعر» مشتقاً من الرابط، بلا عمود.

## 2) الاختبارات
- وحدة: `test/unit/sales_order_quotation_draft_test.dart`: 20 حالة (خصم قيمة/نسبة، ضريبة 0/14/16%، سطر معفى، كميات كسرية، شامل/غير شامل، الاشتقاق، التحقق، النسخ).
- widget: `test/widget/sales_order_form_picpos_test.dart` و`quotation_form_picpos_test.dart`: الحساب، مربع الضريبة، «مباشر/من عرض سعر»، حارس فقد البيانات، التحويل، النسخ، حاوية 1166 و824 بخط 1.0 و1.3 بلا فيض، RTL/LTR، واللقطات. العُدّة: `test/helpers/sales_doc_form_harness.dart`.
- **ملاحظة صدق:** كُتبت الشاشات والاختبارات في الجلسة نفسها، ولم يُسجَّل تشغيلٌ فاشل أولاً قبل وجود الكود (لم يتح قفل Flutter ذلك). النتائج الفعلية في تقرير التسليم.

## 3) اللقطات
`D:\qa\schema201_ui\sales_order\` و`D:\qa\schema201_ui\quotation\`: `empty_1366`، `lines_1366`، `lines_1024`، `lines_1366_x1.3`، و`convert_1366` (طلب بيع من عرض) / `converted_1366` (عرض بعد التحويل إلى طلب). تُكتب حين `SCHEMA201_UI_SNAPSHOTS=1`.

## 4) ما بقي (خارج هذه الموجة)
- **S6C.2/S6C.3:** تنفيذ المستودعين الفعليين (المجردين)، والربط بالتنقل والقوائم والصلاحيات، وتمرير المستخدم الحالي، وتخصيص الأرقام (`SO-`، `QUOT`)، وحساب `branch_id` من المستودع عند الحفظ، وقاعدة منع التحويل المكرر على مستوى القاعدة.
- **سعر الصرف:** لا حقل إدخال له في الواجهتين (العملة فقط)؛ تحمله المسودة وتتحقق منه (`> 0`)، ويملؤه المستودع عند الربط.
- **قائمة الأسعار** في الطلب: الاختيار محفوظ في المسودة، لكن الأسعار لا تُعاد حسابها عند تغييرها (لا بيانات أسعار لكل قائمة في `PicPosDocLookups` بعد).
- **الطباعة** (زر الطباعة في ص8) و«حفظ واعتماد ▾» المنسدل: لم يُنفَّذا؛ أُبقيت المعاينة داخل الشاشة.
- **عمود «الصورة»** في جدول ص8: غير منفَّذ (لا مصدر صور في النماذج النقية).
- **الماسح:** مُعاد استعمال `PicPosScanCapture` كما هو؛ لا اختبار widget خاص بالماسح في هذه الموجة (اختباره قائم للفاتورة).
- **مصدر الربط للنوع:** `converted_from_quotation_id` غير مضاف (F4)؛ لذا على المستودع اشتقاق `sourceQuotationId` من `quotations.converted_to_sales_order_id` عكسياً.

## 5) الأعمدة الفعلية التي تستهلكها كل واجهة (لإغلاق وثيقة المخطط)

### طلب البيع (`sales_orders`)
| العمود | الاستهلاك |
|---|---|
| `customer_id` | يُعرض ويُحرَّر (بحث نصي) |
| `warehouse_id` | يُحرَّر |
| `order_date`، `expected_date` | يُحرَّران |
| `notes` | يُحرَّر (ملاحظات الطلب) |
| `status`، `converted_to_invoice_id` | تُعرض (الحالة) وتتحكم بالتحرير وزر التحويل |
| `order_number` | يُعرض فقط |
| `rep_employee_id`، `payment_method`، `currency_id`، `price_list_id`، `delivery_address`، `delivery_terms`، `customer_ref` | تُحرَّر **(كلها مستعملة)** |
| `branch_id` | تحمله المسودة وتعرض **اسم الفرع** مشتقاً من المستودع؛ لا مُدخَل. الكتابة من المستودع |
| `user_id` | تحمله المسودة فقط؛ لا عرض ولا إدخال. يمرّره المستودع عند الحفظ |
| `exchange_rate` | تحمله المسودة وتتحقق منه فقط؛ **لا مُدخَل** (يُملأ عند الربط). مرشّح للحذف إن لم يُرد المالك سعراً محجوزاً في هذه الدورة |
| `subtotal`، `discount`، `tax`، `total` | **مشتقة** من `SalesDocumentTotals` (يكتبها المستودع من المسودة) |
| `cost_center_id` | لا تستهلكه الواجهة (قائم، لم يُمسّ) |

**أسطر `sales_order_items`:** `product_id`، `quantity`، `unit_price`، `discount` (الواجهة تحمل نسبة، والمبلغ = `discountAmount`)، `total`، `tax_rate`، `tax_amount`، **`unit_name`**، **`quantity_in_base`** (الجديدان مستعملان)، و`notes`/`delivered_quantity` لا تستهلكهما الواجهة.

### عرض السعر (`quotations`)
| العمود | الاستهلاك |
|---|---|
| `customer_id`، `warehouse_id`، `quotation_date`، `validity_date`، `currency_id`، `notes` | تُحرَّر |
| `prices_valid_until_expiry` | مربع قابل للتعديل **(مستعمل)** |
| `prices_include_tax` | مربع مقفل، لقطة **(مستعمل)** |
| `converted_to_sales_order_id` | يُقرأ لإظهار/منع «تحويل إلى طلب بيع» **(مستعمل)** |
| `status`، `converted_to_invoice_id` | تُعرض وتتحكم بالأزرار |
| `quotation_number` | يُعرض فقط |
| `branch_id`، `user_id`، `exchange_rate` | تحملها المسودة فقط؛ لا مُدخَل (نفس ملاحظات الطلب) |
| `subtotal`، `discount`، `tax`، `total` | مشتقة |

**أسطر `quotation_items`:** `product_id`، `quantity`، `unit_price`، `discount` (نسبة)، `total`، `tax_rate`، `tax_amount`، **`unit_name`**، **`quantity_in_base`**، `sort_order` (= ترتيب السطر)، و`note` لا تستهلكه الواجهة.

### خلاصة الحذف المرشّح من وثيقة 201
لا عمود مضاف في القسمين 3 و4 بلا مستهلك، **عدا** `exchange_rate` (الطلب والعرض) و`branch_id`/`user_id` فهي تُحمل ولا تُحرَّر من الواجهة؛ يقرّر المالك إبقاءها أو حذفها عند إغلاق الوثيقة.

## 6) نتائج التشغيل الفعلية (بالبوابة الرسمية un_full_gate.ps1)
- وحدة المسودات (20 حالة): picpos نجح، default نجح.
- widget طلب البيع (19) والعرض (20): picpos نجح، default نجح (بعد إصلاح فيض في PicPosPartyPhone حين ضاقت خانة العميل، وإصلاح نقر خارج الشاشة في اختبار المربعات).
- 	est/structural: picpos و default: 925 ناجحاً وفشل واحد، **ليس من هذا العمل**: picpos_permission_parity_test يشكو من الرمز pos_booking (عمل حذف الحجوزات الجاري عند العامل الآخر). شُغّل قبل آخر تعديلات التخطيط الصغيرة (لا تمس بنى المجلدات) ولم يُعَد.
- i18n_all_screens_english_sweep_test: picpos نجح، default نجح.
- dart analyze lib: الملاحظتان المعروفتان فقط (purchase_returns_picpos_logic، sales_returns_picpos_logic)؛ لا جديد.
- لم يُشغَّل: lutter analyze نفسه (استُعمل dart analyze)، ولا ماسح الباركود بـwidget، ولا اختبار على جهاز.
- عيب تجميلي معروف: الشريط السفلي لا يمتد بكامل العرض في اللقطات (يلتف بمحتواه) ويُصلح بـSizedBox(width: infinity).
