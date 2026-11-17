# مراجعة: «المستلَم والباقي» للبيع النقدي — عينٌ مالية/أمنية

- **النطاق:** التغييرات غير الملتزمة في `api_routes_m1_pos.dart`، `cash_tender_tag.dart`، `checkout_controller.dart`، `picpos_pos_checkout.dart`، `pos_cash_tendering_dialog.dart`، `printing_service.dart`، والاختبارات الثلاثة، و`.agents/qa/cash_tendered_change.md`.
- **المنهج:** قراءةٌ فقط (`git diff` / `git status` + تتبّع المسارات المجاورة). **لم يُشغَّل** flutter ولا أيّ اختبار ولا PG؛ كلّ حكمٍ أدناه مبنيٌّ على قراءة الكود، والأسطر بحسب شجرة العمل الحالية.
- **الخلاصة:** القيد ورصيد الخزنة وإغلاق الوردية تبقى على المبلغ المستحَق في كل المسارات المقروءة؛ لا يصل `tendered` إلى أيّ حقلٍ محاسبي. لكن **الوسم في `notes` قابلٌ للتزوير ويغلب القيمةَ التي يحسبها الخادم**، والإيصال قد يطبع رقمين متناقضين للباقي، وبعض حالات الحدود في الخادم تُنتج باقياً خاطئاً.

---

## ١. هل تبقى المحاسبة على المستحَق؟ (حكمٌ لكل مسار)

