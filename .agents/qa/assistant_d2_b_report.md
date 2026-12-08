# تقرير المساعد الذكي: الدفعة د-2، الحزمة B (البيع والشراء والأطراف والمخزون)

الشجرة: `D:\PICPOS-lanes\d2-b` (فرع `lane/d2-b`، من `43a0299b`). لا commit ولا push.

## 1. ما سُلِّم

- 49 بطاقة في `packages/picpos_assistant/cards/` بأسماء الخطة حرفياً (لم أضف أي بطاقة `b.`).
- `packages/picpos_assistant/eval/golden_b.jsonl`: 163 سؤالاً (155 إيجابياً بمعرّفات `GB-<slug>-<لهجة>`، و8 سلبية `GB-N01..N08`). لكل بطاقة سؤالان إلى أربعة (فصحى ومصرية، وأردنية/عراقية لمعظمها). كلها بدور `admin`.
- `assets/assistant/kb.json` و`kb_coverage.md` مُعاد توليدهما، وأُلحقت المعرّفات الـ49 باللقطة `test/structural/assistant_kb_ids.snapshot.txt` (حسب طلبك ستعيد توليدهما بعد الدمج).
- تعديل واحد في ملف اختبار قائم: `test/structural/assistant_kb_anchors_test.dart` السطر «at least five exist»: كان `inInclusiveRange(5, 8)` (يفترض ثماني بطاقات يدوية فقط) فصار `greaterThanOrEqualTo(5)`؛ بلا هذا التعديل يفشل الاختبار بمجرد إضافة أي بطاقة. **عند الدمج ستتعارض الحزم الثلاث على هذا السطر نفسه؛ يكفي إبقاء `greaterThanOrEqualTo(5)`.**
- لم أمسّ: `lib/**` ولا `server/**` ولا Drift ولا `pubspec.yaml` ولا البطاقات الثماني ولا `golden_questions.jsonl` ولا المحرك ولا المعجم.

## 2. بطاقاتي والأسئلة التي تجيبها

| id | النوع | Q |
|---|---|---|
| proc.create_sales_invoice | procedure | Q047 |
| concept.pos_vs_invoice | concept | Q048 |
| msg.credit_limit_exceeded | message | Q049، Q092 (جزئياً) |
| proc.credit_sale | procedure | Q050 |
| msg.discount_above_cap | message | Q051 |
| proc.edit_sales_invoice | **limit** | Q053 |
| proc.void_sales_invoice | **limit** | Q054 |
| proc.correct_payment_method | procedure | Q055 |
| msg.payment_exceeds_remaining | message | Q056 |
| proc.collect_on_invoice | procedure | Q057 |
| proc.quotation_to_invoice | procedure | Q058 |
| concept.sales_documents_cycle | concept | Q059، Q060، Q061 |
| proc.hold_order | procedure | Q062 |
| proc.offers_setup | procedure | Q063 |
| proc.price_lists | **limit** | Q064 |
| screen.today_sales | screen | Q067 |
| concept.service_charge | **limit** | Q070 |
| proc.sales_return | procedure | Q071 |
| msg.no_invoice_return_cap | message | Q072، Q073 |
| concept.return_vs_exchange | concept | Q074 |
| concept.return_approval | concept | Q075 |
| proc.purchase_return | procedure | Q076، Q077 (جزئياً) |
| msg.purchase_return_period_closed | message | Q078 |
| proc.customer_refund | procedure | Q079، Q080 (انظر 5) |
| proc.create_purchase_invoice | procedure | Q081 |
| proc.purchase_order | procedure | Q082، Q083 |
| msg.duplicate_supplier_invoice | message | Q084 |
| proc.landed_cost | procedure | Q085 |
| concept.cost_recalc | concept | Q086، Q110 |
| concept.purchase_amounts_hidden | concept | Q088 |
| proc.add_party | procedure | Q089 |
| screen.party_statement | screen | Q090 |
| proc.credit_limit_setup | procedure | Q091 |
| concept.ar_reconciliation | concept | Q093 |
| proc.opening_balances | procedure | Q094، Q113 |
| concept.loyalty | concept | Q096 |
| proc.add_product | procedure | Q097 |
| proc.import_products_excel | procedure | Q098 |
| msg.import_products_errors | message | Q099 |
| screen.stock_balances | screen | Q100 |
| proc.stock_count | procedure | Q101، Q102 |
| proc.stock_transfer | procedure | Q103 |
| concept.goods_in_transit | concept | Q104 |
| msg.transfer_self_approval | message | Q105 |
| concept.stock_vouchers | concept | Q106 |
| msg.insufficient_stock | message | Q107 |
| msg.stock_count_account_unlinked | message | Q108 |
| concept.zero_cost_policy | concept | Q012، Q109 |
| msg.warehouse_delete_blocked | message | Q111 |

