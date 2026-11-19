# تحليل طلبات الشركة: واجهات المبيعات والمشتريات والقائمة الجانبية وإلغاء الحجوزات (قراءة فقط)

> **المنهج:** لم يُعدَّل أي كود، ولم يُشغَّل flutter ولا PostgreSQL ولا الهاتف. المصدر: ملف PDF المرفق، ونصوص المالك الستة، وقراءة الشجرة الحالية (HEAD `2c7ca77b`، بتاريخ 19/11/2026).
> **وسوم الدليل:** «✔» سطر قرأته بنفسي. «قارئ» نقله قارئ مساعد ولم أفتحه بنفسي. «استنتاج» مشتق من القراءة ولم يُثبت بتشغيل.
> **تنبيه:** الشجرة فيها ملفات غير ملتزمة من جلسات أخرى (`git status`: 23 مدخلاً، كلها خارج الملفات المذكورة هنا). أرقام الأسطر قد تنزاح.
> **صور الـPDF:** صُيّرت الصفحات الثماني إلى `D:\qa\company_requests_pdf\page_01.png … page_08.png`، واستُخرجت الصور الأصلية الأربع المضمّنة بدقتها الكاملة (`embedded_xref61/63/65/66.png`). الـPDF نفسه لم يُعدَّل.

---

## أ) ملخص ملف PDF (ما قرأته حرفياً)

**بيانات الملف:** العنوان «PicPOS – ملاحظات تطوير قسم المبيعات والتصاميم المعتمدة». 8 صفحات: 4 صفحات نص (A4 طولي) و4 صفحات تصاميم (A4 عرضي). النص نص حقيقي وليس صوراً. الصور الأربع مضمّنة: ثلاث بدقة 1672×941 وواحدة 1413×1113. الغلاف يذكر: «07 ملاحظات أساسية · 04 شاشات معتمدة · 04 صور أصلية مرفقة»، و«نسخة تسليم للمبرمج · 1.0».

**نطاق العمل (الغلاف):** شاشة فاتورة المبيعات، وطلب البيع، وإذن التسليم، وعرض السعر، وأسماء عناصر قائمة المبيعات. صور المستخدم الأصلية هي المرجع التصميمي، مع تطبيق القيود الوظيفية المكتوبة.

### ص2 — الملاحظات الأساسية السبع («طلبات مباشرة من مالك النظام، وليست أفكاراً اختيارية»)

| # | الملاحظة | النص المختصر |
|---|---|---|
| 01 | إعادة تسمية «فواتير البيع» | تصبح «الاستعلام عن فواتير المبيعات» (شاشة بحث واستعلام عن الفواتير الموجودة) |
| 02 | «فاتورة مبيعات» خيار مستقل | عنصر جديد في قائمة المبيعات يفتح شاشة إنشاء فاتورة جديدة، ويبقى الاستعلام خياراً منفصلاً |
| 03 | تثبيت المستودع | يؤخذ المستودع المحدد للفرع، ولا يُسمح بتغييره داخل الفاتورة. يُعرض للقراءة فقط حتى لو ظهرت له أيقونة اختيار في صورة التصميم |
| 04 | تثبيت مركز الكلفة | يُحدَّد مركز الكلفة المرتبط بالفرع تلقائياً، ويكون غير قابل للتعديل عند إنشاء الفاتورة |
| 05 | إعادة تسمية «العروض» | تصبح «الخصومات والعروض» في القوائم وفي عنوان الشاشة |
| 06 | «الخصومات والعروض» بحجم كامل | تُفتح بمساحة عرض كاملة بدل نافذة صغيرة |
| 07 | «إذن التسليم» بلا أثر مخزني | مستند ضمن المبيعات مرتبط بفاتورة مبيعات. **لا يخصم المخزون ولا ينشئ أي حركة أو قيد مخزني**، ووظيفته توثيق التسليم فقط |

**الترتيب المقترح للقائمة:** فاتورة مبيعات (إنشاء) · الاستعلام عن فواتير المبيعات (استعلام) · إذن التسليم · الخصومات والعروض، مع بقاء خيارات المبيعات الحالية.

### ص3 — سلوك الشاشات

**فاتورة المبيعات:**
- **الحقول العلوية:** رقم الفاتورة (قيمة رقمية أو معرّف فعلي يولّده النظام، لا كلمة عامة)، ومرجع رقم طلب البيع، والعميل، والمندوب، والتاريخ، والفرع، وبقية ما يظهر في التصميم.
- **طريقة الدفع:** حقل اختيار مستقل في الجزء العلوي، لا تقسيم كبير في أسفل الشاشة.
- **رقم طلب البيع:** حقل مرجعي منفصل أعلى الفاتورة، لا يُخلط برقمها.
- **جدول الأصناف:** صفان فارغان جاهزان افتراضياً، مع إمكان إضافة صفوف، وأكبر مساحة ممكنة للأصناف.
- **الإجماليات:** شريط سفلي أفقي مضغوط فيه إجمالي الأصناف، والخصم، و**القيمة الفعلية لمجموع الضريبة**، والإجمالي النهائي.
- **حقول الاستدعاء:** العميل والصنف يُستدعيان بالبحث، **دون أسهم قائمة منسدلة على حقول البحث**. تبقى حقول الخيارات الفعلية قابلة للاختيار.
- **قيود الفرع:** المستودع ومركز الكلفة المرتبطان بالفرع للقراءة فقط.

**طلب البيع:** صورة «طلب بيع» هي المرجع (تفاصيل العميل، وشروط البيع، وبيانات الطلب، والأصناف). يظهر المندوب، وطريقة الدفع، وموعد التسليم، والفرع، والمستودع. ملخص قيم واضح في الأسفل، ومساحة كافية لجدول الأصناف.

**تنبيه للمبرمج:** الصور فيها بيانات وأرقام تجريبية. تُستبدل ببيانات النظام الفعلية، وتُحسب الأسعار والضرائب والإجماليات من منطق النظام.

### ص4 — إذن التسليم وعرض السعر ومعايير القبول

**إذن التسليم:**
- مسار من أربع خطوات: اختيار رقم الفاتورة (إجباري) ← استدعاء العميل وأصناف الفاتورة ← تحديد الكميات المسلَّمة ← حفظ الإذن دون حركة مخزون.
- حقل «رقم الفاتورة» إلزامي أعلى الشاشة، والنقر عليه يفتح البحث في فواتير المبيعات.
- يجلب العميل والأصناف والوحدات والكميات تلقائياً.
- الجدول يعرض الكمية المطلوبة والمسلَّمة والمتبقية، ويستفيد من الأذون السابقة في حساب المتبقي.
- **لا يخصم كميات المستودع ولا ينشئ صرفاً أو حركة مخزنية إطلاقاً**، واسم المستودع للعرض فقط.
- لا يُعتمد الإذن دون رقم فاتورة صحيح.

**عرض السعر:**
- التصميم المعتمد: العميل، والتاريخ، والصلاحية، والعملة، وجدول الأصناف.
- **ملخص العرض شريط أفقي أسفل الشاشة**، لا صندوق جانبي: إجمالي الأصناف، والخصم، وضريبة المبيعات، والإجمالي النهائي.
- واجهة بسيطة غير مزدحمة. أزرار مثل «نسخ العرض» و«تحويل إلى طلب بيع» «تُربط بوظائفها عند اعتمادها برمجياً».

**معايير التحقق قبل التسليم:**
- قائمة المبيعات: تظهر الأسماء الجديدة وخيار إنشاء فاتورة مستقل، وتُفتح «الخصومات والعروض» بالحجم الكامل.
- فاتورة المبيعات: يتعذّر تغيير المستودع ومركز الكلفة المرتبطين بالفرع.
- إذن التسليم: يستدعي الأصناف من رقم الفاتورة الإجباري، وتبقى أرصدة المخزون كما هي بعد الحفظ والاعتماد.
- التصاميم: بنية الشاشات تطابق الصور الأصلية مع مراعاة القيود الوظيفية.

### ص5–8 — التصاميم الأربعة (ما رأيته في الصور)

**ص5 فاتورة مبيعات** (`page_05.png`):
- **الترويسة:** شعار PicPos، وعنوان «فاتورة مبيعات»، وشارة «مسودة» برتقالية، وزر «توليد تلقائي».
- **صف الحقول الأول:** العميل* (حقل بحث بعدسة، ونصه «اختر العميل»)، ورقم الفاتورة `SI-000245`، ورقم طلب البيع `SO-000245`، والتاريخ والوقت، والفرع، والمخزن.
- **صف الحقول الثاني:** طريقة الدفع (نقدي)، والضريبة (شامل الضريبة)، ومركز التكلفة (بلد)، وحساب المبيعات (4121 – مبيعات محلية)، والمندوب (اختر المندوب).
- **شريط الأصناف:** زر «الأصناف»، وزر «+ إضافة صنف» أزرق، وبحث «بحث عن صنف (الاسم، الباركود، الكود)»، و«مسح باركود»، وأيقونات ملء الشاشة والإعدادات والمزيد.
- **جدول الأصناف:** الأعمدة # · الصنف (حقل «ابحث عن الصنف…» داخل كل صف) · الوحدة · الكمية (− / +) · سعر البيع · خصم % · ضريبة % · الإجمالي · حذف (أحمر). فيه صفان فارغان، ثم زر منقّط بعرض الجدول «إضافة صنف جديد».
- **الشريط السفلي:** «حفظ واعتماد F9» أزرق، و«حفظ مسودة»، و«طباعة (A4)»، والإجمالي النهائي «JOD 0.000» في صندوق مميز، وإجمالي الأصناف، وإجمالي الخصم، ومجموع الضريبة 16% بلون برتقالي، و«ملاحظات»، و«رجوع».

**ص6 طلب بيع** (الصورة 1413×1113):
- **القائمة الجانبية:** داكنة بعنوان «PicPOS · نظام المبيعات». بنودها: لوحة التحكم / المبيعات (فواتير المبيعات، طلبات البيع، أذونات التسليم، مرتجعات المبيعات) / المخزون والمستودعات / المحاسبة العامة / العملاء والموردون / التقارير والتحليلات / الإعدادات.
- **الترويسة والأزرار:** «طلب بيع جديد» مع شارة «مسودة»، وأزرار: معاينة، حفظ كمسودة، اعتماد طلب البيع.
- **بطاقة «بيانات العميل وشروط البيع»:** العميل* (بحث)، ومندوب المبيعات، وطريقة الدفع (أجل)، وعملة الطلب (دينار أردني JOD)، وسعر البيع (سعر الجملة)، وعنوان التسليم، ومرجع العميل (اختياري)، وشروط التسليم (تسليم من المستودع)، وملاحظات مختصرة.
- **بطاقة «بيانات الطلب»:** `SO-000245`، والتاريخ، ونوع الطلب (طلب بيع مباشر)، والحالة (مسودة)، والفرع، والمخزن، وموعد التسليم المتوقع «يمكن تحديثه قبل اعتماد الطلب».
- **الأصناف:** تبويبات الأصناف (3) / تفاصيل إضافية / المرفقات، وبحث، و«إضافة صنف»، و«استيراد أصناف»، و«إعداد الأعمدة». في الجدول رمز الصنف تحت اسمه. الأعمدة: الوحدة، والكمية ±، وسعر الوحدة، والخصم، والضريبة، والإجمالي.
- **شريط سفلي:** ملاحظات الطلب، وعدد الأصناف، والضريبة، والخصم بالأحمر، وإجمالي الأصناف، والإجمالي JOD 1,972.000 في صندوق أزرق فاتح.

