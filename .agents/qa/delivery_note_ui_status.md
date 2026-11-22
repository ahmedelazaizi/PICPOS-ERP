# حالة واجهة سند التسليم (S6A.1) — الموجة P0

> **النطاق:** واجهةُ مسودّة سند (إذن) التسليم للمندوبين + حسابُها النقيّ. **بلا Drift ولا جداول ولا ترحيل ولا مزامنة ولا API** (لا `build_runner`). غيرُ مربوطةٍ بالتنقّل ولا بأي مسار حفظ — الربطُ في S6C.
> **القرارات الملزمة:** تحت «إدارة المندوبين» فقط، سطحُ المكتب فقط، لا أثرَ مخزنيّاً ولا ماليّاً بعد الحفظ والاعتماد، لا مسلَّمَ أكبرَ من المتبقي، ومنعُ تعديل/إلغاء الفاتورة ما دام عليها سندٌ غيرُ ملغى (S6C.1 — **لم يُنفَّذ هنا**، لكنّ النموذجَ يدعمه: انظر «تصميمٌ يدعم S6C.1»).

## 1) ما نُفِّذ

| الملف | الدور |
|---|---|
| `lib/domain/models/delivery_note_draft.dart` | نماذجُ نقيّة: `DeliveryNoteDraft` و`DeliveryNoteLine` و`DeliveryPrepStatus` (`preparing/ready/delivered`) و`DeliveryNoteStatus` و`DeliveryInvoiceInfo`/`DeliveryInvoiceLineInfo`/`DeliveryPriorEntry`؛ ودوالُّ المطلوب والمسلَّم سابقاً والمتبقي والتحقق وتخصيصُ المرتجع |
| `lib/domain/repositories/delivery_note_port.dart` | `abstract class DeliveryNotePort` — **ستُّ طرائق لا غير** (`searchInvoices` · `loadInvoice` · `peekNoteNumber` · `saveDraft` · `saveAndApprove` · `previewPrint`) + `DeliveryNoteRejected`. لا طريقةَ لمخزنٍ ولا قيد |
| `lib/presentation/delivery_notes_picpos/delivery_note_form.dart` (+ `_header` `_lines` `_bar` أجزاء، و`_format`، و`_invoice_search`) | الواجهة: ترويسة، شريطُ بيانات الفاتورة وأذونُها السابقة، جدولُ الأسطر، مبدّلُ «تسليم كل المتبقي»، الشريطُ السفليّ (حفظ واعتماد F9 · حفظ مسودة · طباعة معاينة · رجوع) |
| `test/unit/delivery_note_draft_test.dart` | وحدة: كسور، مرتجعٌ جزئيّ، عدّةُ أذون، الملغى/المسودّة/المحذوف لا يُحسب، تجاوزُ المتبقي |
| `test/widget/delivery_note_form_test.dart` | widget: الحساب، التلوين، منعُ التجاوز، عدمُ أثرٍ مخزنيّ، 1366/1166/1024/824 × خطّ 1.0/1.3، RTL/LTR، حارسُ فقد البيانات |
| `test/widget/delivery_note_form_screenshots_test.dart` + `test/helpers/delivery_note_harness.dart` | لقطاتُ PNG (تُنتَج بـ`DELIVERY_NOTE_SNAPSHOTS=1`) إلى `D:\qa\schema201_ui\delivery_note\` |
| `assets/i18n/en.json` | 34 مفتاحاً ملحقةً في آخر الملف (لم يُعدَّل ما قبلها) |

### إعادة الاستعمال من فاتورة PicPos المضغوطة
- **حرفياً (استيراد):** `picpos_invoice_density.dart` (الكثافةُ ٣٦/٤٤ ومقياسُ الارتفاع ونقطةُ تحوّل الترويسة `picPosHeaderIsThreeColumns`)، و`picpos_invoice_scan_capture.dart` (التقاطُ الماسح)، و`DirtyScreensRegistry` (حارسُ الشاشة المتّسخة، بـ`screenIndex: null`).
- **بالنمط لا بالنسخ:** الشريطُ السفليّ والترويسةُ والجدولُ في `invoice_form_picpos` أجزاءٌ خاصّةٌ (`part of` تقرأ حالةَ نموذج الفاتورة) فلا تُستورد؛ بُنيت نظيراتُها الصغيرةُ بنفس الرموز (الارتفاعات والخطوط والزوايا ٩/١٢ والظلّ والاختصارات F2/F9/Esc).

## 2) القواعد المنفَّذة (نقيّةً)
- **المطلوب** = كمية السطر − المرتجع المخصَّص للسطر (المرتجعُ بالصنف وبالوحدة الأساسية، يُوزَّع على أسطر الصنف بترتيب `sort_order` ثمّ يُقسم على `quantity_in_base`).
- **المسلَّم سابقاً** = Σ المسلَّم في الأذون `approved` غير المحذوفة (المسودّةُ والملغى لا يُحسبان).
- **المتبقي** = max(0، المطلوب − المسلَّم سابقاً)؛ سالبٌ (مرتجعٌ بعد تسليم) ⇒ تنبيهٌ أحمر **ولا يمنع** الحفظ.
- **اللون:** 0 أخضر · موجب برتقالي · سالب أحمر.
- **التحقق:** المسلَّم الآن ≥ 0 وعددٌ حقيقيّ وَ≤ المتبقي (بإهمال ضجيج الفاصلة العائمة 1e-9)؛ المخالفُ يُعطّل **الحفظَ والاعتماد معاً** ولا يدخل المجموع.
- **الاعتماد** يشترط: فاتورةً غيرَ ملغاة ولا مرتجع، ومسلَّماً موجباً في سطرٍ واحدٍ على الأقلّ. **المسودّة** تشترط الفاتورةَ وسلامةَ الكمّيات فقط. بلا فاتورة: إطارٌ أحمر ونجمةٌ ويُعطَّل الحفظ (S6A.1 في الخارطة).
- حالةُ التجهيز قائمةٌ ثابتةٌ: قيد التجهيز / جاهز للتسليم / سُلِّم.

## 3) تصميمٌ يدعم S6C.1 (لم يُنفَّذ الآن)
- `DeliveryInvoiceInfo` يحمل `voided` و`isReturn` ⇒ الواجهةُ ترفض أصلاً (والخادمُ يعيد الفحصَ عند الاعتماد).
- `DeliveryPriorEntry.counts` (معتمدٌ وغيرُ محذوف) هو **نفسُ** ما سيحرسه منعُ تعديل/إلغاء الفاتورة: «سندٌ `status IN ('draft','approved')` غيرُ محذوف».
- `deliveryPreviouslyDelivered(..., excludeNoteId:)` لإعادة حساب إذنٍ قيد الاعتماد داخل معاملة الخادم دون عدّ نفسه.
- **لم يُلمَس** `sales_invoice_edit_dao.dart` ولا دالةُ الإلغاء.

## 4) ما بقي (خارج هذه المهمة)
- الربط بالتنقّل تحت «إدارة المندوبين» وصلاحيات `delivery_notes_*` (S6C.5)، وتنفيذُ `DeliveryNotePort` فوق الجداول (S6C.1، مستودعٌ في `lib/data/repositories/delivery_notes_repository.dart`).
- قالبُ طباعة A4 الفعليّ (`previewPrint` الآن عقدٌ فقط) والمرفقات.
- منعُ تعديل/إلغاء الفاتورة ذات السند (S6C.1).
- لا «عرض الفاتورة» مربوطٌ (`onViewInvoice` اختياريّ).
- شاشةُ قائمة الأذون وتعديلُ إذنٍ محفوظ وإلغاؤه (الشاشةُ للإنشاء فقط الآن).

## 5) أعمدةُ المخطط التي تستهلكها الواجهة (لإغلاق وثيقة المخطط)

### `delivery_notes`
| العمود | تستهلكه الواجهة؟ | ملاحظة |
|---|---|---|
| `id` · `note_number` | نعم (`DeliveryNoteSaveResult`، ورقمٌ مقفولٌ معروض) | الرقمُ للعرض من `peekNoteNumber` |
| `note_date` | نعم — «تاريخ التسليم» | |
| `invoice_id` | نعم — إلزاميّ | |
| `party_id` | عرضٌ فقط (من الفاتورة) | لا حقلَ إدخال |
| `warehouse_id` | عرضٌ فقط، مقفول | كما في spec |
| `rep_employee_id` | نعم — «المندوب» (الافتراضيّ ختمُ الفاتورة) | |
| `status` | نعم (مسودّة/معتمد عبر الطريقتين) | |
| `prep_status` | نعم — «حالة التجهيز» | |
| `notes` | نعم — «ملاحظات إذن التسليم» | |
| **`delivery_address` (غير مذكور في الوثيقة)** | **نعم — «عنوان التسليم»** | ⚠️ **حقلٌ تحتاجه الواجهةُ ولم تذكره الوثيقة**: `text` nullable على `delivery_notes`. البديلُ بلا عمود: دمجُه في `notes` (يُحذف الحقلُ من الواجهة). **قرارٌ للقائد/المالك قبل إغلاق المخطط.** |
| `branch_id` · `user_id` · `approved_at/by` · `cancelled_at/by` · `cancel_reason` · `created_at` | **لا** في هذه الشاشة | أعمدةٌ يحتاجها مسارُ الاعتماد/الإلغاء/النطاق (S6C.1) لا شاشةُ المسودّة؛ **لا يُنصَح بحذفها** رغم أنّ واجهة الإنشاء لا تقرؤها |

### `delivery_note_items`
| العمود | تستهلكه الواجهة؟ |
|---|---|
| `invoice_item_id` | نعم (مفتاحُ السطر) |
| `product_id` | نعم (يظهر الاسمُ والكودُ والباركود من `products`) |
| `unit_name` | نعم — «الوحدة» |
| `quantity_in_base` | نعم — لتخصيص المرتجع |
| `ordered_qty` | نعم — «الكمية المطلوبة» (لقطةٌ للعرض؛ تُعاد عند الاعتماد) |
| `delivered_qty` | نعم — «المسلَّم الآن» |
| `sort_order` | نعم — ترتيبُ الأسطر وتخصيصُ المرتجع |
| `note_id` · `id` | بنيويّان (ربطُ الأب) |

### قراءاتٌ من جداولَ قائمةٍ يحتاجها `DeliveryNotePort.loadInvoice` (بلا أعمدة جديدة)
- `sales_invoices`: رقمُ الفاتورة، التاريخ، الإجماليّ، `customer_id` (واسمُ العميل)، `warehouse_id` (واسمُ المخزن)، حالةُ الإلغاء، `sale_type`/`status='returned'`، وختمُ المندوب `rep_employee_id` (**عمودُ F1 الجديدُ في المخطط**).
- `sales_invoice_items`: `id`، `product_id`، الكميةُ، `unit_name`، `quantity_in_base`، `sort_order`.
- `products`: الاسمُ والكودُ والباركود.
- المرتجعُ بالصنف وبالوحدة الأساسية: `sales_return_cap_dao.dart:7-46` (قائم).
- المسلَّمُ سابقاً: `delivery_notes` + `delivery_note_items` للفاتورة نفسها.

## 6) نتائج التحقق

بالبوابة الرسمية 	ool\qa\run_full_gate.ps1:
- unit 	est/unit/delivery_note_draft_test.dart: **32 ناجحاً** تحت picpos وdefault.
- widget 	est/widget/delivery_note_form_test.dart: **32 ناجحاً** تحت picpos (على الكود النهائي) وdefault. (أول تشغيلٍ فشل فيه اختبارٌ واحد لخطأٍ في الاختبار نفسه — فحصُ الاستيراد كان يقرأ تعليقاً — فصُحّح.)
- لقطات 	est/widget/delivery_note_form_screenshots_test.dart (8/8) إلى D:\qa\schema201_ui\delivery_note\: **راجعتُ بالعين 01 و02 و03 و06 و07 من النسخة الأولى فقط**؛ أُعيد توليدُها بعدها بتصحيحاتٍ (خطّ القوائم المنسدلة، حدود الحقول، إخفاء شارة debug، تحميل خطّ Phosphor، رأس عمودٍ بسطرين) ولم أُراجع النسخة المعاد توليدُها بصرياً ولا تحقّقتُ أنّ خطّ الأيقونات حُمِّل فعلاً (قد تبقى مربّعات الأيقونات كما في لقطات الفاتورة).
- 	est/structural تحت picpos وdefault: **925 ناجحاً وفشلٌ واحد** في picpos_permission_parity_test.dart (pos_booking — يخصّ عاملَ حذف الحجوزات لا هذه المهمة؛ لم أمسّه).
- i18n_all_screens_english_sweep_test: ناجح تحت picpos؛ تحت default كان **قيد التشغيل عند كتابة هذا التقرير** ولم أرَ نتيجته.
- lutter analyze lib: ملاحظتان معروفتان فقط (purchase_returns_picpos_logic.dart:48 وsales_returns_picpos_logic.dart:84)، لا شيء من ملفاتي.
- لم أُنفّذ: أي تعديلٍ على Drift/pubspec/build_runner، ولا ile_size_ratchet (كلّ ملفاتي < 30KB ولم تُرفع قيمٌ).