كل جملة في `body` و`steps` لها مرساة (ملف + نص حرفي) فُحصت آلياً أثناء الكتابة ثم باختبار المراسي؛ وكل نص بين « » في البطاقات اليدوية هو مفتاح في `assets/i18n/en.json`. ما ليس نص واجهة مترجماً (رسائل الخادم والـDAO وعناوين صفوف غير مترجمة) كتبتُه بين “ ” لا « ». مسارات الشاشات مأخوذة من `auth_providers.dart` و`nav_layout_picpos_*` وكتالوج الشاشات. أسماء الصلاحيات في النص بالعربية؛ ورموزها في `requiresPermission` فقط للبطاقات الإجرائية، وتُركت فارغة في بطاقات الرسائل والمفاهيم كي لا تُحجب عمن يسأل «لماذا» وهو لا يملك الصلاحية.

## 3. تحتاج مراجعة محاسب/مدير قبل النشر

كلها `risk: high` ونصها وصف لما يفعله النظام لا نصيحة:

- `proc.edit_sales_invoice` و`proc.void_sales_invoice` (kind limit): الكود يمنع التعديل والإلغاء بعد الإصدار دائماً في الإنتاج (`InvoiceEditPolicy`)، وهذا يوافق قرار «ممنوع والتصحيح بمرتجع»؛ **أما القرار المعاكس (تعديل مباشر بتفويض) فلا أثر له في الكود، وإن اعتُمد لاحقاً فالبطاقتان تصبحان خاطئتين.** سؤال ز-1 ما زال مفتوحاً عند المالك.
- `proc.correct_payment_method`: شروط الصلاحية والسبب والقيد ومنع «آجل».
- `msg.credit_limit_exceeded`: سياسات المنع/التحذير/الإيقاف والتجاوز بسبب. **ملاحظة:** إلزامية السبب مفروضة في الواجهة فقط (الحارس نفسه لا يطلبه).
- `proc.sales_return`، `concept.return_approval`، `msg.purchase_return_period_closed`، `proc.customer_refund` (ما يخص المتاح للاسترداد وعدم التجاوز).
- `proc.landed_cost`، `concept.cost_recalc` (المتوسط المرجح وأثر تعديل فاتورة قديمة)، `concept.ar_reconciliation`، `proc.opening_balances` (القيد المقابل للأرباح المحتجزة)، `proc.stock_count` (قيود العجز والفائض).
- متوسطة الخطر وتستحق نظرة سريعة: `proc.create_sales_invoice`، `proc.credit_sale`، `msg.discount_above_cap`، `msg.no_invoice_return_cap`، `concept.return_vs_exchange`، `proc.stock_transfer`، `msg.insufficient_stock` (تذكر ثلاثة مواضع للسماح بالبيع بالسالب دون ذكر الافتراضي)، `concept.zero_cost_policy`، `proc.import_products_excel`.

## 4. ما لم أكتبه أو كتبتُه كحدّ، ولماذا