**ص7 إذن تسليم** (`page_07.png`):
- **القائمة الجانبية تحت المبيعات:** فاتورة مبيعات · طلب بيع · إذن تسليم (محدد) · مرتجع مبيعات، ثم المشتريات، والمخزون، والعملاء والموردين، والمحاسبة، والتقارير.
- **الحقول:** رقم إذن التسليم `DO-0000874` (للقراءة)، والتاريخ، ورقم الفاتورة* بإطار أحمر مع عدسة بحث، والعميل، والمندوب، والمخزن.
- **شريط «بيانات الفاتورة»:** رقمها، وإجماليها، وتاريخها، وزر «عرض الفاتورة».
- **تبويبات:** الأصناف / ملاحظات. الأعمدة: الصنف بصورة مصغّرة ورمز، والوحدة، والكمية المطلوبة، والكمية المسلمة ±، والكمية المتبقية (0 بالأخضر، و>0 بالبرتقالي).
- **أسفل:** ملاحظات إذن التسليم، و«حالة التجهيز» (جاهز للتسليم بنقطة خضراء)، وأزرار: حفظ واعتماد، طباعة، معاينة، رجوع، و«حفظ مسودة» في الأعلى.

**ص8 عرض سعر** (`page_08.png`):
- **القائمة الجانبية:** المبيعات (فواتير المبيعات، طلبات البيع، أذون التسليم، عروض الأسعار، مرتجع مبيعات)، والمشتريات، والمخزون، والعملاء والموردين، والتقارير، والإعدادات.
- **الحقول:** العميل*، وتاريخ العرض، وصالح حتى، والعملة، ورقم عرض السعر `QT-0001586`.
- **الأصناف:** بصورة مصغّرة، والخصم قائمة نسب بجانب كل سطر.
- **شروط العرض (مربعات اختيار):** «الأسعار سارية حتى تاريخ الانتهاء» و«الأسعار تشمل ضريبة المبيعات (16%)». وتحتها الملاحظات.
- **ملخص أفقي:** الإجمالي، وضريبة المبيعات، والخصم، وإجمالي الأصناف.
- **الأزرار:** حفظ واعتماد (بقائمة منسدلة)، ومعاينة، وطباعة، ونسخ العرض، وتحويل إلى طلب بيع، ورجوع.

**الألوان والتخطيط (وصف بصري تقريبي، بلا قيم لونية مقيسة):**
- القائمة الجانبية كحلي داكن، والعنصر النشط أزرق ساطع.
- الخلفية رمادي مزرق فاتح، والبطاقات بيضاء بزوايا دائرية.
- الأزرار الرئيسية زرقاء، والمسودة برتقالية، والحذف والخصم أحمر، والمتبقي ملوّن.
- الاتجاه RTL، والعملة JOD بثلاث خانات.

### ملاحظات استنتجتها من الـPDF (استنتاج)
- **قائمة المبيعات متناقضة بين الصور:** ص7 فيها «فاتورة مبيعات / طلب بيع / إذن تسليم / مرتجع مبيعات»، وص8 فيها «فواتير المبيعات / طلبات البيع / أذون التسليم / عروض الأسعار / مرتجع مبيعات». المرجع هو نص ص2 لا الصور، وهذا يحتاج تأكيداً (سؤال هـ-12).
- **لا تظهر «الحجوزات» ولا «المناديب» في أي قائمة جانبية مرسومة.** هذا متسق مع الطلبين 5 و6، لكنه ليس نصاً صريحاً.
- **التصاميم تفترض حقولاً غير موجودة في المخطط الحالي:** المندوب على الفاتورة، ورقم طلب البيع على الفاتورة، والعملة وشروط التسليم وفئة السعر على طلب البيع، والعملة والشروط على عرض السعر، وجداول إذن التسليم كلها (التفصيل في ب-7).
- **«شامل الضريبة» في ترويسة الفاتورة** يوحي بوضع تسعير شامل للضريبة. لا يوجد هذا الوضع في نموذج فاتورة PicPos ✔ (بحث نصي عن `شامل|taxInclusive` في `invoice_form_picpos` = 0).

---

## ب) خريطة كل طلب إلى الكود الحالي

