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
| `rep_employee_id` | يُحرَّر في العرض (قائمة المندوب، `q_rep`) ويُنقل إلى الطلب عند التحويل **(مستعمل — مطلوب في وثيقة المخطط §4 بقرار المالك 2026-11-23، int nullable بلا FK)** |
| `customer_ref` | يُحرَّر في العرض (`q_customer_ref`، ≤100) ويُنقل إلى الطلب **(مستعمل — مطلوب في §4، نص ≤100)** |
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

## 7) جلسات B1+B2+B3+B4 (ردّ الشركة الثاني، 2026-11-23)

> المرجع: `company_reply2_gap_analysis.md` (§1-ب/ج/هـ/و و2 و4 و5). نطاق نقي: لا Drift ولا جداول ولا ترحيل ولا مزامنة ولا API ولا `build_runner` ولا `pubspec`.

### ما نُفِّذ
- **B1:** `picposDocMoney` بفاصل الآلاف (`1,235.400`) مع `digits` للعرض بدقة العملة إن قلّت (س-6؛ الحساب ثلاث خانات دائماً)؛ عناوين «الخصم %» و«إجمالي الخصم» و«الإجمالي شامل الضريبة»؛ لاحقة نوع الخصم «%» / «مبلغ»؛ الخصم بمبلغ أكبر من السطر أو سالب **يُرفض برسالة** تحت الجدول وتعود القيمة السابقة؛ حالة الضريبة نصاً «الأسعار غير شاملة/شاملة للضريبة (16%) — من إعداد النظام» (المربع يبقى مقفلاً)؛ عُدّة اللقطات بـ`AppTheme.lightTheme`؛ إزالة `Colors.red.shade700`.
- **B2:** رسائل تحت العميل والمخزن وطريقة الدفع (الطلب) و«صالح حتى» وتحت بطاقة الأصناف (`picpos_doc_note_*`)؛ نجمة العميل؛ زر الاعتماد معطَّل مع ملخص **كل** الأسباب (`picpos_doc_blockers`) نصاً وأيقونة؛ `firstDate` = تاريخ العرض (مع ضبط `initialDate`)؛ طريقة الدفع شرط اعتماد لا مسودة (`validate({approve})` و`issuesFor`)؛ نصوص خطأ مترجمة بدل `'$e'`.
- **B3:** «رقم طلب البيع»؛ `sourceQuotationNumber` وشريط تدفق (عرض ← طلب ← فاتورة) **فقط حين يوجد مصدر**؛ رقم الطلب/الفاتورة الناتج في العرض والطلب قابل للنقر عبر `onOpen*`؛ أزرار حسب الحالة؛ التحويل من «معتمد» فقط وزر «اعتماد وتحويل» لمن يملك الصلاحيتين (س-3)؛ حوار سبب الإلغاء وتمريره للمنفذ (`cancel(draft, reason)`؛ يُسجَّل في `activity_logs` لا في أعمدة، س-1)؛ `QuotationStatus.cancelled`؛ الملغى/المحوَّل قراءة فقط مع لافتة السبب؛ النقر المزدوج على «تحويل» ⇒ نداء واحد (حارس `_busy`)؛ معاملات `canApprove/canConvert/canCancel/canEdit` (واجهة فقط، س-7: بلا صلاحية ⇒ الزر غير موجود؛ الأكواد `sales_orders_approve` و`quotes_manage` و`sales_orders_delete` تُضاف لاحقاً من عامل المخطط)؛ نص الحجز عند الاعتماد في الطلب (س-5).
- **B4:** قفل المخزن بعد أول سطر مع «تغيير المخزن» بتأكيد يمسح الأسطر؛ F2 للبحث وF9 للإجراء الرئيسي (أو عرض الأسباب)؛ التركيز إلى الكمية بعد الإضافة (تظليل الرقم)؛ Enter: كمية ← سعر ← خصم ← البحث؛ عنوان الجدول ثابت وأسطره تتمرّر داخل البطاقة (ارتفاع ≤ نصف الشاشة)؛ `Scrollbar` أفقي ظاهر؛ حدّ جدول الأسطر 744 (بدل 796) فلا يُقصّ الحذف عند 824×1.0؛ المجاميع ثابتة؛ حقلا المندوب ومرجع العميل في العرض (`QuotationDraft.repEmployeeId/customerRef`).
- **استخراج الحجم:** `sales_order_form_cards.dart` و`quotation_form_cards.dart` (`part of`)، و`picpos_doc_header/flow_strip/blockers/dialogs/num_field.dart`. أكبر ملف lib في المجلدين الآن 20.4KB (<30KB).
- **المنفذان المجرَّدان:** أُضيف `cancel(draft, reason)` و`invoiceNumberOf` (الطلب)، و`cancel` و`salesOrderNumberOf` و`invoiceNumberOf` (العرض). لا منفِّذ حقيقياً لهما اليوم (الربط في S6C).