- **Q052** (صلاحية عند البيع بأقل من التكلفة)، **Q065** (الدفع بشيك/رصيد دائن في الكاشير)، **Q066** (عميل نقدي غير مسجل): لا دليل قاطعاً جُمع في هذه الجولة؛ لا بطاقة.
- **Q087** (مشتريات بعملة أجنبية): الشاشة موجودة (المشتريات الخارجية: «العملة» و«سعر الصرف») لكن لا اسم بطاقة لها في خطتي ولم أضف `proc.b_...`؛ توصية: بطاقة لاحقة.
- **Q112** (طلبات الصرف) و**Q114** (التصنيفات): `stockRequisitions` و`cycleCounting` مخفيتان من PicPos (`nav_picpos_retired.dart`)، ولا بطاقة مسمّاة؛ بطاقات الشاشات المولَّدة تكفي حالياً.
- **Q064 / Q070**: كتبتهما `kind: limit` («لا توجد شاشة لقوائم الأسعار»، «لا يوجد إعداد لرسوم الخدمة»). الدليل سلبي (بحث في `lib/` لم يجد شيئاً + صلاحية/مسار API فقط للأولى؛ تعليق في `table_bill_split_service.dart` للثانية)، فينبغي أن يؤكد المالك أن الميزتين غير مبنيتين فعلاً قبل النشر.
- **Q080**: سقف الاسترداد لكل مستخدم (`users.refund_limit`) عمود موجود بلا أي قراءة في الكود؛ لم أكتب عنه سطراً. المبني فعلاً: لا يتجاوز الاسترداد «المتاح للاسترداد» ولو بموافقة مدير.
- **Q013 / Q092**: الأولى للحزمة A؛ والثانية ذُكرت داخل `msg.credit_limit_exceeded` فقط.
- **أرقام افتراضية**: لم أكتب أرقاماً افتراضية للسقوف (خصم 15، ولاء 50، إلخ) حفاظاً على قاعدة «بلا أرقام».
- لم تُكتب خطوات «تحصيل دفعة على الفاتورة نفسها»: لا زر لها في الواجهة؛ التحصيل بسند قبض فقط.

## 5. ملاحظات على الكود/الواجهة (عيوب محتملة، لترقيمها عندك)

1. مركز المساعدة (`help_center_screen.dart:67`) يقول إن لوحة التحكم تعرض ملخص مبيعات اليوم، لكن لا بطاقة بهذا الاسم فيها (`dashboard_sales_today` مسجلة «غير مفعّلة» في `permission_enforcement_registry.dart`)؛ المكان الفعلي: «التقارير».
2. `users.refund_limit` بلا أي استعمال؛ و`return_approval_threshold` تُقرأ ولا شاشة تكتبها.
3. تحويل أمر الشراء (`convertPOToInvoice`) يستدعي إنشاء الفاتورة بلا `userId`، فيُرفض عند تجاوز حد المورد حتى لمن يملك `override_credit_limit` (بقايا DEFECT-029 في هذا المسار).
4. خيار نوع الطرف «عميل مورد» معروض في «إضافة طرف جديد» لكنه يُرفض عند الحفظ (`party_dao.dart`).
5. `QuotationFormPicpos` و`SalesOrderFormPicpos` غير موصولين في `lib/` (للاختبارات فقط)؛ وزر التحويل في شاشتي عروض الأسعار وطلبات البيع بلا فحص صلاحية، و`sales_orders_convert` لا يُفحص إلا في مسار HTTP.
6. اختصارا F4/F5 لتعليق/استرجاع الطلب في لوحة المساعدة (`help_panel_overlay.dart`) لا يطابقان خريطة مفاتيح PicPos (F4 = الدفع).
7. إشعار حذف أمر شراء غير مسودة: `_runAction` يعيد رمي الاستثناء بلا عرض (لا دليل أن الرسالة تصل المستخدم).
8. خيار `by_weight` لتوزيع التكاليف معروض مقفلاً؛ وشاشة التكاليف المحمّلة بلا زر «ورقة جديدة» (تُنشأ من فاتورة قائمة).
9. رسائل تظهر برمز إنجليزي (`PAYMENT_EXCEEDS_REMAINING`، `customer_required_for_credit`، `permission_denied:`)؛ وبعض رسائل الرفض نصوص خام غير مترجمة (غير موجودة في `en.json`).
10. الجرد: «الجرد الدوري» مخفي من PicPos؛ الجرد الفعلي من «التقارير» ← «تقارير المخزون» ← «تقرير الجرد».
11. استيراد الأصناف: يقرأ بالموضع لا بالعنوان، ويتخطى صفوفاً بلا رسالة (كود فارغ، بلا اسم، رصيد افتتاحي سابق)؛ ولا زر قالب (يُستعمل «تصدير»).

## 6. نتائج التقييم الذهبي

الأوامر: `dart run tool/gen_assistant_kb.dart` ثم `dart run packages/picpos_assistant/tool/eval_runner.dart` (عبر `flutter_serial.ps1`).