### ب-0 حقائق مشتركة
- **نموذج فاتورة واحد مشترك:** `PicPosInvoiceForm` يخدم المبيعات والمشتريات والمشتريات الخارجية. المبيعات تستدعيه ✔ [sales_invoice_dialogs.dart:657-669](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L657-L669>)، والمشتريات (قارئ) [purchases_picpos_crud.dart:268-295](<../../lib/presentation/purchases_picpos/screens/purchases_picpos_crud.dart#L268-L295>)، والاستيراد (قارئ) [import_purchases_picpos_screen.dart:986](<../../lib/presentation/import_purchases_picpos/screens/import_purchases_picpos_screen.dart#L986>). **استنتاج:** أي تعديل في الترويسة أو الشريط السفلي يسري على الثلاثة معاً، وهذا يغطي جزءاً كبيراً من الطلب 4 تلقائياً.
- **القائمة الجانبية قائمة مسطّحة واحدة** من `NavItemDef` لكل منها مفتاح `group` ✔ [auth_providers.dart:776-931](<../../lib/data/providers/auth_providers.dart#L776-L931>). ترتيب الرؤوس يُبنى من أول ظهور لكل مفتاح، لا من `kNavGroupDefs` ✔ [auth_providers.dart:638-670](<../../lib/data/providers/auth_providers.dart#L638-L670>). هذه القائمة مشتركة مع فرع الكود غير PicPos، فأي تغيير يجب أن يُحكم بـ`Brand.isPicPos` ✔ [auth_providers.dart:1008-1010](<../../lib/data/providers/auth_providers.dart#L1008-L1010>).
- **آلية «التقاعد» قائمة ومجرّبة:**
  - `kPicPosRetiredNavIndexes` يخفي المدخل ✔ [auth_providers.dart:1018-1022](<../../lib/data/providers/auth_providers.dart#L1018-L1022>).
  - `ScreenRegistry.picposRetired` يُسقط الشاشة من النطاق الذي يسبق الصلاحية ✔ [screen_registry.dart:420-449](<../../lib/core/navigation/screen_registry.dart#L420-L449>).
  - التعليق ينص على أن «الموضعين معاً أو لا شيء». هذا أساس المسار المقترح للطلب 6.
- **قيود المشروع** ✔ [session_handoff_prompt.md:25](<session_handoff_prompt.md#L25>):
  - لا تعديل على جداول Drift، ولا `build_runner`، ولا `pubspec`.
  - مصيدة حجم الملفات لا تُرفع أبداً، والكود الجديد في ملفات جديدة.
  - الواجهة لا تستورد `data/database`.
  - `tr()` ممنوعة في مهيّئات `final`.
  - ملحقات `en.json` تُكتب يدوياً.
- **حجم الملفات على القرص مقابل خط الأساس:**
  - `auth_providers.dart` = 81105 بايت = خط الأساس تماماً ✔.
  - `picpos_invoice_form.dart` = 58489 من 58947 ✔.
  - `picpos_invoice_money.dart` = 39682 من 39711 ✔.
  - **استنتاج:** لا هامش يُذكر في هذه الملفات، فكل منطق جديد يجب أن يوضع في ملفات جديدة. الاختبار يقيس الحجم بعد توحيد نهايات الأسطر، فالهامش الفعلي قد يكون أكبر قليلاً.
- **المخطط** `schemaVersion => 200` ✔ [database.dart:676](<../../lib/data/database/database.dart#L676>).

### ب-1 الطلب 1: بحث نصي بدل القوائم المنسدلة (العميل، الصنف، المورد)

| الموضع | الكيان | الحالي | الدليل |
|---|---|---|---|
| فاتورة PicPos (مبيعات ومشتريات): الترويسة | العميل/المورد | بطاقة بسهم `caretDown` تفتح حوار `_SearchPickerDialog` فيه حقل بحث. **شكلها منسدلة** وسلوكها بحث داخل حوار | ✔ [picpos_invoice_form.dart:985-1060](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L985-L1060>)، [:1180-1193](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L1180-L1193>)، [:1220-1290](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L1220-L1290>) |
| فاتورة PicPos: الأصناف | الصنف | بحث نصي فعلي `UnifiedProductSearchField` (الاسم أو الباركود) | قارئ [picpos_invoice_lines.dart:180-198](<../../lib/presentation/invoice_form_picpos/picpos_invoice_lines.dart#L180-L198>) |
| فاتورة PicPos: المخزن، مركز التكلفة، حساب المبيعات/المشتريات | خيارات | نفس الحوار، بسهم منسدل | ✔ [picpos_invoice_form.dart:857-937](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L857-L937>) |
| البيع السريع (POS PicPos) | العميل | بطاقة «عميل نقدي — اضغط للاختيار» تفتح `CustomerSelectorV2`، وهو بحث نصي بالاسم أو الهاتف | ✔ [picpos_payment_panel.dart:200-255](<../../lib/presentation/pos_picpos/widgets/picpos_payment_panel.dart#L200-L255>)، ✔ [pos_customer_selection_dialog.dart:31](<../../lib/presentation/pos/widgets/pos_customer_selection_dialog.dart#L31>)، ✔ [customer_selector_v2.dart:134](<../../lib/presentation/pos/widgets/customer_selector_v2.dart#L134>) |
| البيع السريع | الصنف | `PosProductSearchField` | قارئ [pos_product_selection_panel.dart:93](<../../lib/presentation/pos/widgets/pos_product_selection_panel.dart#L93>) |
| طلبات البيع | العميل | **قائمة منسدلة حقيقية** `DropdownMenuItem` لكل العملاء | ✔ [sales_orders_screen.dart:360-374](<../../lib/presentation/screens/sales_orders_screen.dart#L360-L374>) |
| تعديل فاتورة مبيعات (النموذج القديم) | العميل / المخزن، مركز التكلفة، الحساب، طريقة الدفع | `Autocomplete<Party>` / `DropdownButtonFormField` | قارئ [sales_invoice_save_edit.dart:517](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart#L517>)، :560، :579، :598، :826 |
| سند قبض/صرف PicPos | الطرف | `DropdownButtonFormField<int>` | قارئ [voucher_form_picpos.dart:624](<../../lib/presentation/treasury_picpos/screens/voucher_form_picpos.dart#L624>) |
| الاستبدال | العميل | `DropdownButtonFormField` | قارئ [exchange_screen.dart:646](<../../lib/presentation/exchange/exchange_screen.dart#L646>) |
| المناديب: المسارات والأهداف والمناديب | العميل/الصنف | `DropdownButtonFormField<int>` | قارئ [dm_routes_tab.dart:424](<../../lib/presentation/distribution_picpos/screens/dm_routes_tab.dart#L424>)، [dm_targets_tab.dart:242](<../../lib/presentation/distribution_picpos/screens/dm_targets_tab.dart#L242>)، [dm_reps_tab.dart:352](<../../lib/presentation/distribution_picpos/screens/dm_reps_tab.dart#L352>) |
| مرتجع المشتريات: فلاتر | المورد/الصنف | `DropdownButtonFormField<int?>` | قارئ [purchase_returns_picpos_screen.dart:343](<../../lib/presentation/purchase_returns_picpos/screens/purchase_returns_picpos_screen.dart#L343>)، :382 |
| أوامر الشراء | المورد/الصنف (المخزن منسدل) | `Autocomplete` | قارئ [purchase_orders_screen.dart:499](<../../lib/presentation/screens/purchase_orders_screen.dart#L499>)، :605 |

**مكوّنات بحث قائمة يمكن إعادة استعمالها:**
- `UnifiedProductSearchField` (قارئ) [unified_product_search_field.dart:29](<../../lib/presentation/widgets/unified_product_search_field.dart#L29>).
- `CustomerPickerField`: بحث مضمّن بالاسم أو الهاتف أو الكود، مع debounce، و«عميل جديد»، و«ضيف بلا تسجيل» (اسم وهاتف، `partyId = null`) ✔ [customer_picker_field.dart:36-60](<../../lib/presentation/shared_widgets/customer_picker/customer_picker_field.dart#L36-L60>).
  - ⚠️ هذا المنتقي **مبني لواجهات الحجز** («لكل واجهات الحجز: خدمات وطاولات»).
  - بطاقته تعرض حجوزات العميل ✔ [customer_picker_card.dart:37-38](<../../lib/presentation/shared_widgets/customer_picker/customer_picker_card.dart#L37-L38>).
  - **استنتاج:** يتشابك مع الطلب 6، ولا يصلح داخل `PicPosInvoiceForm` كما هو، لأن النموذج «نقي بلا مزوّدات» ✔ [picpos_party_credit_line.dart:4](<../../lib/presentation/invoice_form_picpos/picpos_party_credit_line.dart#L4>).
- لا توجد حزمة بحث أو قوائم منسدلة في `pubspec.yaml` (قارئ).

**الخلاصة (استنتاج):** البيع السريع والأصناف في الفاتورة يستعملان البحث النصي فعلاً. الفجوة الحقيقية في ثلاثة مواضع:
1. ترويسة فاتورة A4 للمبيعات والمشتريات: بحث داخل حوار بشكل منسدل.
2. طلبات البيع: منسدلة حقيقية.
3. شاشات ثانوية: السندات، والاستبدال، وتبويبات المناديب، وفلاتر المرتجع.

### ب-2 الطلب 2: العميل النقدي في فاتورة المبيعات
**الوضع الحالي:**
- **العميل النقدي طرف نظامي واحد مشترك** في `parties`، بالدور `cash_customer` والكود `CUST-CASH`. حسابه فرعي تحت 1121، ولا يُحذف (قارئ) [system_parties_schema.dart:3-55](<../../lib/data/database/system_parties_schema.dart#L3-L55>)، و`isCashCustomer` ✔ [system_parties_schema.dart:118](<../../lib/data/database/system_parties_schema.dart#L118>).
- **لا يُفتح حساب لكل مشترٍ نقدي.** الاسم والهاتف الحرّان يُخزَّنان على الفاتورة نفسها في `adhocCustomerName/Phone/Note` ✔ [sales_purchase_tables.dart:404-407](<../../lib/data/database/tables/sales_purchase_tables.dart#L404-L407>).
- **في فاتورة A4:** يظهر شريط «اسم العميل (اختياري)» و«الهاتف (اختياري)» وزر «حفظ كعميل دائم»، **فقط عند اختيار العميل النقدي طرفاً** ✔ [picpos_invoice_one_time_customer.dart:26-30](<../../lib/presentation/invoice_form_picpos/picpos_invoice_one_time_customer.dart#L26-L30>)، [:91-138](<../../lib/presentation/invoice_form_picpos/picpos_invoice_one_time_customer.dart#L91-L138>)، والتمرير إلى الحفظ ✔ [sales_invoice_dialogs.dart:656-668](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L656-L668>)، [:767-768](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L767-L768>).
- **في البيع السريع:** زر قلم صغير بجوار سطر العميل يفتح حواراً للاسم والهاتف ✔ [picpos_one_time_customer.dart:24-60](<../../lib/presentation/pos_picpos/widgets/picpos_one_time_customer.dart#L24-L60>)، ويظهر حسب الإعداد `showAdhocCustomerInPOSProvider` ✔ [picpos_payment_panel.dart:243-244](<../../lib/presentation/pos_picpos/widgets/picpos_payment_panel.dart#L243-L244>).
- **«السداد كاش» مفروض في الخادم لا في الواجهة.** `SaleCreditPartyGuard` يرفض أي باقٍ غير مسدَّد بلا عميل، أو مع العميل النقدي، أو مع اسم حرّ فقط ✔ [sale_credit_party_guard.dart:20-48](<../../lib/data/repositories/sale_credit_party_guard.dart#L20-L48>). الواجهة مع ذلك تعرض «آجل» للعميل النقدي، ولا يقع الرفض إلا عند الحفظ ✔ [picpos_invoice_money.dart:491-529](<../../lib/presentation/invoice_form_picpos/picpos_invoice_money.dart#L491-L529>).
- **الطباعة:** الاسم والهاتف الحرّان يحلّان محل اسم «عميل نقدي» (قارئ) [sales_repository_print_data.dart:132-143](<../../lib/data/repositories/sales_repository_print_data.dart#L132-L143>).
- **«حفظ كعميل دائم» ينشئ طرفاً حقيقياً** بحدّ ائتمان صفر وينقل الفاتورة إليه (قارئ) [sales_invoice_cash_customer.dart:26-69](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_cash_customer.dart#L26-L69>). هذا هو المسار الوحيد الذي يفتح حساباً، وهو اختياري.

**الفجوة مع نص الطلب (استنتاج):** الطلب يريد أن يكون المحفّز «اختيار فاتورة مبيعات نقدية»، أي طريقة الدفع. اليوم المحفّز هو اختيار الطرف «عميل نقدي»، وحقل الاسم شريط منفصل تحت الترويسة لا في خانة العميل نفسها.

### ب-3 الطلب 3: رقم موبايل العميل في فاتورة المبيعات
- **عمود هاتف واحد** `Parties.phone`، ولا يوجد عمود «موبايل» منفصل (قارئ) [sales_purchase_tables.dart:41](<../../lib/data/database/tables/sales_purchase_tables.dart#L41>).
- **الهاتف يُمرَّر** حقلاً وصفياً `meta: c.phone` ✔ [sales_invoice_dialogs.dart:682](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L682>).
- **ويُعرض فعلاً تحت اسم العميل في خانة الترويسة،** لكن:
  - بخط 11 رمادي بلا أيقونة ولا تسمية.
  - بنصيب `flex: 2` بعد مؤشر الائتمان `flex: 3`، ويُقصّ بـ`ellipsis` ✔ [picpos_party_credit_line.dart:33-64](<../../lib/presentation/invoice_form_picpos/picpos_party_credit_line.dart#L33-L64>).
  - ارتفاع الخانة ثابت 72 بكسل ✔ [picpos_invoice_form.dart:962](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L962>).
  - **استنتاج:** هذا يفسّر أن المالك لا يراه.
- **في المعاينة قبل الحفظ يُمرَّر الاسم فقط** دون الهاتف ✔ [sales_invoice_dialogs.dart:789-799](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L789-L799>).
- **بيانات الطباعة تحمل `customerPhone`** (قارئ) [sales_repository_print_data.dart:164-165](<../../lib/data/repositories/sales_repository_print_data.dart#L164-L165>). ظهوره في الورقة يتوقف على متغيرات القالب، ولم أتحقق من القوالب الجاهزة.
- **حوار تفاصيل الفاتورة وجدول الاستعلام:** لم أجد فيهما عرضاً لهاتف العميل. البحث في `sales_invoices_picpos` لم يُظهر إلا مسار واتساب ✔ [sales_invoice_actions.dart:43](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_actions.dart#L43>) ونموذج العميل الدائم.

### ب-4 الطلب 4: قائمة المشتريات وفاتورة المشتريات بنفس التصميم
- **المدخلات الجانبية الحالية:** «فواتير المشتريات» (9)، و«أوامر الشراء» (30)، و«مرتجع المشتريات» (45)، و«المشتريات الخارجية» (71) ✔ [auth_providers.dart:821-826](<../../lib/data/providers/auth_providers.dart#L821-L826>).
- **شاشة القائمة:** `PurchasesPicposScreen` (قارئ) [purchases_picpos_screen.dart:66-75](<../../lib/presentation/purchases_picpos/screens/purchases_picpos_screen.dart#L66-L75>). ملفات الجدول والفلاتر والإجماليات فيها نُسخت من شاشة المبيعات (قارئ :52-56).
- **ترويسة فاتورة المشتريات** هي نفس `_PicPosDocBar`. فيها «رقم فاتورة المورد» ✔ [picpos_invoice_form.dart:822-823](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L822-L823>)، و«حساب المشتريات» ✔ [:918-937](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L918-L937>)، وربط أمر الشراء (قارئ :709-727).
- **لا توجد شاشة «إذن استلام» مستقلة،** فقط حوار صندوق وارد المستودع (قارئ) [wh_receipts_inbox_dialog.dart:21](<../../lib/presentation/purchases_picpos/screens/wh_receipts_inbox_dialog.dart#L21>).
- **استنتاج:** ما يُطبَّق على ترويسة وشريط فاتورة المبيعات يسري على المشتريات بلا عمل إضافي يُذكر. أما «قائمة المشتريات» فتحتاج نظير بنود ص2 01/02 («فاتورة مشتريات» للإنشاء و«الاستعلام عن فواتير المشتريات»)، ونظير إذن التسليم إن أراده المالك («إذن استلام»).

### ب-5 الطلب 5: الأصول الثابتة والمندوبين كقائمتين منفصلتين في الشريط الجانبي
- **الأصول الثابتة** تحت رأس `accounts` «إدارة الحسابات»: «فئات الأصول» (65)، و«التوزيع والمواقع» (66)، و«الأصول الثابتة» (35) ✔ [auth_providers.dart:924-928](<../../lib/data/providers/auth_providers.dart#L924-L928>). الإهلاك والاستبعاد والبطاقة داخل الشاشة 35 لا مدخلات مستقلة (قارئ) [fixed_assets_picpos_screen.dart:1171](<../../lib/presentation/fixed_assets_picpos/screens/fixed_assets_picpos_screen.dart#L1171>)، :1484-1534. الصلاحيات `assets_view/manage/depreciation` (قارئ) [permission_codes.dart:829-835](<../../lib/core/permissions/permission_codes.dart#L829-L835>).
- **المندوبون:**
  - «إدارة المناديب والتوزيع» (78) تحت `sales` ✔ [auth_providers.dart:801](<../../lib/data/providers/auth_providers.dart#L801>)، وشاشتها بتبويبات المناديب والمسارات والأهداف والمناطق (قارئ) [rep_distribution_picpos_screen.dart:22](<../../lib/presentation/distribution_picpos/screens/rep_distribution_picpos_screen.dart#L22>).
  - «عمولات المندوبين» (86) تحت `hr` ✔ [auth_providers.dart:863](<../../lib/data/providers/auth_providers.dart#L863>).
  - «التوزيع» (24) تحت `relations` ✔ [:845](<../../lib/data/providers/auth_providers.dart#L845>)، ومستبدلة في PicPos ✔ [:1032](<../../lib/data/providers/auth_providers.dart#L1032>).
  - تقارير المندوبين في كتالوج التقارير (قارئ).
- **العرض:** أكورديون رؤوس، رأس واحد مفتوح في كل مرة (قارئ) [nav_widgets.dart:170-252](<../../lib/presentation/shell/nav_widgets.dart#L170-L252>). لا يوجد مبدّل وحدات أو «شريط جانبي ثانٍ» (قارئ). للويب شريطه الخاص (قارئ) [web_shell.dart:192](<../../lib/web/web_shell.dart#L192>).
- **الإصدارات:** ترخيص الإصدار في RC1 = `full` دائماً، ولا يتحكم في القائمة (قارئ) [license_claims.dart:8-16](<../../lib/core/edition/license_claims.dart#L8-L16>). ما يحكم الشاشات هو نطاق الملف `BusinessProfile` و`FeaturePolicy` (قارئ).
- **اختبارات تثبّت التجميع الحالي (ستفشل عند النقل):**
  - `test/unit/accounting_groups_layout_test.dart`: يثبّت محتوى `accounts` بما فيه 65/66/35 ✔ [:193-209](<../../test/unit/accounting_groups_layout_test.dart#L193-L209>).
  - `test/structural/asset_screens_have_their_writers_test.dart` (قارئ :256، :305).
  - `test/structural/rep_distribution_screen_wiring_test.dart` يتوقع `group == 'sales'` (قارئ :34).
  - وربما `sidebar_owner_layout_test.dart` و`brand_picpos_test.dart` (ترتيب الرؤوس وتسمياتها).

### ب-6 الطلب 6: نظام الحجوزات، البصمة الكاملة
**ثلاثة معانٍ مختلفة لكلمة «حجز» في الكود (قارئ، وتحققت من بعضها ✔):**
1. **حجوزات المواعيد (الخدمات):** الجداول `BookingResources` و`BookingServices` و`Bookings` و`BookingReminders` (قارئ) [booking_tables.dart](<../../lib/data/database/tables/booking_tables.dart>)، وشاشة `bookings_picpos` (11 ملفاً، نحو 3479 سطراً ✔ بالعدّ).
2. **حجز الطاولات:** `TableReservations` (قارئ) [restaurant_tables.dart:295-318](<../../lib/data/database/tables/restaurant_tables.dart#L295-L318>)، داخل شاشة الطاولات وحوارها، وتبويب «الحجوزات» في كشف العميل.
3. **«حجز مسبق» القديم في البيع السريع غير PicPos:** يجعل الفاتورة `status='booked'` ✔ [pos_header.dart:212-225](<../../lib/presentation/pos/widgets/pos_header.dart#L212-L225>)، ✔ [sales_purchase_tables.dart:382-384](<../../lib/data/database/tables/sales_purchase_tables.dart#L382-L384>)، وقارئ [sales_mutations_dao.dart:199-201](<../../lib/data/database/daos/sales_mutations_dao.dart#L199-L201>). لم أتحقق إن كانت الشاشة القديمة تُبلغ في PicPos.

**خارج النطاق (معنى آخر):** حجز المخزون في أوامر البيع، وحجوزات دفعات الطاولات `table_order_payments` (قارئ). **لا تُمسّ.**

| الطبقة | البصمة | الدليل |
|---|---|---|
| Drift | 5 جداول. هجرات v159، v161، v162، v167 (أعمدة مزامنة)، وv196 (`table_reservations.party_id` + `party_dedup_suspects` + backfill، وتُنفَّذ أيضاً عند الإقلاع). v197–v200 لا تمسّها | قارئ [epoch_3_v157_v166.dart:73-214](<../../lib/data/database/migrations/epoch_3_v157_v166.dart#L73-L214>)، [epoch_3_v196_v205.dart:15-25](<../../lib/data/database/migrations/epoch_3_v196_v205.dart#L15-L25>)، [database_startup.dart:49](<../../lib/data/database/database_startup.dart#L49>) |
| قيود الجداول | `CHECK` على الحالة (7 قيم) وعلى حالة العربون `held/refunded/forfeited` | ✔ [booking_tables.dart:170-217](<../../lib/data/database/tables/booking_tables.dart#L170-L217>) |
| DAO وخدمات | `bookings_dao`، وحجوزات `tables_dao` (581-710)، و`customer_picker_dao` (81-135)، و`party_dedup_dao:136` (دمج العملاء)، و`booking_actions_service`، و`table_session_service:195-224`، و`table_reservation_client_push`، و`table_reservation_sync`، والمستودع والمزوّدات (`providers.dart:118-260`، `customer_picker_providers`) | قارئ |
| المال والمحاسبة | العربون: سند قبض بفئة `booking_deposit` مقابل 2134 «سلف العملاء» داخل معاملة الحجز، ويتطلب عميلاً مسجلاً ✔ [bookings_dao.dart:515-539](<../../lib/data/database/daos/bookings_dao.dart#L515-L539>). تطبيقه عند الفوترة: قيد مدين 2134 دائن العميل، `booking_deposit_applied` (قارئ :718-797). وفي الدفع بالبيع السريع (قارئ) [checkout_controller.dart:346-368](<../../lib/presentation/pos/providers/checkout_controller.dart#L346-L368>). **لا يوجد أي مسار لـ`refunded`/`forfeited`**: يظهر النصّان في عرض اللوحة فقط ✔ (بحث نصي: [bookings_board_table.dart:258-259](<../../lib/presentation/bookings_picpos/widgets/bookings_board_table.dart#L258-L259>)) | |
| API | `POST /api/table-reservations` و`POST /api/bookings/apply-deposit`، ومسجّلتان في `test/golden/api_routes.txt` | قارئ [api_routes_write.dart:84](<../../lib/services/api/routes/api_routes_write.dart#L84>)، :94 |
| المزامنة | الجداول الخمسة في: الجداول المحصّنة (`database.dart:727,730`)، و`api_sync_pull_tables`، و`delta_pull_service` (مع إعادة ربط `party_id`)، و`id_namespace_service`، و`client_schema_gate:32` (مصافحة تتطلب `table_reservations.party_id`)، و`cwi_core` و`cwi_sync_foundation`، وserver_proxy، وإعادة التشغيل دون اتصال، و`web_table_policy` | قارئ |
| PG | لا SQL مستقل؛ المخطط من Drift (`_createAllForPostgres`) + SQL في [reservation_parties_schema.dart:118-132](<../../lib/data/database/reservation_parties_schema.dart#L118-L132>)؛ و`scripts/reset_system_data.sql:113` | قارئ |
| الواجهة | `bookings_picpos/*`. المدخل الجانبي 61 تحت `sales` ✔ [auth_providers.dart:792-797](<../../lib/data/providers/auth_providers.dart#L792-L797>). زر البيع السريع مشروط بنطاق الشاشة ✔ [picpos_pos_screen.dart:319-330](<../../lib/presentation/pos_picpos/screens/picpos_pos_screen.dart#L319-L330>) مع شارة العدد (قارئ `picpos_top_bar.dart:107-124,295-306`). حوار حجز الطاولة، وتبويب كشف العميل، وبطاقة منتقي العميل ✔ [customer_picker_card.dart:37-38](<../../lib/presentation/shared_widgets/customer_picker/customer_picker_card.dart#L37-L38>)، وسجل النشاط | |
| النطاق والميزة | `ScreenId.bookings` في نطاقات الملفات ✔ [screen_registry.dart:41](<../../lib/core/navigation/screen_registry.dart#L41>)، :290. `FeatureKey.posReservations` و`reservationsEnabled` لكل ملف ✔ ([feature_policy.dart](<../../lib/core/config/feature_policy.dart>) الأسطر 92–249). `AppConfig.showReservations` معرَّف ولم أجد له مستهلكاً ✔ (بحث نصي) | |
| الصلاحيات | `pos_booking` + 11 رمز `bookings_*` (قارئ [permission_codes.dart:946-961](<../../lib/core/permissions/permission_codes.dart#L946-L961>)، :1957-1999)، وفئات محرر الأدوار، و`screen_access_resolver:66-77`، و`financial_figures_access:11`، وسجل الإنفاذ، والبذور، و`role_grant_preflight_service:170-196` (يمنح `bookings_view` تلقائياً لمن لديه `tables_view`) | قارئ |
| التقارير والطباعة | تقرير داخل الشاشة فقط (`BookingsReportsView`). لا قوالب طباعة | قارئ |
| تطبيقات الهاتف، `server/`، `web_app/` | **صفر مراجع** | قارئ |
| الترجمات | لا مفاتيح ARB. النصوص عبر `tr()`: 49 سطراً في `catalog_ar.json` و51 في `en.json` تحتوي «حجز/الحجوزات/عربون» ✔ (عدّ أسطر يشمل استعمالات غير الحجوزات) | |
| البذور | لا بيانات تجريبية. فقط بذرة صلاحية `pos_booking` | قارئ |
| الاختبارات | **35 ملفاً باسم يحمل booking/reservation** (34 اختباراً + المساعد `test/helpers/v195_reservations_db.dart`) ✔ بالعدّ. و**46 ملفاً آخر** يذكر الحجوزات في محتواه ✔، بعضها بمعنى مختلف (دفعات الطاولات، حجز المخزون، تقريب الكلمة). `integration_test/` = 0 ✔ | |

**الاعتماديات الخارجية (قارئ، واستنتاج حيث وُسم):**
- **الطاولات:** حجز الطاولة يغيّر حالتها إلى `reserved`، والإجلاس يفتح طلب طاولة (`tables_dao.dart:627,690`). الطاولات نفسها لا تعتمد على الحجز.
- **منتقي العميل الموحد (`CustomerPickerField`):** تستعمله شاشة الطاولات أيضاً ✔ [tables_screen.dart:22-23](<../../lib/presentation/screens/tables_screen.dart#L22-L23>)، فلا يُحذف مع الحجوزات. تُفصل عنه بطاقة الحجوزات فقط.
- **العملاء:** دمج المكررات يعيد ربط `party_id` في جدولي الحجز. كشف العميل فيه تبويب للحجوزات.
- **المحاسبة:** حساب 2134 وفئة سند `booking_deposit` ونوع القيد `booking_deposit_applied`.
- **البيع السريع:** تطبيق العربون عند الدفع.
- **لا علاقة** بعروض الأسعار، ولا أوامر العمل، ولا الرواتب، ولا إشعارات دفع. التذكير روابط `wa.me` فقط.

### ب-7 بنود الـPDF الإضافية (خارج الرسائل الست)
| البند | الحالي | الدليل |
|---|---|---|
| 01 تسمية الاستعلام | مدخل «فواتير المبيعات» (17) وعنوان الشاشة «فواتير البيع» | ✔ [auth_providers.dart:789](<../../lib/data/providers/auth_providers.dart#L789>)، قارئ [sales_invoices_picpos_screen.dart:198](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoices_picpos_screen.dart#L198>) |
| 02 «فاتورة مبيعات» للإنشاء | غير موجود. الإنشاء زر داخل شاشة الاستعلام يفتح `showGeneralDialog` | قارئ [sales_invoice_dialogs.dart:516](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L516>)، :600 |
| 03 المستودع | **قابل للتغيير** عبر الحوار، والفرع يُشتق منه ومقفل | ✔ [picpos_invoice_form.dart:833-875](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L833-L875>)؛ الافتراضي فقط عند وجود مخزن واحد ✔ [sales_invoice_dialogs.dart:721](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L721>) |
| 04 مركز الكلفة | **قابل للتغيير**. المخطط يملك `Branches.costCenterId` و`Warehouses.costCenterId` و`Warehouses.isDefault/branchId` | ✔ [picpos_invoice_form.dart:876-893](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L876-L893>)، ✔ [inventory_tables.dart:32](<../../lib/data/database/tables/inventory_tables.dart#L32>)، :48-54 |
| 05 «الخصومات والعروض» | المدخل «العروض» (2) | ✔ [auth_providers.dart:798](<../../lib/data/providers/auth_providers.dart#L798>) |
| 06 حجم كامل | الشاشة نفسها صفحة كاملة، **لكن حوارات الإنشاء والتعديل بعرض 700 و560 بكسل** | قارئ [offer_dialogs_picpos.dart:79-111](<../../lib/presentation/offers_picpos/offer_dialogs_picpos.dart#L79-L111>)، :908-925. **استنتاج:** «النافذة الصغيرة» هي هذه الحوارات |
| 07 إذن التسليم | **غير موجود**: لا جدول ولا شاشة. فقط قيمة `AttachmentDocType.deliveryNote`. أقرب شيء: `SalesOrderItems.deliveredQuantity` (مربوط بأمر البيع لا بالفاتورة) | قارئ [attachment_policy.dart:62](<../../lib/domain/models/attachment_policy.dart#L62>)، ✔ [sales_purchase_tables.dart:597](<../../lib/data/database/tables/sales_purchase_tables.dart#L597>) |
| رقم الفاتورة الحقيقي | مقفل ويعرض «يُولَّد تلقائياً». الرقم يُولَّد داخل معاملة الحفظ (Spec 066) عمداً | ✔ [picpos_invoice_form.dart:812-821](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L812-L821>)، ✔ [sales_invoice_dialogs.dart:771-776](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L771-L776>) |
| طريقة الدفع في الترويسة | في كتلة المال: ثلاث حبات نقدي/آجل/تحويل | ✔ [picpos_invoice_money.dart:491-496](<../../lib/presentation/invoice_form_picpos/picpos_invoice_money.dart#L491-L496>) |
| «المندوب» و«رقم طلب البيع» على الفاتورة | **لا أعمدة** في `SalesInvoices` (بحث نصي عن `salesRep|repId|salesOrderId` = 0 ✔). يوجد `userId` (البائع، يُعرض للقراءة) ✔ [picpos_invoice_form.dart:824-832](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L824-L832>)، والربط العكسي `SalesOrders.convertedToInvoiceId` ✔ [sales_purchase_tables.dart:578](<../../lib/data/database/tables/sales_purchase_tables.dart#L578>)، ومندوب المسار `sales_routes.sales_rep_id` (قارئ [distribution_model_schema.dart:193-212](<../../lib/data/database/distribution_model_schema.dart#L193-L212>)) | |
| «حفظ مسودة» في الفاتورة | في المبيعات تعني «حفظ مسودة (عرض سعر)»، ولا توجد مسودة فاتورة حقيقية | قارئ [picpos_invoice_layout.dart:459-464](<../../lib/presentation/invoice_form_picpos/picpos_invoice_layout.dart#L459-L464>) |
| طلب البيع حسب التصميم | `SalesOrders` بلا عملة، وبلا فئة سعر، وبلا عنوان تسليم، وبلا شروط، وبلا مرجع عميل، وبلا مندوب، وبلا طريقة دفع | ✔ [sales_purchase_tables.dart:564-585](<../../lib/data/database/tables/sales_purchase_tables.dart#L564-L585>) |
| عرض السعر حسب التصميم | `Quotations` فيه `validityDate`، وبلا عملة ولا شروط. التحويل الحالي إلى فاتورة لا إلى طلب بيع | ✔ [quotation_tables.dart:6-30](<../../lib/data/database/tables/quotation_tables.dart#L6-L30>) |

---

## ج) التصميم المقترح لكل طلب (أقل المخاطر)

> **وحدة التقدير:** «جلسة عامل» كما في خطة RC1. التقديرات لا تشمل جولة الفحص البصري العامة ولا المجموعة الكاملة.

### ج-1 الطلب 1: البحث النصي
**التصميم:**
1. **ودجت نقي جديد** `PicPosPartySearchField`، في ملف جديد ضمن `invoice_form_picpos/` (حدّ الحجم):
   - مبني على `RawAutocomplete` فوق `widget.parties` الموجودة.
   - يبحث في الاسم والهاتف والكود، ويرتّب: يبدأ بـ ثم يحتوي.
   - بلا مزوّدات، فيبقى النموذج قابلاً للاختبار بلا ProviderScope.
   - يحلّ محل `InkWell → _pickParty` في `_partyBlock`، مع أيقونة عدسة بدل `caretDown`.
   - الحوار الحالي يبقى خياراً احتياطياً (F4 أو زر «المزيد») لمن يريد التصفح.
2. **حقول الخيارات الفعلية** (حساب المبيعات/المشتريات، وطريقة الدفع) تبقى بسهم اختيار، كما ينص الـPDF. المخزن ومركز الكلفة يصبحان للقراءة (ج-7).
3. **الأصناف:** لا تغيير جوهري، فهي بحث نصي أصلاً. إضافة حقل بحث داخل كل صف فارغ (صفّان افتراضيان كما في التصميم) تُعامَل ضمن إعادة التخطيط (ج-7).
4. **الشاشات الثانوية بالأولوية:**
   - (أ) `sales_orders_screen.dart:360-374`: منسدلة كاملة لكل العملاء، والأسوأ أداءً.
   - (ب) طرف السند `voucher_form_picpos.dart:624`.
   - (ج) `exchange_screen.dart:646`.
   - (د) تبويبات المناديب وفلاتر مرتجع المشتريات: تُؤجَّل.
   - في الشاشات خارج النموذج النقي يُستعمل `CustomerPickerField` بعد فصل بطاقة الحجوزات عنه (ج-6).
5. **البيع السريع:** هو بحث نصي اليوم. التحسين الوحيد: تغيير «اضغط للاختيار» إلى «ابحث عن عميل بالاسم أو الهاتف» (نص فقط).

**الملفات:**
- `picpos_invoice_form.dart` (استبدال `_partyBlock`، ونقص صافٍ في الحجم).
- ملف جديد `picpos_party_search_field.dart`.
- `sales_orders_screen.dart`.
- `voucher_form_picpos.dart`.
- `exchange_screen.dart`.
- `en.json`: نصوص جديدة.

**الاختبارات التي تفشل أولاً:**
- widget: الكتابة في خانة العميل تعرض المطابقات بالاسم والهاتف، والاختيار يضبط `partyId`. لا `caretDown` في خانة العميل ولا المورد.
- اختبار مماثل بنمط المشتريات.
- structural: لا `DropdownMenuItem` لقوائم `Party` في الشاشات المذكورة.

**التقدير:** 1.5–2 جلسة. **الخطورة:** منخفضة إلى متوسطة. خانة الترويسة بارتفاع 72 ثابت (DEFECT-049)، وقائمة الاقتراحات يجب أن تطفو فوقها (Overlay) لا داخلها.

**قرار المالك:** الشاشات المشمولة بالضبط (هـ-5).

### ج-2 الطلب 2: العميل النقدي
**التصميم (بلا مخطط ولا مسار حفظ جديد، لأن الحقول قائمة):**
1. **في فاتورة A4 للمبيعات:**
   - اختيار «نقدي» بلا عميل محدد يختار تلقائياً العميل النقدي النظامي.
   - **خانة العميل نفسها تتحول إلى حقل نصي** «اسم العميل النقدي»، بدل الشريط المنفصل الحالي `_PicPosOneTimeCustomerBar`. حقل الهاتف الاختياري يبقى بجانبه، وبهذا يتوحد مع ج-1:
     - الكتابة دون اختيار مطابقة ⇒ تُحفظ اسماً حرّاً `adhocCustomerName`.
     - اختيار مطابقة ⇒ تُحفظ عميلاً مسجلاً.
2. **مع العميل النقدي تُعطَّل حبّة «آجل» في الواجهة،** ويُفرض المدفوع = الصافي، مع تلميح «البيع النقدي يُسدَّد كاملاً». هذا يطابق ما يفرضه `SaleCreditPartyGuard` في الخادم، فيُكتشف الخطأ قبل الحفظ بدل رسالة رفض بعده. «تحويل» يبقى متاحاً لأنه سداد كامل.
3. **«حفظ كعميل دائم»** يبقى زراً ثانوياً اختيارياً. قرار المالك (هـ-3)، لأنه المسار الوحيد الذي «يفتح حساباً».
4. **في البيع السريع:** إظهار الاسم الحرّ نصاً واضحاً بدل أيقونة القلم وحدها. الإعداد `showAdhocCustomerInPOSProvider` قائم.

**الملفات:**
- `picpos_invoice_one_time_customer.dart` و`picpos_invoice_layout.dart` (موضع الحقل).
- `picpos_invoice_money.dart` (تعطيل «آجل»). لا هامش حجم، فالمنطق في ملف جزئي جديد.
- `sales_invoice_dialogs.dart` (لا تغيير في العقد).
- `picpos_payment_panel.dart` (نص).

**الاختبارات التي تفشل أولاً:**
- widget: اختيار «نقدي» بلا عميل ⇒ الطرف = العميل النقدي، وحقل الاسم ظاهر في خانة العميل.
- widget: مع العميل النقدي تكون حبّة «آجل» معطلة، والمدفوع = الصافي.
- unit/integration: حفظ فاتورة نقدية باسم حرّ ⇒ لا صف جديد في `parties`، و`adhoc_customer_name` مخزَّن، والقيد على حساب العميل النقدي الفرعي فقط. هذا يتحقق من نص الطلب «لتجنب فتح حساب».
- الإبقاء على اختبارات `sale_credit_party_guard` كما هي.

**التقدير:** 1–1.5 جلسة. **الخطورة:** متوسطة، لأنها تمسّ تهيئة المدفوع في مسار المال. الحارس الخادمي يبقى خط الدفاع.

**قرار المالك:** هـ-3.

### ج-3 الطلب 3: رقم الموبايل
**التصميم:**
- سطر هاتف مستقل بأيقونة هاتف داخل خانة العميل بعد الاختيار، بدل حصّة `flex: 2` المقصوصة. يتطلب ذلك إعادة توزيع الخانة: الاسم، ثم الهاتف، ثم مؤشر الائتمان المختصر في سطر واحد.
- بديل أوسع: خانة «هاتف العميل» مستقلة للقراءة في شبكة الترويسة، فيها `parties.phone` أو `adhocCustomerPhone`، وتختفي عند غياب الرقم («إن وُجد»).
- تمرير `customerPhone` إلى معاينة A4 قبل الحفظ.
- إضافة الهاتف إلى حوار تفاصيل الفاتورة.
- الطباعة النهائية تحمله أصلاً، ويبقى التحقق من القوالب الجاهزة.

**الملفات:**
- `picpos_party_credit_line.dart`، أو ملف خانة جديدة.
- `sales_invoice_dialogs.dart`: سطر في المعاينة، ولا هامش حجم يُذكر (39159 بايت على القرص).
- ملف تفاصيل الفاتورة.

**الاختبارات التي تفشل أولاً:**
- widget: عميل له هاتف ⇒ نص الهاتف ظاهر كاملاً بمفتاح ثابت.
- widget: عميل بلا هاتف ⇒ لا خانة.

**التقدير:** 0.5 جلسة. **الخطورة:** منخفضة.

**قرار المالك:** هـ-4.

### ج-4 الطلب 4: المشتريات
**التصميم:** لا شاشة جديدة.
1. كل تعديل في ترويسة النموذج المشترك وشريطه السفلي (ج-1، ج-7) يُختبر بنمطي المبيعات والمشتريات معاً.
2. نظير بنود القائمة:
   - «فاتورة مشتريات» (إنشاء) بمعرّف شاشة جديد أو بوسيط فتح.
   - تسمية «فواتير المشتريات» إلى «الاستعلام عن فواتير المشتريات».
3. المورد بحث نصي (ج-1).
4. تثبيت المستودع ومركز الكلفة بالفرع ينطبق إن قرره المالك للمشتريات أيضاً (هـ-6).
5. «إذن استلام» نظير إذن التسليم يُعامل مثل البند 07 (مخطط)، أي بعد RC1.

**الملفات:** `auth_providers.dart` (التسمية، بلا هامش حجم، فاستبدال نص بطول مماثل أو نقل إلى ملف تخطيط PicPos)، و`purchases_picpos_screen.dart` (العنوان)، وملفات الوصل للمعرّف الجديد.

**الاختبارات:** نسخ اختبارات ج-1 وج-7 لنمط `PicPosInvoiceKind.purchase`، واختبار مدخل «فاتورة مشتريات» يفتح نموذج الإنشاء مباشرة.

**التقدير:** 1 جلسة بعد ج-1 وج-7. **الخطورة:** منخفضة إلى متوسطة. المشتريات الخارجية تتأثر بالنموذج المشترك، فيجب تضمين اختباراتها.

### ج-5 الطلب 5: الأصول الثابتة والمندوبون في قائمتين منفصلتين
**التصميم الموصى به: رأسا مجموعة جديدان في الشريط نفسه، لا شريط ثانٍ.** الأكورديون يعرض رأساً واحداً مفتوحاً، فيكون كل رأس فعلياً «قائمة منفصلة للاختيار منها».
1. **الرأسان الجديدان في `_kNavGroupDefsPicPos`:**
   - `fixed_assets` «الأصول الثابتة»: 35 ثم 65 ثم 66.
   - `reps` «إدارة المندوبين»: 78، و86 (عمولات المندوبين، نقلها من `hr` قرار مالك)، و«تقارير المندوبين» إن أراد المالك مدخلاً مباشراً، وهذا يحتاج معرّف شاشة.
2. **تغيير `group` لا يجوز في القائمة المشتركة مباشرة.** يُضاف تخطيط PicPos (خريطة `index → group`) في ملف جديد صغير، على غرار تخطيطات التخطيط الحالية للقسم المالي، ويُطبَّق حيث تُبنى القائمة. الحجة: `auth_providers.dart` بلا هامش حجم، وفرع الكود غير PicPos يجب ألا يتغير.
3. **موضع الرأسين يُضبط بموضع أول مدخل في القائمة** (ب-0). المقترح: «الأصول الثابتة» بعد «إدارة الحسابات»، و«إدارة المندوبين» بعد «المبيعات» أو «ادارة المطاعم».
4. **الصلاحيات لا تتغير** (`assets_*`، `distribution_*`، `hr_payroll_view`). الإصدارات لا تتأثر، فالترخيص `full` في RC1.
5. **شريط الويب:** يُتحقق إن كان يقرأ نفس `group`. إن كان مستقلاً فالقرار: نفس التخطيط أو لا تغيير في RC1.

**الملفات:**
- ملف جديد `nav_layout_picpos_groups.dart` (الاسم مقترح).
- `auth_providers.dart`: سطران في `_kNavGroupDefsPicPos` + تطبيق الخريطة، أو نقل المنطق كاملاً إلى الملف الجديد للحفاظ على الحجم.
- `app_shell.dart` إن كان التجميع هناك (قارئ :1019-1028).

**الاختبارات (تُحدَّث، ثم اختبار جديد يفشل أولاً):**
- جديد: `fixed_assets` و`reps` رأسان بترتيب محدد ومحتوى محدد، وغياب 35/65/66 عن `accounts` و78 عن `sales`.
- تحديث: `accounting_groups_layout_test` (قائمة `accounts` تفقد 3 فهارس)، و`asset_screens_have_their_writers_test`، و`rep_distribution_screen_wiring_test`، و`sidebar_owner_layout_test`، و`brand_picpos_test`، و`nav_search_*` إن تأثرت.
- هذه الاختبارات تحرس ترتيبات «أمر مالك» سابقة (2026-09-18 و2026-09-20)، فتعديلها يحتاج نص المالك الجديد صراحة.

**التقدير:** 1 جلسة. **الخطورة:** منخفضة (عرض فقط).

**قرار المالك:** هـ-1.

### ج-6 الطلب 6: إلغاء الحجوزات (قرار نهائي)
**المبدأ:** لا تعديل للمخطط ولا `build_runner` في RC1. الإلغاء في RC1 **«تقاعد» في PicPos بالآلية القائمة**، والحذف الفعلي مرحلة لاحقة بموافقة صريحة.

**المرحلة 0: قبل أي كود (حماية البيانات):**
1. **جرد عند كل تنصيبة بإجراء قراءة فقط** (أداة جديدة تحت `tool/`، SELECT فقط) لعدد الصفوف الحية في الجداول الخمسة، ولأمرين بعينهما:
   - الحجوزات المستقبلية غير الملغاة `starts_at > now()` و`status NOT IN ('cancelled','no_show','completed')`.
   - **العرابين المعلّقة:** `deposit_amount > 0`، و`deposit_status = 'held'`، و`invoice_id IS NULL`.
2. **أرشفة:** تصدير CSV أو XLSX لكل جدول، مع اسم العميل والهاتف والطاولة والخدمة، إلى مجلد النسخ الاحتياطي. ونسخة احتياطية كاملة قبل الترقية. الصفوف تبقى في القاعدة فلا تُفقد. التصدير للرجوع البشري بعد إخفاء الشاشة.
3. **العرابين المعلّقة مال حقيقي في 2134، ولا يوجد في الكود أي مسار استرداد أو مصادرة** (ب-6). قبل الإخفاء يقرر المالك أحد ثلاثة لكل عربون:
   - (أ) إرجاعه بسند صرف يدوي مدين 2134.
   - (ب) تحويله إلى رصيد مقدَّم للعميل يُطبَّق لاحقاً على فاتورة.
   - (ج) مصادرته بقيد يدوي إلى إيراد.
   - **ملاحظة:** حقل `deposit_status` لن يتحدث، لأنه لا واجهة له. الأرشيف يذكر ذلك.
   - **استنتاج:** إن لم تُعالَج يبقى رصيد 2134 بلا شاشة تفسّره.

**المرحلة 1 (لـRC1): إخفاء وتعطيل دون حذف:**
1. **التنقل:**
   - إضافة `61` إلى `kPicPosRetiredNavIndexes`، و`ScreenId.bookings` إلى `ScreenRegistry.picposRetired`، معاً كما يشترط التعليق ✔ [screen_registry.dart:420-422](<../../lib/core/navigation/screen_registry.dart#L420-L422>).
   - النتيجة تلقائياً: يختفي المدخل الجانبي، ويختفي زر البيع السريع لأنه مشروط بـ`userAllowedScreensProvider` ✔ [picpos_pos_screen.dart:323-330](<../../lib/presentation/pos_picpos/screens/picpos_pos_screen.dart#L323-L330>)، ويُغلق الوصول بالفهرس المباشر.
   - **لا نلمس `FeaturePolicy.reservationsEnabled`،** لأنه مشترك ومثبَّت باختبار `bookings_feature_flag_test`.
2. **حجز الطاولات:** إخفاء «حجز» من قائمة إجراءات الطاولة وحوارها في PicPos، بحارس علامة في ملف جديد. **تحرير الطاولات العالقة بحالة `reserved`:** الحجز يضعها ✔ قارئ `tables_dao.dart:627`، فتحتاج إجراء «إلغاء الحجز» قبل الإخفاء أو تنظيف تلقائي عند الترقية. هذا ضمن هـ-2.
3. **العميل:**
   - إخفاء تبويب «الحجوزات» في كشف العميل.
   - فصل بطاقة الحجوزات عن `CustomerPickerCard` في PicPos، فالمنتقي يبقى للطاولات وللاستعمال في ج-1.
4. **الصلاحيات:**
   - إخفاء فئة الحجوزات و`pos_booking` من محرر الأدوار في PicPos.
   - **عدم حذف الرموز** من `masterList`، لأن صفوف `role_permissions` قائمة، وحرّاس التغطية والإنفاذ تفترض تسجيلها.
   - إيقاف المنح التلقائي `bookings_view` في `role_grant_preflight_service` لـPicPos.
5. **الـAPI:**
   - `POST /api/bookings/apply-deposit` و`POST /api/table-reservations` يعيدان `410 feature_retired` في PicPos، بحارس واحد في ملف جديد.
   - تبقى في `api_routes.txt` الذهبي، لأن المسار مسجَّل ومحروس، لا محذوف.
6. **المزامنة: لا تغيير في RC1.**
   - إبقاء الجداول في قوائم السحب والدفع والمحصّنة والمصافحة.
   - الحجة: إزالتها من جهة دون الأخرى تكسر عملاء أقدم (`client_schema_gate` يتطلب عموداً بعينه)، ولا يُكتب صف جديد أصلاً بعد إخفاء الواجهة والـAPI. أي أن المزامنة تنقل صفوفاً تاريخية لا أكثر.
7. **البيع السريع:** `bookingInvoicingProvider` في الدفع يبقى خاملاً، إذ لا حجوزات جديدة تُربط. لا تعديل.
8. **التقارير:** لا تقارير خارج الشاشة (ب-6)، فلا عمل. سجل النشاط يبقى يقرأ الفئة القديمة للأحداث التاريخية.
9. **«حجز مسبق» القديم:** يُتحقق أولاً إن كانت شاشة البيع السريع القديمة تُبلغ في PicPos (لم أتحقق). إن كانت تُبلغ، يُخفى الزر بحارس العلامة، وتبقى الفواتير `booked` القائمة كما هي.

**ملفات المرحلة 1:**
- `auth_providers.dart`: سطر في مجموعة. لا هامش حجم، فيُحسب بدقة أو يُنقل التعريف.
- `screen_registry.dart`.
- ملف حارس جديد (`picpos_bookings_retirement.dart` مقترح).
- `table_actions_menu.dart`، `party_statement_tabs_picpos.dart`، `customer_picker_card.dart`.
- `permission_categories.dart`، `role_grant_preflight_service.dart`، `api_data_operations.dart` أو موجّه المسارات.
- أداة التصدير تحت `tool/`.
- `en.json` لرسالة 410.

**الاختبارات (اختبار يفشل أولاً):**
- جديد `picpos_bookings_retired_test`، ويتحقق من:
  - 61 غير ظاهر في PicPos، وغير موجود في `userAllowedScreens` لأي ملف.
  - لا زر حجوزات في البيع السريع.
  - المساران يعيدان 410.
  - فئة الحجوزات غائبة عن محرر الأدوار.
  - المنح التلقائي لا يقع.
- `bookings_screen_wiring_test` **يبقى صالحاً**، لأن المدخل باقٍ في القائمة المشتركة ومخفي بالتقاعد، والنطاقات قبل الإسقاط تحويه. يُتحقق بتشغيله.
- قد تتأثر: `default_screen_*`، و`screen_access_resolver_test`، و`web_screen_scope_test`، و`picpos_permission_parity`، و`i18n_all_screens_english_sweep`. لا أستطيع الجزم دون تشغيل.
- **لا يُحذف أي ملف اختبار في المرحلة 1.** الـ34 اختباراً المخصصة تبقى خضراء، لأن الكود والمخطط باقيان.

**التقدير:** 2 جلسة + 0.5 لأداة الجرد والتصدير. **الخطورة:** منخفضة إلى متوسطة. الخطر الحقيقي مالي (العرابين)، لا تقني.

**المرحلة 2 (بعد RC1، بموافقة صريحة على المخطط): الحذف الفعلي:**
1. **حذف الكود:**
   - `bookings_picpos/*` (11 ملفاً)، وأجزاء الحجوزات في `bookings_dao` و`booking_actions_service` و`tables_dao` و`customer_picker_dao` و`party_dedup_dao`.
   - المزوّدات، والنماذج، والمساران، والصلاحيات من `masterList` مع هجرة تحذف صفوف `role_permissions`.
   - نصوص الترجمة.
2. **المزامنة قبل المخطط وبإصدارين:**
   - إصدار N يتوقف عن السحب والدفع، ويقبل الصفوف الواردة من عملاء أقدم ويتجاهلها بلا خطأ، ويزيل شرط المصافحة.
   - الإصدار N+1 يحذف الجداول.
   - **استنتاج:** حذف الجدول والقوائم في إصدار واحد يكسر أي عميل LAN لم يُحدَّث.
3. **المخطط v201** (يحتاج `build_runner` بموافقة المالك):
   - إزالة الجداول الخمسة من Drift، و`DROP TABLE` بترتيب المفاتيح الأجنبية: `booking_reminders` ← `bookings` ← `booking_services`/`booking_resources`، ثم `table_reservations`.
   - **`party_dedup_suspects` ليس جدول حجوزات** وإن أُنشئ في v196، فلا يُحذف.
   - حذف الفهرس `idx_bookings_resource_starts_at`.
   - **PG:** لا يمرّ بـ`onUpgrade` بل بمسار المطابقة عند الإقلاع (قارئ عن [owner_decisions_memo.md:111](<owner_decisions_memo.md#L111>)). يلزم إسقاط صريح ومُختبَر على قاعدة `picpos_qa_*` في الخادم الاختباري فقط، وتعديل `scripts/reset_system_data.sql:113`.
   - **البديل الأقل خطراً:** إبقاء الجداول فارغة الاستعمال بلا Drift classes أبداً، أي «حذف من الكود فقط». الثمن صفوف يتيمة في القاعدة لا أكثر. أوصي بهذا البديل ما لم يطلب المالك نظافة المخطط.
4. **الأرشيف:** التصدير من المرحلة 0 يُعاد تلقائياً قبل الهجرة، ويُرفض تنفيذ الهجرة إن وُجدت عرابين `held` غير معالجة. هذه بوابة صريحة.
5. **الاختبارات:** حذف **35 ملفاً** (34 اختباراً مخصصاً + المساعد). تعديل بين 15 و25 من الـ46 ملفاً العرضي (حرّاس المزامنة والجداول المحصّنة والهجرات والصلاحيات والتباين)، مع سطري `api_routes.txt` وبنود `file_size_baseline.txt` للملفات المحذوفة. اختبارات الهجرات القديمة (v161، v196) **تبقى**، لأنها تختبر سلسلة الترقية من نسخ قديمة.

**تقدير المرحلة 2:** 3–4 جلسات + دورة `build_runner` (بين نحو 41 و165 دقيقة حسب القياسات المذكورة في المذكرة). **الخطورة:** متوسطة إلى عالية (توافق مزامنة وPG). **موعدها:** بعد RC1 حصراً.

### ج-7 بنود الـPDF الإضافية
| البند | التصميم المقترح | الملفات | الاختبار الذي يفشل أولاً | جلسات / خطورة | قرار مالك |
|---|---|---|---|---|---|
| 01 + 05 تسميات | تغيير `label` للمدخلين 17 و2 في PicPos فقط (تخطيط تسميات PicPos في ملف جديد)، وعنوانا الشاشتين | ملف تخطيط PicPos، `sales_invoices_picpos_screen.dart`، `offers_picpos_screen.dart`، `en.json` | اختبار تسميات المدخلين وعنواني الشاشتين | 0.5 / منخفضة | لا |
| 02 «فاتورة مبيعات» للإنشاء | معرّف شاشة جديد يفتح نموذج الإنشاء مباشرة (بصلاحية `sales_create` أو ما يقابلها). الوصل في ستة مصادر: `ScreenId`، `AppScreen`، `screenPermissionMap`، النطاقات، `ScreenConfig`، والقائمة الجانبية (التعليق ✔ [auth_providers.dart:918-922](<../../lib/data/providers/auth_providers.dart#L918-L922>)). الترتيب حسب ص2 | `screen_id.dart`، `app_screen.dart`، الكتالوج، `screen_registry.dart`، خريطة الصلاحيات، ملف تخطيط PicPos | اختبار وصل بنمط `bookings_screen_wiring_test` للمعرّف الجديد + ترتيب مدخلات `sales` | 1–1.5 / منخفضة إلى متوسطة | ترتيب القائمة (هـ-12) |
| 03 + 04 تثبيت المستودع ومركز الكلفة | يُشتق المستودع من فرع المستخدم: مستودع المستخدم المرتبط (`user_warehouses`، قارئ [auth_tables.dart:111](<../../lib/data/database/tables/auth_tables.dart#L111>)) أو `isDefault` في الفرع. ومركز الكلفة من `Branches.costCenterId`، وإلا `Warehouses.costCenterId`. الخانتان للقراءة بقفل كخانة الفرع. لا تغيير في المحرك، فالفرع يُشتق من المستودع أصلاً | `picpos_invoice_form.dart` (الخانتان، مع تقليص الحجم) + ملف اشتقاق جديد في طبقة المزوّدات + المنادون في المبيعات | widget: لا `onTap` على خانتي المستودع ومركز الكلفة. unit: اشتقاق المستودع ومركز الكلفة لفرع فيه مستودع افتراضي، ولفرع بلا مركز كلفة | 1 / متوسطة (يغيّر ما يُختم على القيود والتقارير بالفرع) | هـ-6 |
| 06 حجم كامل | تحويل حواري الإنشاء والتعديل في العروض إلى صفحة كاملة داخل منطقة المحتوى (أو `Dialog.fullscreen`) | `offer_dialogs_picpos.dart` | widget: الحوار يملأ عرض المنطقة | 0.5–1 / منخفضة | لا |
| إعادة تخطيط الفاتورة حسب ص5 | ترويسة بصفين، وطريقة الدفع والضريبة في الترويسة، وصفان فارغان، وشريط سفلي أفقي موحد يضم «مجموع الضريبة»، وبحث بلا أسهم. **رقم الفاتورة يبقى «يُولَّد تلقائياً»** (Spec 066)، إلا إن قرر المالك معاينة «الرقم المتوقع» بوسم واضح | `picpos_invoice_layout.dart`، `picpos_invoice_money.dart`، `picpos_invoice_lines.dart` + ملفات جديدة | widget بنمطي المبيعات والمشتريات: ترتيب الخانات، ووجود الصفين، وقيم الشريط السفلي من الحساب. ثم لقطة بصرية | 2–3 / متوسطة (نموذج مشترك، ودروس DEFECT-049 والقصّ) | هـ-7، هـ-10، هـ-14 |
| «المندوب» و«رقم طلب البيع» على الفاتورة | دون مخطط: المندوب للقراءة مشتقاً من مسار العميل `sales_routes.sales_rep_id`. رقم طلب البيع يظهر فقط عند التحويل من طلب، عبر `convertedToInvoiceId`. الاختيار الحرّ لهما يحتاج أعمدة، أي بعد RC1 | — | — | 0.5 (عرض) / منخفضة؛ والأعمدة بعد RC1 | هـ-8 |
| 07 إذن التسليم | **يحتاج مخططاً:** جدولا `delivery_notes` و`delivery_note_items` بأعمدة المزامنة، وتسلسل `DO-`، وصلاحيات، ومزامنة، وPG، وشاشة حسب ص7. **لا يمسّ `stock_movements` ولا القيود.** الاختبار الحاسم: أرصدة `inventory_balances` و`products.current_stock` لا تتغير بعد الحفظ والاعتماد، والمتبقي = المطلوب − Σ المسلَّم عبر الأذون | جداول جديدة، DAO، شاشة، وصل ستة مصادر | ما سبق + رفض الاعتماد بلا فاتورة صالحة | 4–6 / عالية (مخطط) | هـ-9 |
| طلب البيع وعرض السعر حسب ص6 وص8 | التخطيط ممكن دون مخطط للحقول الموجودة. العملة، وفئة السعر، وعنوان التسليم وشروطه، ومرجع العميل، ومندوب الطلب، وشروط العرض تحتاج أعمدة. التحويل من عرض إلى طلب بيع غير موجود اليوم (التحويل إلى فاتورة) | شاشتا طلبات البيع وعروض الأسعار + جداول | — | 3–5 لكل شاشة / متوسطة إلى عالية | هـ-11، هـ-15 |

---

## د) ترتيب التنفيذ المقترح وتوافقه مع RC1

**السياق:**
- RC1 بتاريخ **الخميس 17/12/2026**، وM1 بتاريخ **30/11/2026** ✔ [rc1_gate_status.md:3](<rc1_gate_status.md#L3>).
- الخطة القائمة تقدّر 24–32 جلسة للبنود الإلزامية ✔ [rc1_gate_status.md:302](<rc1_gate_status.md#L302>).
- اليوم 19/11/2026، أي بقي 28 يوماً.
- الجولة البصرية الكاملة في المرحلة د (1–9/12) ✔ [rc1_gate_status.md:287](<rc1_gate_status.md#L287>)، ويجب أن تشمل أي تغيير واجهة يدخل RC1.
- **استنتاج:** كل ما يدخل RC1 يجب أن يُلتزم قبل تشغيل M1 الكامل (30/11)، أو على الأقل قبل 1/12. بعدها تجميد واستقرار.

| الأولوية | البند | الاعتماد | جلسات | داخل RC1؟ |
|---|---|---|---|---|
| 1 | الطلب 6، المرحلة 0 (أداة الجرد والتصدير + قرار العرابين) | لا شيء. تُشغَّل عند تنصيبات المالك قبل الترقية | 0.5 | **نعم**، شرط للمرحلة 1 |
| 2 | الطلب 6، المرحلة 1 (التقاعد) | المرحلة 0 وقرار هـ-2 | 2 | **نعم** («قرار نهائي»)، ويقلّل سطح RC1 |
| 3 | الطلب 5 (رأسا الأصول والمندوبين) | قرار هـ-1. بعد 6 لأن الاثنين يلمسان القائمة الجانبية واختباراتها | 1 | **نعم** |
| 4 | بنود ص2 01 + 05 (تسميات) | ضمن جلسة 3 | 0.5 | **نعم** |
| 5 | الطلب 3 (الموبايل) | لا شيء | 0.5 | **نعم** |
| 6 | الطلب 1، خانة العميل والمورد في النموذج المشترك + طلبات البيع | قبل 7 لأن 7 تعيد استعمال الخانة | 1.5–2 | **نعم** إن وافق المالك على الحجم الإجمالي |
| 7 | الطلب 2 (العميل النقدي) | بعد 6 | 1–1.5 | **نعم** (مسار مال، باختبارات) |
| 8 | بنود ص2 03 + 04 (تثبيت المستودع ومركز الكلفة) | قرار هـ-6 | 1 | اختياري: يدخل RC1 إن جاء القرار قبل 24/11 |
| 9 | ص2 02 (مدخل «فاتورة مبيعات») + 06 (العروض بحجم كامل) | — | 1.5–2.5 | **بعد RC1** مفضَّلاً (معرّف شاشة جديد = ستة مصادر وصل وحرّاس) |
| 10 | إعادة تخطيط الفاتورة حسب ص5 + الطلب 4 (المشتريات) | بعد 6 و7 و8 | 3–4 | **بعد RC1** (أكبر تغيير بصري في نموذج مشترك، يتعارض مع الجولة البصرية والتجميد) |
| 11 | إذن التسليم، وطلب البيع وعرض السعر حسب التصميم، والمندوب ورقم الطلب على الفاتورة | مخطط وموافقة `build_runner` | 10–16 | **بعد RC1** |
| 12 | الطلب 6، المرحلة 2 (الحذف الفعلي) | بعد RC1 وإصداري مزامنة | 3–4 | **بعد RC1** |

**أثر على RC1 (استنتاج):**
- البنود 1–7 تضيف **7–8.5 جلسة** فوق 24–32 قائمة، أي نحو 31–40.5. هذا يضغط الموعد بوضوح، ويحتاج إقرار المالك أو استبدال بنود أخرى.
- البند 8 يضيف جلسة.
- الحد الأدنى المقترح إن ضاق الوقت: **6 (المرحلتان 0 و1) + 5 + 3 + التسميات ≈ 4.5 جلسة**، ويؤجَّل 1 و2 إلى ما بعد RC1. والطلبان 1 و2 عملياً مُلبّيان جزئياً اليوم: البيع السريع بحث نصي، والاسم الحرّ للعميل النقدي موجود ولا يفتح حساباً.

**أثر على الاختبارات الموجودة:**
- الطلب 6، المرحلة 1: **صفر ملفات تُحذف**. اختبار جديد واحد، وتحديث 0–5 ملفات (يتحدد بالتشغيل).
- الطلب 6، المرحلة 2: حذف **35 ملفاً**، وتعديل 15–25.
- الطلب 5: تحديث 5–6 ملفات تحرس ترتيبات سابقة.
- تغييرات الواجهة في النموذج المشترك: تحديث اختبارات widget للفاتورة بنمطيها، و`printing_characterization` إن مُسّت المعاينة.

---

## هـ) أسئلة محددة للمالك

1. **الطلب 5:**
   - «سايد بار منفصل»: هل المقصود **رأس مجموعة مستقل** في الشريط نفسه (الموصى به)، أم **شريط/وحدة منفصلة** يُبدَّل إليها كنظام فرعي؟
   - ما بنود «إدارة المندوبين» بالضبط؟ (إدارة المناديب والتوزيع بتبويباتها الأربعة؟ عمولات المندوبين من الموارد البشرية؟ تقارير المندوبين؟)
   - ما بنود «الأصول الثابتة»؟ (الأصول، الفئات، التوزيع والمواقع، وهل الإهلاك مدخل مستقل؟)
   - ما موضع الرأسين في الترتيب؟
2. **الطلب 6:**
   - هل يشمل الإلغاء **حجز الطاولات** في المطاعم و**«حجز مسبق»** القديم في البيع السريع، أم حجوزات المواعيد فقط؟
   - ماذا يُفعل بالعرابين المعلّقة: إرجاع، أو رصيد مقدَّم للعميل، أو مصادرة؟
   - هل عند أي عميل حجوزات أو عرابين فعلية؟ لا أستطيع الفحص، والأداة المقترحة تجيب.
   - هل يكفي التصدير إلى ملف للأرشيف، أم يلزم بقاء شاشة قراءة فقط؟
   - هل توافق على تأجيل حذف الجداول إلى ما بعد RC1؟ وهل تريد حذفها فعلاً من المخطط (v201) أم إبقاءها صامتة؟
3. **الطلب 2:**
   - هل يكفي أن يكون المحفّز «طريقة الدفع = نقدي» فيُختار العميل النقدي تلقائياً، وتصبح خانة العميل حقلاً نصياً للاسم؟
   - هل نُبقي زر «حفظ كعميل دائم»؟
   - هل الهاتف اختياري؟
   - هل يُطبَّق نفس السلوك في البيع السريع؟
4. **الطلب 3:** هل «رقم الموبايل» هو حقل الهاتف الوحيد المسجّل للعميل؟ وأين يظهر: في الشاشة فقط، أم في الطباعة A4 والحرارية، وفي جدول الاستعلام وتفاصيل الفاتورة؟
5. **الطلب 1:**
   - ما الشاشات المطلوبة بالضبط إلى جانب فاتورة المبيعات والمشتريات وطلبات البيع؟ (السندات؟ الاستبدال؟ تبويبات المناديب؟ فلاتر المرتجعات؟)
   - هل يلزم حقل بحث داخل كل صف أصناف كما في التصميم، أم يكفي البحث العلوي الموجود؟
6. **ص2 03/04:**
   - إن كان للفرع أكثر من مستودع: أيّها؟ مستودع المستخدم المرتبط، أم الافتراضي؟
   - ماذا عن المستخدم بلا فرع (المدير العام)؟
   - مركز الكلفة: من الفرع أم من المستودع إن اختلفا؟
   - هل ينطبق التثبيت على المشتريات أيضاً؟
7. **رقم الفاتورة:** التصميم يعرض رقماً فعلياً قبل الحفظ، والنظام يولّده عند الحفظ عمداً لمنع تكرار الأرقام بين الأجهزة. هل نُبقي «يُولَّد تلقائياً»، أم نعرض «الرقم المتوقع» بوسم أنه قد يتغير؟
8. **المندوب ورقم طلب البيع على الفاتورة:** هل يكفي عرض مندوب مسار العميل للقراءة، ورقم الطلب عند التحويل فقط (بلا مخطط)؟ أم تريدهما حقلين قابلين للاختيار (أعمدة جديدة بعد RC1)؟
9. **إذن التسليم:** هل توافق على جداول جديدة بعد RC1؟ وهل «حالة التجهيز» قائمة ثابتة (جاهز، قيد التجهيز، سُلّم)؟ وهل يُسمح بأكثر من إذن للفاتورة نفسها؟ التصميم يقول نعم ضمنياً بحساب المتبقي.
10. **«مسودة» الفاتورة:** هل المطلوب مسودة فاتورة حقيقية لا تُرحَّل (حالة جديدة ومسار جديد)، أم يبقى «حفظ مسودة» = عرض سعر كما اليوم؟
11. **الطلب 4:**
    - هل المطلوب للمشتريات: «فاتورة مشتريات» للإنشاء، و«الاستعلام عن فواتير المشتريات»، ونظير «إذن استلام»؟
    - هل يُعاد تصميم أوامر الشراء كطلب البيع؟
12. **ترتيب قائمة المبيعات النهائي:** الصورتان 03 و04 مختلفتان. هل نعتمد ترتيب ص2 (فاتورة مبيعات · الاستعلام · إذن التسليم · الخصومات والعروض ثم الباقي) وأين يقع «عروض الأسعار» و«طلبات البيع» و«مرتجع المبيعات»؟
13. **RC1:** أي البنود تدخل RC1؟ المقترح: 6 (المرحلتان 0 و1)، و5، و3، والتسميات، ثم 1 و2 إن قبلتَ زيادة 2.5–3.5 جلسة. وأيها يؤجَّل صراحة؟
14. **«شامل الضريبة» في ترويسة الفاتورة:** هل المطلوب وضع تسعير شامل للضريبة (غير موجود اليوم)، أم عرض نوع الضريبة فقط؟
15. **العملة في طلب البيع وعرض السعر:** هل تحتاج عملات غير JOD فيهما، أم يُكتفى بـJOD؟

---

## حدود هذه الوثيقة
- **لم أشغّل أي اختبار.** «ستفشل» و«تبقى صالحة» استنتاج من قراءة الشروط.
- **لم أفحص قاعدة أي عميل،** فوجود حجوزات أو عرابين فعلية مجهول.
- **اعتمدتُ على أربعة قرّاء مساعدين** في: بصمة الحجوزات في المزامنة والـAPI، وأسطر المشتريات والشاشات الثانوية، وملفات الأصول والمندوبين. تحققت بنفسي من:
  - القائمة الجانبية وآلية التقاعد.
  - نموذج الفاتورة: الترويسة، وخانة العميل، والمنتقي، والعميل النقدي، والهاتف.
  - حارس الآجل، وجداول الفواتير وطلبات البيع وعروض الأسعار والفروع والمستودعات والحجوزات.
  - إنشاء العربون، وزر الحجوزات في البيع السريع، وعدد ملفات الاختبار، و`schemaVersion`، وأحجام الملفات.
- **لم أتحقق** من:
  - قوالب الطباعة الجاهزة لهاتف العميل.
  - شريط الويب.
  - إمكانية الوصول إلى البيع السريع القديم في PicPos.
  - طريقة اختيار المورد والصنف في نموذج مرتجع المشتريات.