| المسار | ما يدخل القيد/الخزنة/الوردية | الحكم |
|---|---|---|
| نقد خالص — سطح المكتب | `processPayment`: `paid = cash = total` ([checkout_controller.dart:101-104](lib/presentation/pos/providers/checkout_controller.dart#L101-L104))، و`tendered` لا يدخل إلا `CashTenderTag` في `notes` (:139-141, :248-250). القيد من `cashPaid` ([accounting_autopost_cash_sale_dao.dart:170-208](lib/data/database/daos/accounting_autopost_cash_sale_dao.dart#L170-L208)). | ✅ ومغطّى في [pos_desk_cash_tender_test.dart](test/integration/pos_desk_cash_tender_test.dart) (الخزنة +200، `salesCash` = 200). |
| نقد خالص — الهاتف M1 | `tendered` يُتحقَّق منه ثم يُكتب وسماً فقط ([api_routes_m1_pos.dart:559-572](lib/services/api/routes/api_routes_m1_pos.dart#L559-L572))؛ لا يقرأ `postSale` المفتاحين `tendered`/`change`. | ✅ بشرط أن يرسل العميل `paid` مساوياً للمستحَق — انظر **م-٦** (لم أجد حارس `paid ≤ total` للنقد). |
| مختلط — M1 | المبالغ من `paymentParts` ومجموعها = `total` = `paid` (:426-431). | ✅ محاسبياً؛ لكن حساب الباقي قد يخطئ — **م-١**. |
| آجل | M1 يرفض `tendered` بـ422 (:500-504)؛ وسطح المكتب يضيف الوسم لـ`cash` وحده. | ✅ |
| بطاقة/تحويل/كليك | نفس الرفض على M1؛ ولا وسم على سطح المكتب. | ✅ |
| مرتجع | `!asReturn` (:248)؛ والمرتجع بلا فاتورة يمرّ بـ`processNoInvoiceReturnSettlement` الذي لا يمرّر وسماً، وحواره يستعمل `show()` القديم ([picpos_pos_no_invoice_return.dart:222](lib/presentation/pos_picpos/screens/picpos_pos_no_invoice_return.dart#L222)). | ✅ (مع ملاحظة **ب-٥**) |
| إلغاء/إبطال | يقرأ `paid`/`cashPaid` المخزَّنين، والوسم نصٌّ لا يقرؤه أيّ مسار محاسبي (بحثتُ عن `picpos_cash_tender` في `lib`: مستهلكه الوحيد الطباعة). | ✅ بالقراءة؛ لا يوجد اختبار إلغاءٍ لفاتورةٍ موسومة. |

---

## ٢. الملاحظات المصنّفة

### 🔴 حرجة

#### ح-١ — تزوير الوسم من نصٍّ يُدخله المستخدم أو يرسله طرف، وتغلب النسخةُ المزوّرة القيمةَ التي حسبها الخادم
- **الملفات:**
  - [cash_tender_tag.dart:41-49](lib/domain/printing/cash_tender_tag.dart#L41-L49): `parse` تأخذ **أوّل** مطابقة (`firstMatch`).
  - [cash_tender_tag.dart:52-61](lib/domain/printing/cash_tender_tag.dart#L52-L61): `strip` تحذف **كل** المطابقات.
  - [api_routes_m1_pos.dart:381-386](lib/services/api/routes/api_routes_m1_pos.dart#L381-L386): `...body` يمرّر `notes` من العميل كما هي في النقد الخالص والآجل.
  - [api_routes_m1_pos.dart:432](lib/services/api/routes/api_routes_m1_pos.dart#L432): في المختلط يكتب الخادم `notes` من `paymentParts[].reference`، وهو نصٌّ من العميل أيضاً.
  - [api_sales_post_support.dart:188-208](lib/services/api/api_sales_post_support.dart#L188-L208): يضع `adhocCustomerName`/`adhocCustomerPhone`/`adhocCustomerNote` **قبل** `notes`، أي قبل الوسم الأصلي.
  - [checkout_controller.dart:235-250](lib/presentation/pos/providers/checkout_controller.dart#L235-L250): على سطح المكتب يُلحَق الوسم بعد `orderNote` و`adhocNote` اللذين يكتبهما الكاشير.
- **الأثر:** إذا كتب الكاشير أو عميل الهاتف أو أيّ طرفٍ يملك جلسة جهاز النص `[[picpos_cash_tender:v1:500.000:300.000]]` في ملاحظة أو اسم عميل عابر أو مرجع دفع، فإن:
  1. `parse` تلتقط النسخة المزوّرة لأنها أسبق، حتى لو أرسل العميل `tendered` وحسب الخادم وسماً صحيحاً بعدها.
  2. `strip` تحذف الوسمين، فيطبع الإيصال الأوّل وإعادة الطباعة «المستلَم 500 / الباقي 300» مع أن الدفتر يقول 200.
  3. يُخفي الطابع الحراري الاحتياطي `paid−total` لأن `cashTender != null` ([printing_service.dart:581-585](lib/services/printing_service.dart#L581-L585)).
- **الخطورة:** لا أثر على الدفتر، لكن الإيصال مستندٌ مالي بيد الزبون. هذا يفتح باب التلاعب بالفكّة أمام الزبون أو اختلاق نزاع، وينقض نصّ العقد في الوثيقة («`change` لا يُوثَق به من العميل»): فالعميل يتحكّم فعلياً بالقيمة المطبوعة عبر قناةٍ جانبية. وحتى دون إرسال `tendered` يكفي النص المزوّر لطباعة «مستلَم/باقٍ» مختلَقين على فاتورة نقدية عادية.
- **الإصلاح المقترح (طبقتان):**
  1. **تعقيم المدخلات:** أضِف `CashTenderTag.scrub(String?)` تحذف أيّ شيءٍ يشبه الوسم، بنمطٍ أوسع وغير حسّاس لحالة الأحرف مثل `\[\[\s*picpos_cash_tender[^\]]*\]\]`، وتحذف أيضاً `[[picpos_cash_tender` غير المغلق. طبّقها:
     - في M1 على `notes` و`adhocCustomerName/Phone/Note` و`paymentParts[].reference` **قبل** أيّ تركيب.
     - وفي `processCheckout` على `orderNote` و`adhocNote` قبل `appendTo`.
  2. **تشديد القراءة:** لتكن `parse` = «وسمٌ واحدٌ بالضبط وفي **آخر** النص» (`…\]\]\s*$`)، وإلا `null`. وجود أكثر من وسم يعني عبثاً، فلا يُطبع شيء ويُسجَّل تحذير.
  - **الحلّ الجذري لاحقاً:** حقلٌ أو جدولٌ مستقل (`sale_cash_tenders(invoice_id, tendered, change)`) بدل الحمل داخل `notes`.
  - **الاختبار:** ملاحظةٌ فيها وسمٌ مزوّر + `tendered` حقيقي ⇒ الإيصال يطبع الحقيقي فقط، وبلا `tendered` ⇒ لا سطر مستلَم.

### 🟠 مهمة

#### م-١ — الخادم يحسب «المستحَق نقداً» خطأً في حالتين، فيظهر الباقي مساوياً لكامل المستلَم
- **الملف:** [api_routes_m1_pos.dart:559-560](lib/services/api/routes/api_routes_m1_pos.dart#L559-L560)
  ```dart
  final cashDue = finiteAmount(safe['cashAmount']) ??
      (method == 'cash' ? finiteAmount(safe['paid']) ?? 0 : 0);
  ```
- **الحالة (أ):** `paymentMethod:'cash'` مع `cashAmount: 0` صريح (تمرّ لأن :486-489 تشترط `cashAmount ≤ paid` فقط). هنا `cashDue = 0`، فيكون `change = tendered` كاملاً، بينما القيد يُدين النقدية بـ`paid` لأن `cashPaid == 0` ([accounting_autopost_cash_sale_dao.dart:200-208](lib/data/database/daos/accounting_autopost_cash_sale_dao.dart#L200-L208)). النتيجة: الإيصال يقول «الباقي 250» على بيعٍ قيمته 200.
- **الحالة (ب):** `mixed` بشقّين بطاقة + كليك بلا شقٍّ نقدي، و`cashAmount` = 0 إلزاماً (:428-429). يُقبل `tendered` (:502 تسمح بـ`mixed`)، و`cashDue = 0`، فيكون `change = tendered`.
- **الإصلاح:**
  - `cash` ⇒ `cashDue = paid`. إن أُرسل `cashAmount` ولم يساوِ `paid` (±0.005) فارفض بـ`invalid_cash_tender`.
  - `mixed` ⇒ اشترط وجود شقٍّ `cash` وأن يكون `cashAmount > 0`، وإلا 422.
  - أضف هاتين الحالتين إلى [m1_pos_sale_contract_test.dart](test/integration_devices/m1_pos_sale_contract_test.dart).

#### م-٢ — قالب الإيصال المخصّص يطبع «الباقي» مرتين برقمين متناقضين، أو لا يطبع المستلَم أصلاً
- **الملفات:**
  - [print_values.dart:379-380](lib/domain/printing/print_values.dart#L379-L380): `change = (paid − total).clamp(0)`. ولأن `paid` = المستحَق، فالنتيجة **0** دائماً لبيعٍ نقديٍّ موسوم.
  - [invoice_template_seeder_dao.dart:192](lib/data/database/daos/invoice_template_seeder_dao.dart#L192): العنصر `change` مربوطٌ بالمتغيّر `remaining`، أي `total−paid` المتبقي على الزبون، وهو معنىً آخر يحمل الاسمَ نفسه.
  - [invoice_designer_ui.dart:101](lib/presentation/screens/invoice_designer/invoice_designer_ui.dart#L101): لوحة المصمّم تعرض العنصر `change` باسم «الباقي».
  - [printing_service.dart:493-535](lib/services/printing_service.dart#L493-L535): مسار القالب يمرّر `paid` و`receiptNotes` فقط، ولا يمرّر المستلَم ولا الباقي.
- **الأثر:**
  - (أ) قالبٌ فيه عنصر «الباقي» وعنصر الملاحظات يطبع «الباقي 0.000» في قسم الإجماليات، و«المستلَم: 250.000 | الباقي: 50.000» في قسم الملاحظات، على الإيصال نفسه.
  - (ب) قالبٌ **بلا** عنصر `notes` لا يطبع المستلَم ولا الباقي على الإطلاق، والميزة تختفي بصمت.
  - (ج) كلمة «الباقي» تحمل معنيين: الفكّة والمتبقّي على الزبون.
- **الإصلاح:**
  - مرّر `tendered`/`change` من `CashTenderTag` إلى حمولة القالب.
  - اجعل متغيّر `change` = `tag.change` عند وجود الوسم، وأضف متغيّراً جديداً `tendered`.
  - صحّح ربط seeder من `'change' → 'remaining'` إلى `'change' → 'change'` (ترحيلٌ للقوالب المحفوظة).
  - إلى أن يتمّ ذلك: لا تطبع سطر الملاحظات حين يحتوي القالب عنصر `change`، أو وثّق التعارض في واجهة المصمّم.
  - «سقف الحجم» المذكور في الوثيقة ليس مبرّراً مالياً لطباعة رقمين متناقضين.

#### م-٣ — الوسم الخام مكشوفٌ في نماذج **تعديل** الفاتورة، فيصبح قديماً أو قابلاً للعبث
- **الملفات:**
  - [pos_edit_invoice_dialog.dart:77](lib/presentation/pos/widgets/pos_edit_invoice_dialog.dart#L77): `TextEditingController(text: widget.invoice.notes ?? '')`.
  - [sales_invoice_save_edit.dart:433](lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart#L433): `String notes = invoice.notes ?? ''`.
- **الأثر:**
  - (أ) يرى المستخدم `[[picpos_cash_tender:v1:…]]` نصّاً خاماً في حقلٍ قابلٍ للتحرير، ويستطيع تغيير الأرقام فتطبعها إعادة الطباعة كما عدّلها.
  - (ب) إذا عُدّل الإجمالي أو `paid` بقي الوسم القديم، فيطبع إيصال إعادة الطباعة باقياً لم يعد صحيحاً.
- **الإصلاح:**
  - اعرض `CashTenderTag.strip(notes)` في الحقل، واحتفظ بالوسم جانباً.
  - عند الحفظ: إن لم يتغيّر `paid` أعِد إلحاقه، وإلا أسقطه. بديلٌ أقوى: أسقطه عند أيّ تعديلٍ مالي.
  - وعقّم النص الجديد بـ`scrub` (ح-١).

#### م-٤ — الوسم يظهر خاماً في شاشاتٍ أخرى، و**كل** بيعٍ نقدي على سطح المكتب صار يحمل ملاحظة
- **السبب:** `picpos_pos_checkout.dart` يمرّر `tendered` دائماً لأن الحوار يعبّأ مسبقاً بالإجمالي ([pos_cash_tendering_dialog.dart:85-86](lib/presentation/pos/widgets/pos_cash_tendering_dialog.dart#L85-L86)). لذلك يُكتب الوسم حتى عند الدفع المطابق `…:0.000]]`.
- **أين يظهر:**
  - [sales_report_screen.dart:1097](lib/presentation/screens/reports/sales_report_screen.dart#L1097) و:1155: كتلة «ملاحظات» تظهر الآن لكل فاتورة نقدية ومعها النص الخام.
  - البحث في الملاحظات والتصدير يتأثّران كذلك.
  - استجابة M1 `receipt.paymentReferences = invoice.notes` ([api_routes_m1_pos.dart:605](lib/services/api/routes/api_routes_m1_pos.dart#L605)) تحمل الوسم الخام.
- **الإصلاح:**
  - طبّق `CashTenderTag.strip` في كل عرضٍ لـ`notes` في فواتير البيع، أو عبر getter موحّد.
  - وقرارٌ تجاري: لا تكتب الوسم حين `change == 0`، فالإيصال لا يحتاج «باقٍ صفر».

#### م-٥ — إعادة المحاولة (dedupe / idempotency) تُرجع مستلَماً وباقياً من **الطلب الجديد** لا من المخزَّن
- **الملفات:** [api_routes_m1_pos.dart:597-598](lib/services/api/routes/api_routes_m1_pos.dart#L597-L598) مع [api_sales_handler.dart:101-152](lib/services/api/api_sales_handler.dart#L101-L152).
- **الأثر:** عند تكرار `globalId` أو مفتاح idempotency يعيد `postSale` الفاتورة الموجودة، ثم يبني M1 حقلي `tendered`/`change` من جسم الطلب الحالي. إذا صحّح الكاشير المستلَم وأعاد المحاولة، يطبع الهاتف رقماً يخالف الوسم المحفوظ، أي يخالف ما يطبعه سطح المكتب عند إعادة الطباعة. وطلبٌ مكرّر بمستلَمٍ أقلّ يُرفض بـ422 مع أن الفاتورة محفوظة أصلاً.
- **الإصلاح:** بعد نجاح `postSale` اقرأ `CashTenderTag.parse(invoice.notes)` واجعله مصدر `receipt.tendered/change`. وقدّم فحص التكرار على فحص `cash_tender_below_due`، أو تجاهَل `tendered` حين يكون الردّ `duplicate:true`.

#### م-٦ — (قائمٌ قبل التغيير، والميزة ترفع احتماله) لا حارس `paid ≤ total` للبيع النقدي في M1
- **الملفات:** [api_routes_m1_pos.dart:480-495](lib/services/api/routes/api_routes_m1_pos.dart#L480-L495) و[api_sales_handler.dart:296](lib/services/api/api_sales_handler.dart#L296).
- **ما وجدته:** في المسار المقروء لم أجد رفضاً لـ`paid > total` حين `paymentMethod='cash'`. الطرق غير النقدية محروسة بتساوي المجموع في :426-431. **لم أتحقّق** مما إذا كان `createSalesInvoice` يقصّ القيمة.
- **الخطر:** عميل هاتفٍ يُدمج الميزة خطأً فيرسل `paid = tendered`، فيدخل المستلَم إلى القيد والخزنة والوردية، وهو بالضبط ما تَعِد الوثيقة بمنعه.
- **الإصلاح:** في M1 ارفض بيعاً غير مرتجع حين `paid > total + 0.005`، واكتب اختبار عقدٍ يرسل `paid: 250, total: 200` ويتوقّع 422.

### 🟡 بسيطة

- **ب-١ — التقريب بثلاث خانات:**
  - [api_routes_m1_pos.dart:567-568](lib/services/api/routes/api_routes_m1_pos.dart#L567-L568) يقرّب `tendered` و`change` كلّاً على حدة من القيمة غير المقرّبة، فقد يختلف `tendered_r − due` عن `change_r` بـ0.001 حين يرسل العميل أكثر من 3 خانات. والسماحية `+0.0005` (:564، وأيضاً [cash_tender_tag.dart:27-28](lib/domain/printing/cash_tender_tag.dart#L27-L28)) قد تُنتج `change = -0.001`، لأن Dart يقرّب ‎-0.5‎ إلى ‎-1، فيُكتب `…:-0.001]]` الذي لا يطابق النمط `\d+` في :16. حينها يُطبع الوسم خاماً ولا يُفسَّر.
  - **الإصلاح:** ارفض أكثر من 3 خانات (أو قرّب `tendered` أولاً)، واحسب `change = max(0, r3(r3(tendered) − due))`، أو اعمل بوحدات صحيحة (fils) كما في `FinancialUtils`.
- **ب-٢ — قيمٌ ضخمة بلا سقف:** لا حدّ أعلى للمستلَم، ومع ‎≥1e21‎ تُنتج `toStringAsFixed(3)` صيغةً أُسّية لا يطابقها النمط فيُطبع الوسم خاماً، وتمرّ قيمٌ سخيفة مثل `1e12`. **الإصلاح:** سقفٌ معقول (مثلاً `tendered ≤ due + 1000` أو `≤ 10×due + 100`) يُرفض بعده بـ`invalid_cash_tender`.
- **ب-٣ — منازل العملة ثابتة على 3:** [cash_tender_tag.dart:31-32](lib/domain/printing/cash_tender_tag.dart#L31-L32) و:68-72 تستعمل 3 منازل، بينما `AppConstants.decimalPlaces` يتبع العملة (EGP = 2، [app_constants.dart:40](lib/core/constants/app_constants.dart#L40)). يبقى الترميز المخزَّن على 3 لثبات الصيغة، لكن **سطر الإيصال** المقروء يجب أن يتبع منازل العملة.
- **ب-٤ — تكرار معرفة الصيغة:** [api_routes_m1_pos.dart:570](lib/services/api/routes/api_routes_m1_pos.dart#L570) يبني نصّ الوسم يدوياً بدل `CashTenderTag.forDue(...).encode()`/`appendTo`، مع أن الملفين في الحزمة نفسها `lib/`. تغييرٌ لاحق في الصيغة سيترك نسختين متباعدتين.
- **ب-٥ — حارس المرتجع:** [checkout_controller.dart:248](lib/presentation/pos/providers/checkout_controller.dart#L248) يفحص `!asReturn`، والأدقّ `!isReturnDoc` (المعرَّف في :256). لا يُصاب حالياً لأن سلال المرتجع تُوجَّه إلى مسارٍ آخر ([picpos_pos_checkout.dart:60-63](lib/presentation/pos_picpos/screens/picpos_pos_checkout.dart#L60-L63))، لكنه دفاعٌ رخيص.
- **ب-٦ — مفاتيح العميل تُمرَّر إلى `postSale`:** `safe` يحمل `tendered` و`change` (قيمة العميل 999 في الاختبار) إلى `_sales.postSale`. لا يقرؤهما حالياً أيّ كود (بحثتُ عن `['change']`/`['tendered']`). الإصلاح: `safe.remove('tendered'); safe.remove('change');` قبل التمرير، حتى لا تُوثَق قيمة العميل لو خزّنها مستهلكٌ لاحق أو سجلّ مزامنة.
- **ب-٧ — إعادة الطباعة على الهاتف:** [api_routes_m1_pos.dart:660-679](lib/services/api/routes/api_routes_m1_pos.dart#L660-L679) (`_m1PosInvoiceLookup`) لا يُرجع المستلَم ولا الباقي، فيختلف إيصال إعادة الطباعة على الهاتف عن سطح المكتب. الإصلاح: أضِف `tendered`/`change` من `CashTenderTag.parse(invoice.notes)`. ولا يوجد بعدُ عميلٌ في `mobile_pos/lib` يرسل `tendered` (بحثٌ دون نتيجة)، فالوثيقة تصف عقداً لم يُستهلك بعد.
- **ب-٨ — فجوات وظيفية بلا أثرٍ مالي:**
  - المختلط على سطح المكتب، والاستبدال، والمرتجع بلا فاتورة مع قبضٍ نقدي، كلها لا تكتب وسماً، مع أن حوار الفكّة يُعرض في الأخير.
  - ملاحظة الوثيقة «Other screens… display the tag» تحتاج إحالة إلى م-٣/م-٤.
- **ب-٩ — الاختبارات:**
  - [pos_desk_cash_tender_test.dart:101-107](test/integration/pos_desk_cash_tender_test.dart#L101-L107) يتحقّق بـ`isNot(250)` و`isNot(50)` لكل سطر قيد، وهو تأكيدٌ ضعيف بالنفي. الأقوى: مدين حساب النقدية = 200 بالضبط، والقيد متوازن، وعدد القيود = 1.
  - العقد في [m1_pos_sale_contract_test.dart](test/integration_devices/m1_pos_sale_contract_test.dart) يتحقّق من `paid`/`cashPaid` للفاتورة، لكن لا يتحقّق من الخزنة والوردية في مسار M1.
  - **حالاتٌ ناقصة:** حقن الوسم (ح-١)؛ `cashAmount:0` والمختلط بلا نقد (م-١)؛ إعادة المحاولة بمستلَمٍ مختلف (م-٥)؛ `paid > total` (م-٦)؛ حدّ `-0.001` (ب-١)؛ `printReceiptOnPrinter` يمرّر `change: 0` وملاحظاتٍ معقّمة؛ الحوار يُرجع `double` عبر `showTendered`؛ وإلغاء فاتورة موسومة.
- **ب-١٠ — `strip` تعيد تطبيع المسافات:** التقسيم على `' | '` ثم `trim()` على كل جزء يغيّر ملاحظة المستخدم إن احتوت ` | ` بمسافاتٍ غير قياسية، والحارس `\u0000` يُسقط أيّ `\u0000` أصلي. الأثر تجميليّ.

---

## ٣. أسئلة المهمّة — أجوبة مختصرة

- **القيد والخزنة والوردية على المستحَق فقط؟** نعم في كل المسارات المقروءة (الجدول §١)، مع تحفّظ م-٦ لعميل هاتفٍ يرسل `paid` خطأً.
- **حقن الوسم عبر `notes` أو `adhoc*` أو `reference`؟** ممكنٌ ويغلب القيمة الحقيقية: **ح-١**.
- **التقريب بثلاث خانات JOD؟** صحيحٌ في الحالات العادية، مع حوافّ ‎-0.001‎ والقيم الأُسّية وعدم الاتساق بين قيمتين مقرّبتين كلٌّ على حدة (ب-١، ب-٢)، ومنازل العملة ثابتة (ب-٣).
- **الفواتير القديمة؟** دون وسم تعيد `forReceipt` الملاحظات كما هي، ويبقى `change = paid−total` في الطابع الاحتياطي كما كان. لا تغيير.
- **التعارض مع الملاحظات الحرّة أو الظهور في شاشاتٍ أخرى؟** نعم: نماذج التعديل (م-٣)، والتقارير و`paymentReferences` (م-٤)، وتطبيع المسافات (ب-١٠).
- **ثغرة عنصر `change` في القالب المخصّص؟** قائمة وأسوأ مما توحي الوثيقة: رقمان متناقضان على الإيصال نفسه، وربط seeder يجعل `change` يشير إلى `remaining` (م-٢).

## ٤. ترتيب الإصلاح المقترح
1. ح-١: `scrub` + `parse` لوسمٍ وحيد في آخر النص، مع اختبارَي حقن (M1 وسطح المكتب).
2. م-١ وم-٦: تصحيح `cashDue` وحارس `paid ≤ total` في M1، مع اختبارات عقد.
3. م-٥ وب-٤ وب-٦: إيصال M1 من الوسم المخزَّن، واستعمال `CashTenderTag` في الخادم، وحذف مفاتيح العميل قبل التمرير.
4. م-٢: متغيّرا `tendered`/`change` في حمولة القالب، وتصحيح ربط seeder.
5. م-٣ وم-٤: إخفاء الوسم في العرض والتحرير، وقرار «لا وسم عند باقٍ صفر».

## ٥. حدود هذه المراجعة
- لم يُشغَّل أيّ اختبار ولا flutter ولا PG. فحكم «مغطّى» يعني أن الاختبار موجود ويؤكّد ذلك نصّاً، لا أنه مرّ.
- لم أقرأ `createSalesInvoice` كاملة للتحقّق من قصّ `paid > total` (م-٦)، ولا مسار الإلغاء أو الإبطال سطراً سطراً.
- شجرة العمل فيها تغييراتٌ أخرى غير ملتزمة لا علاقة لها بالميزة (`mobile_pos/*`، `packages/picpos_ui/*`، صور golden)، ولم تُراجَع.