| | الأسئلة المحسوبة | top1 | top3 | outcome | negOK | wrong-high على السلبية |
|---|---|---|---|---|---|---|
| **قبل** (HEAD: `golden_questions.jsonl` وkb الأصلي) | 128 | 82.3% | 94.9% | 85.9% | 98.0% | 0 → PASS |
| **بعد** (+ `golden_b.jsonl` و49 بطاقة) | 291 | 90.6% | 95.3% | 90.0% | 94.7% | 1 → **FAIL** |

- **أسئلتي (163):** نجح 161. فشل `GB-create_sales_invoice-eg` («عايز أعمل فاتورة بيع إزاي؟») و`GB-create_sales_invoice-iq` («شلون أسوي فاتورة بيع؟»): تتصدر `proc.credit_sale` (درجة 10.15 مقابل 8.24) رغم تعزيز كلمات بطاقة الإنشاء وتقليل كلمات «بيع» في بطاقة الآجل. السلبية الثمانية كلها سليمة.
- **الإخفاق الذي يُفشل البوابة ليس من أسئلتي:** `G-X03-fu` («كيف أستورد الأصناف من Excel؟») سؤال سلبي في `golden_questions.jsonl` توقّع `unknown` لأنه لم تكن هناك بطاقة؛ وقد صارت هناك بطاقة صحيحة (`proc.import_products_excel`) فصار الجواب «عالي الثقة خطأ» بنظر المقياس. لا يمكن إصلاحه من جهتي دون تعطيل البطاقة أو تعديل الملف الذي نُهيت عن تعديله.
- أسئلة ذهبية قائمة تغيّر جوابها الأعلى إلى بطاقتي (والبطاقة الجديدة أصلح): `G-S37-*` (توقع `screen.stockTransfer`؛ كان فاشلاً أصلاً قبل عملي)، `G-S38-*` (كان فاشلاً)، `G-S40-*` (كان ناجحاً: صار `concept.stock_vouchers`)، `G-S12-*` (كان ناجحاً: صار `msg.stock_count_account_unlinked` لأن عنوانها «حساب… غير مربوط»)، `G-S49-*` (كان `unknown` أصلاً، وصار `proc.stock_transfer` بثقة عالية لأنها تلتقط «فرع»؛ **أسوأ من قبل، وستتولاه بطاقة الحزمة A `proc.add_branch_warehouse`**).
- **محاكاة التعديل الموصى به** (نسخة في `.tmp_b/sim` حُذفت، لا تغيير في الشجرة): بإضافة `|proc.stock_transfer` إلى `G-S37-*` و`|concept.goods_in_transit` إلى `G-S38-*` و`|concept.stock_vouchers` إلى `G-S40-*` و`|msg.stock_count_account_unlinked` إلى `G-S12-*`، وجعل `G-X03-fu` إيجابياً (`expect: proc.import_products_excel`، `missing: products_import`)، تصبح النتيجة: 291 سؤالاً، top1 95.7%، top3 97.9%، outcome 94.2%، negOK 96.4%، wrong-high على السلبية 0 → **PASS**.
- ما فشل قبل عملي ولم أغيّره: `G-S27-*` و`G-S29-*` و`G-N12-jo` و`G-X02`.

**مطلوب منك عند الدمج:** تعديل أسطر `golden_questions.jsonl` أعلاه (أو أي صيغة تعتمدها). بدونه يفشل `assistant_eval_gate_test` بسبب `G-X03-fu` وحده (وبعدها negOK = 94.7% < 95% بسبب `G-U02-eg` وجواب `G-X01-fu` اللذين ما زالا يلتقطان بطاقتي `proc.import_products_excel` و`concept.ar_reconciliation` بثقة 0.75 و0.78 دون عتبة «wrong-high»).

## 7. فجوات المحرك والمعجم التي لاحظتها (لم أصلح شيئاً)