### الاختبارات (بالبوابة الرسمية، تحت العلامتين)
- جديدة: `test/unit/sales_doc_b_domain_test.dart` (13)، `test/widget/sales_doc_b1_format_test.dart` (11)، `sales_order_form_b2_b4_test.dart` (21)، `quotation_form_b2_b4_test.dart` (16)؛ وحُدِّثت الموجودة (`sales_order_quotation_draft_test` 20، `sales_order_form_picpos_test` 23، `quotation_form_picpos_test` 24) لتوقعات فاصل الآلاف و«التحويل من معتمد» و«الأزرار حسب الحالة».
- **picpos و default:** كل الملفات أعلاه نجحت؛ `i18n_all_screens_english_sweep_test` نجح (1)؛ `test/structural` 939 ناجحاً؛ `flutter analyze lib`: الملاحظتان المعروفتان فقط (`purchase_returns_picpos_logic` و`sales_returns_picpos_logic`).
- **صدق الفشل-أولاً:** كُتب `sales_doc_b1_format_test` قبل الكود وفشل 7 من 11 (فاصل الآلاف، العناوين، رفض الخصم الصامت)؛ سجلّه `D:\qa\logs\full_gate_picpos_20261123_133907.log`. أما `sales_doc_b_domain_test` فكُتب بعد كتابة الحقول الجديدة ولم يُشغَّل فاشلاً (يعتمد على واجهة غير موجودة فكان سيفشل تجميعاً)، واختبارات B2–B4 للواجهتين كُتبت بعد الكود **ولم يُثبَت فشلها أولاً**.

### مراجعة اللقطات بالعين (`D:\qa\schema201_ui\sales_order\` و`quotation\`، كلها بـ`AppTheme.lightTheme`)
فُتحت بـ`read_image` ورُوجعت: طلب البيع `b_empty_1366` و`b_lines_1366` و`b_lines_1024` و`b_lines_824` و`b_lines_824_x1.5` و`b_lines_1366_x1.5` و`b_lines_1366_ltr` و`b_derived_1366` و`b_converted_1366` و`b_cancelled_1366` و`b_100_lines_1366` و`b_cancel_dialog_1366`؛ وعرض السعر `b_empty_1366` و`b_lines_1366` و`b_lines_1024` و`b_lines_824` و`b_lines_824_x1.5` و`b_lines_1366_x1.5` و`b_lines_1366_ltr` و`b_approved_1366` و`b_converted_1366` و`b_cancelled_1366` و`b_bad_validity_1366`.
- **سليم:** الهوية الزرقاء الرسمية؛ فاصل الآلاف؛ رسائل تحت الحقول وملخص الأسباب نصاً مع أيقونة؛ الزر الرئيسي واحد؛ الشريط ثابت بأسفل الصفحة؛ شريط التدفق بأسهم تتبع الاتجاه؛ لافتة الإلغاء بسببها؛ الحقول معطَّلة في الملغى/المحوَّل؛ LTR سليم؛ الحوار يظهر بلقطة الجذر.
- **عند 824×1.0:** أيقونة الحذف ظاهرة كاملة (كانت مقصوصة قبل خفض الحدّ إلى 744).
- **عند 824×1.5:** الجدول يتمرّر أفقياً بمؤشر ظاهر، وعمودا الخصم والإجمالي خارج العرض حتى التمرير؛ هذا بالتصميم لكنه يعتمد على المستخدم لاكتشاف المؤشر.
- **100 بند:** العنوان ثابت والأسطر تتمرّر داخل البطاقة؛ مقبض التمرير العمودي لم يظهر بوضوح في اللقطة (تحقّق منه الاختبار برمجياً: العنوان في مكانه نفسه بعد التمرير).
- **لم تُفتح:** `b_lines_1366_x1.25` في الطلب والعرض، واللقطات القديمة الأسماء (`empty_1366` و`lines_*` و`convert_1366` و`converted_1366`) التي يولّدها الاختباران القديمان بالثيمة الجديدة.
- **ملاحظات خارج نطاقي:** نص تلميح خانة العميل (`PicPosPartySearchField`) يظهر أحمر في الحالة الفارغة (مكوّن مشترك مع الفاتورة)؛ ورمز `%` في «(16%)» يُعرَض بصرياً «(%16)» بسبب اتجاه RTL (سلوك bidi قياسي).

### ما لم يتحقق / ما بقي
- الأكواد `sales_orders_approve` وغيرها غير مضافة لبيانات الصلاحيات (عامل المخطط)؛ الواجهة معاملات فقط.
- لا منفِّذ حقيقياً للمنفذين المجرَّدين (إلغاء بسبب في `activity_logs`، أرقام المستندات الناتجة)؛ الربط في S6C.
- لا اختبار على جهاز، ولا حلقة تركيز مرئية/تباين مفحوصة، ولا اختبار 1.25 آلي (اللقطة فقط بلا assert).
- تسلسل Enter يتجاوز حقل الضريبة لأنه غير قابل للتحرير؛ وأسهم الأعلى/الأسفل بين الأسطر غير منفَّذة (ليست ضمن B1–B4).
- مفتاح `en.json`: «لا يمكن الاعتماد بعد:» وغيره أُضيفت في آخر الملف؛ قد يكرّره عامل إذن التسليم (تحقق من تكرار المفاتيح عند الدمج).