- لا يفهم المحرك صيغة المضارع الأردنية بالباء ولا «بده»: «ليش المرتجع بده اعتماد؟» و«كيف بعمل جرد للمخزن؟» و«بعمل امر شراء وبحوله لفاتورة» رجعت `unknown` بثقة صفر رغم أن البطاقة هي الأولى؛ عالجتها بإضافة هذه الصيغ حرفياً إلى `keywords` (وهذا يضخّم الكلمات المفتاحية).
- سؤال مصري عادي («يعني إيه مبلغ التحصيل أكبر من الباقي على الفاتورة؟») صُنّف `out_of_scope` بثقة 0.10 رغم أن البطاقة الصحيحة الأولى: يبدو أن حارس البيانات («مبلغ/الفاتورة») يتدخل؛ عدّلت صياغة السؤال الذهبي فقط.
- «عايز»، «بدي»، «أسوي»، «بحوله» غير مغطاة في المعجم، فيتأثر الترتيب بتكرار «بيع» في الكلمات المفتاحية (TF) فتغلب بطاقة «البيع الآجل» بطاقة «إنشاء الفاتورة»؛ وطول البطاقة (الخطوات الطويلة) يعاقبها في BM25.
- بطاقات الرسائل بعنوان «حساب … غير مربوط» تغلب بطاقات الشاشات/الأغراض في أسئلة «كيف أربط الحساب» (لا ترجيح لنوع `procedure/screen` على `message` عند «كيف»).
- كلمة مفردة شائعة في كلمات بطاقة («فرع») تكفي لجعلها الأولى بثقة 1.0 على سؤال عن موضوع آخر (S49)؛ لا عتبة تعتمد على عدد المفاهيم المغطاة بالعنوان.
- بطاقات الصلاحيات (279) لم تزاحم بطاقاتي في أي سؤال «كيف» (المحرك يستبعدها لسؤال كيف/أين).

## 8. الأوامر ونتائجها

- `flutter pub get` (عبر `flutter_serial.ps1`): نجح (بعد انتظار ≈52 دقيقة على القفل).
- `dart run tool/gen_assistant_kb.dart`: كتب `kb.json` و`kb_coverage.md` بلا أخطاء (يُحمَّل بالمدقّق الصارم؛ 503 بطاقة).
- `dart run packages/picpos_assistant/tool/eval_runner.dart`: انظر 6 (FAIL بسبب `G-X03-fu` كما شرحت).
- `verify_delivery.ps1` بلا `-Fix`: `FAIL=0` (قلبتُ ملف الاختبار الذي عدّلته إلى LF يدوياً بعد أن حوّلته الأداة إلى CRLF؛ لم أشغّل `-Fix`).
- بوابات `assistant_kb_anchors_test` و`assistant_eval_gate_test` و`identity_scrub_guard_test`: انظر القسم 9.

## 9. نتيجة البوابات

`run_full_gate.ps1 -Target ...` (بعد نسخ `sqlite3.dll` للقراءة فقط إلى المسارين):

- `assistant_kb_anchors_test`: **نجح** (15 اختباراً، تشمل المراسي والتسميات بين « » وعدم وجود أسماء هوية وتطابق التوليد).
- `identity_scrub_guard_test`: **نجح**.
- `assistant_eval_gate_test`: **فشل** (اختبار واحد من 8): «negatives handled 94.7% < 95.0%» و«wrong high-confidence answers on negatives: 1 > 0»، والسبب `G-X03-fu` كما في القسم 6. يزول بتعديل أسطر `golden_questions.jsonl` الموصى به (محاكاة: PASS).

لم أشغّل: `-Target test/structural` كاملاً، ولا `dart test` داخل `packages/picpos_assistant`، ولا `dart analyze lib` / `dart analyze test`.

## 10. ما لم يتحقق

- لم أشغّل `-Target test/structural` كاملاً ولا `dart test` داخل الحزمة ولا `dart analyze lib/test` (ضاع قرابة ساعة في انتظار قفل flutter، وانتهى حدّ الساعتين).
- لم أتحقق من الافتراضي الفعلي لمفتاح البيع بالسالب في تثبيت جديد (`main.dart:661` يوحي بأنه `false`)، فلا تذكره البطاقة.
- لم أقرأ ملفات `D:\qa\replies_*` بنفسي؛ اعتمدتُ على الكود وعلى ما أعاده قراء القراءة فقط، وأي قرار مالك لا أثر له في الكود لم أكتب عنه.
- أسئلة الحزمة الذهبية كلها بدور `admin`؛ لم أختبر حجب الصلاحيات لبطاقاتي (`missing`)، وكل بطاقاتي ذات `requiresPermission` إجرائية فقط.
- لم أراجع فعلياً صياغة الأردنية/العراقية لدى مستخدمين حقيقيين.
