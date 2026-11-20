# التحقق من تخطيط فاتورة A4 مقابل الكود (قراءة فقط)

> **النطاق:** هذا الملف قراءة فقط. لم أعدّل كوداً، ولم أشغّل اختبارات ولا قاعدة بيانات ولا هاتفاً، ولم أشغّل التطبيق.
>
> **المراجع:**
> - المعاينة [index.html](<D:/qa/mockups/invoice_layout/index.html>): الأقسام أ، ب، ج، هـ، د، ودالة `calc` في السطر 407.
> - ص5 [page_05.png](<D:/qa/company_requests_pdf/page_05.png>) وص7 [page_07.png](<D:/qa/company_requests_pdf/page_07.png>).
> - [الخارطة](<company_requests_roadmap.md>) القسم 7، و[التحليل](<company_requests_analysis.md>).
>
> **الوسمان:**
> - **[قرأت]:** رأيته في الملف عند السطر المذكور.
> - **[استنتاج]:** استنتجته من القراءة ولم أشغّله، ويحتاج اختباراً قبل اعتماده.
>
> **ما قرأه الوكلاء المساعدون:** استعملت وكلاء قراءة مساعدين، ثم أعدت قراءة كل دليل حاسم بنفسي. أشير صراحةً إلى ما بقي من قراءة الوكيل وحده.

---

## الخلاصة: جواب سؤال المالك

1. **اليوم يغطي النموذج كامل النافذة. القائمة الجانبية لا تظهر أثناء الفاتورة إطلاقاً.**
   - كل مداخل فاتورة A4 تفتحه بـ`showGeneralDialog`، وجسمه `Scaffold(body: PicPosInvoiceForm)` [قرأت].
   - لا يمرّر أيٌّ منها `useRootNavigator`، وقيمته الافتراضية `true`. لذلك يُدفع المسار على الملّاح الجذري فوق `AppShell` كله [استنتاج من السلوك الافتراضي للإطار].
   - ما يُغطّى: القائمة الجانبية، وشريط التبويبات، ومسار التنقل، والشرائط العلوية. وكل ذلك يعود عند الإغلاق.
2. **«زر طي القائمة» غير موجود اليوم للمستخدم.**
   - يوجد زر **«إخفاء»** فقط، وهو يجعل العرض 0. لكنه ليس زر تخطيط: يسقط رفع الصلاحية أيضاً.
   - إعادة إظهار القائمة تتطلب كلمة مرور المدير لغير المدير، أو صلاحية `system_sidebar_open`.
   - وضع الطي بعرض 56px مكتوب في الكود لكنه لا يُبلغ في أي مسار.
3. **السؤالان «هل يُعرض سليماً بجوار القائمة؟» و«هل يمتد عند الطي؟» لا ينطبقان على الكود الحالي، لأن القائمة تحت النموذج.**
   - لو نُقل النموذج إلى منطقة المحتوى: نقاط الانكسار فيه تقرأ قيود الحاوية عبر `LayoutBuilder` لا `MediaQuery`. فسيمتد وينكمش تلقائياً عند تغيّر عرض القائمة [قرأت].
   - لكن التصميم الجديد لا يتسع بجوار قائمة عرضها 200px إلا على عرض 1366. التفصيل في أ-3.
4. **التوصية:** نُبقي فاتورة A4 بكامل النافذة كما يفعل الكود الآن، مع زر «رجوع» واضح. التفصيل والبديل في أ-6.

---

## أ) سؤال المالك بالأدلة

### أ-1 كيف يُفتح نموذج الفاتورة اليوم

| المدخل | كيف يُفتح | الدليل |
|---|---|---|
| إنشاء فاتورة مبيعات: زر «جديد» وF5 وصفحة «فاتورة مبيعات» في القائمة | `showGeneralDialog` → `Scaffold` → `PicPosInvoiceForm` | [قرأت] [sales_invoice_dialogs.dart:516-521](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L516-L521>)، و`PicPosInvoiceForm(` في [:657](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L657>) |
| صفحة «فاتورة مبيعات» في القائمة | ليست نموذجاً. هي شاشة القائمة (الاستعلام) مع `openCreateOnStart: true`، وتبقى في منطقة المحتوى بجوار القائمة الجانبية. ثم يُفتح الحوار فوقها | [قرأت] [sales_invoice_create_page.dart:18-19](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_create_page.dart#L18-L19>) |
| فاتورة مشتريات: إنشاء وتعديل | `openPicPosInvoiceForm` → `showGeneralDialog` → `Scaffold` → `PicPosInvoiceForm` | [قرأت] [purchases_picpos_crud.dart:262-268](<../../lib/presentation/purchases_picpos/screens/purchases_picpos_crud.dart#L262-L268>). التعديل عبر `editInvoice` عند :426-436 قرأه الوكيل وحده |
| صفحة «فاتورة مشتريات» | نمط صفحة المبيعات نفسه | [قرأت] [purchase_invoice_create_page.dart:18-19](<../../lib/presentation/purchases_picpos/screens/purchase_invoice_create_page.dart#L18-L19>) |
| مشتريات خارجية (استيراد) | `showGeneralDialog` → `_ImportInvoiceDialog`، وفيه لوحة المستند فوق `PicPosInvoiceForm` (ارتفاع إضافي) | [قرأت] [import_purchases_picpos_screen.dart:785-790](<../../lib/presentation/import_purchases_picpos/screens/import_purchases_picpos_screen.dart#L785-L790>). البنية في :973-986 قرأها الوكيل |
| تعديل عرض سعر أو تحويله | الحوار نفسه، لكن بالنموذج **القديم** `SalesInvoiceForm` لا `PicPosInvoiceForm` | [قرأت] [sales_invoice_dialogs.dart:522-531](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L522-L531>) |
| **تعديل فاتورة مبيعات محفوظة** | `showDialog` → `AlertDialog` بعرض 800 وارتفاع 600. نموذج قديم آخر، لا يمسّه التصميم الجديد | [قرأت] [sales_invoice_save_edit.dart:486-508](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart#L486-L508>)، ويناديه `onEdit` في [sales_invoices_picpos_screen.dart:190](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoices_picpos_screen.dart#L190>) |

**«الخصومات والعروض» (S4.2):**
- [قرأت] يُبنى بـ`Dialog.fullscreen` في [offer_full_page_picpos.dart:42](<../../lib/presentation/offers_picpos/offer_full_page_picpos.dart#L42>)، ويُفتح بـ`showDialog` في [offer_dialogs_picpos.dart:79](<../../lib/presentation/offers_picpos/offer_dialogs_picpos.dart#L79>).
- [استنتاج] النتيجة مكافئة لنموذج الفاتورة اليوم: الملّاح الجذري، وتغطية الشريط الجانبي.
- معيار القبول في الخارطة (`company_requests_roadmap.md:329`) نصّه «يملأ منطقة المحتوى». المنفَّذ تجاوزه إلى كامل النافذة. هذا اختلاف عن الخارطة لكنه متسق مع نمط الفاتورة.

### أ-2 الشريط الجانبي وأزراره

- **الحالة محلية في الودجت، ولا يوجد `sidebarCollapsedProvider`** [قرأت]:
  - المتغيران `_isExpanded = true` و`_isHidden = false` في [app_shell.dart:93-95](<../../lib/presentation/shell/app_shell.dart#L93-L95>).
  - العرض: `AnimatedContainer(duration: 200ms, width: _isHidden ? 0 : (_isExpanded ? 200 : 56))` في [app_shell.dart:832-837](<../../lib/presentation/shell/app_shell.dart#L832-L837>).
- **العرض: مفتوح 200px، مطوي 56px، مخفي 0.** تعليق [app_shell.dart:988](<../../lib/presentation/shell/app_shell.dart#L988>) يقول «64 بكسل»، وهو تعليق قديم.
- **وضع 56px لا يُبلغ** [قرأت، كل مواضع الكتابة]:
  - تُكتب `_isExpanded=false` دائماً مع `_isHidden=true`: في :119-120 و:749-750 و:1111-1112 و:1247-1248.
  - السطران :770-771 يكتبان `_isHidden = !isPriv; _isExpanded = isPriv`، أي مخفي أو مفتوح فقط.
  - :284-285 و:312-313 و:421-422 تفتح القائمة.
  - النتيجة: حالتان فعليتان فقط، 200 أو 0.
- **زر «إخفاء»** [قرأت]:
  - [app_shell.dart:1228-1276](<../../lib/presentation/shell/app_shell.dart#L1228-L1276>): يظهر في الوضع المفتوح فقط أسفل القائمة.
  - يسقط رفع الصلاحية إن وُجد، ويضع `_isHidden=true` و`_isExpanded=false`.
- **إعادة الإظهار** [قرأت]:
  - زر عائم صغير في `startTop` عند [app_shell.dart:793-807](<../../lib/presentation/shell/app_shell.dart#L793-L807>) و[:824](<../../lib/presentation/shell/app_shell.dart#L824>)، يستدعي `_requestAdminAccessToShowSidebar`.
  - يفتح القائمة مباشرةً للمدير الأصلي أو لحامل `system_sidebar_open`، ويطلب كلمة مرور المدير لغيرهما ([app_shell.dart:274-319](<../../lib/presentation/shell/app_shell.dart#L274-L319>)).
- **لا نقطة انكسار ولا درج في نسخة سطح المكتب** [قرأت]: لا `MediaQuery` ولا `LayoutBuilder` في `lib/presentation/shell` لغير السمة. الدرج موجود في `lib/web/web_shell.dart:162` فقط (نسخة الويب)، ولم أتحقق منها.
- **منطقة المحتوى** [قرأت]:
  - البنية: `Column[MirrorStatusStrip, ShellBanners, Expanded(Row[sidebar, Expanded(InactivityDetector(Column[ScreenTabsBar, ScreenBreadcrumbs, Expanded(Navigator(appShellNestedNavigatorKey))]))])]` في [app_shell.dart:825-1344](<../../lib/presentation/shell/app_shell.dart#L825-L1344>).
  - شريط التبويبات ارتفاعه 38 ([screen_tabs_bar.dart:72](<../../lib/presentation/shell/screen_tabs_bar.dart#L72>)). لم أقس ارتفاع مسار التنقل.
  - لا حشوة حول المحتوى.
- **كاشف الخمول عام لا محلي** [قرأت]: يعمل بـ`HardwareKeyboard` و`pointerRouter.addGlobalRoute` في [inactivity_detector.dart:83-84](<../../lib/presentation/widgets/inactivity_detector.dart#L83-L84>). فالحوار الذي يغطي النافذة لا يكسر قفل الخمول.

### أ-3 العرض المتاح للنموذج

**قواعد الكود الحالي** [قرأت]:
- حشوة الصفحة 20 إن كان عرض الحاوية ≥960، وإلا 12 ([picpos_invoice_layout.dart:28-38](<../../lib/presentation/invoice_form_picpos/picpos_invoice_layout.dart#L28-L38>)).
- بطاقة الترويسة: حشوة 12، و4 أعمدة إن كان العرض ≥1000، و3 إن كان ≥640، وإلا 2 ([picpos_invoice_form.dart:960-978](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L960-L978>)).

**قواعد المعاينة** [قرأت]:
- ستة أعمدة للترويسة إن كان عرض الإطار ≥1100 والمقياس ≤1.15، وإلا ثلاثة (`index.html:569`).
- عرض الجدول الأدنى `860px × المقياس` (`index.html:103`). وتذكر المعاينة أن الجدول يحتاج نحو 1034px بالمقياس 1.3.

**أرقام الجدول:** محسوبة من القواعد أعلاه بالعرض المنطقي، دون حساب الحدود ذات 1px [استنتاج حسابي].

| النافذة | الحالة | عرض النموذج | المحتوى بعد الحشوة | داخل بطاقة الترويسة | أعمدة الترويسة اليوم | ترويسة المعاينة بستة أعمدة (≥1100)؟ | جدول 860 / 1034 بالمقياس 1.3 |
|---|---|---|---|---|---|---|---|
| 1366 | **اليوم (كامل النافذة)** = مخفي | 1366 | 1326 | 1302 | 4 | نعم | ✓ / ✓ |
| 1366 | بجوار قائمة مفتوحة (200) | 1166 | 1126 | 1102 | 4 | نعم (1166) | ✓ / ✓ |
| 1366 | مطوي (56، غير قابل للبلوغ اليوم) | 1310 | 1270 | 1246 | 4 | نعم | ✓ / ✓ |
| 1280 | اليوم (كامل) | 1280 | 1240 | 1216 | 4 | نعم | ✓ / ✓ |
| 1280 | بجوار قائمة مفتوحة | 1080 | 1040 | 1016 | 4 | **لا (ثلاثة أعمدة، والصف يلتف إلى سطرين)** | ✓ / على الحد (1040 مقابل ≈1034) |
| 1280 | مطوي 56 | 1224 | 1184 | 1160 | 4 | نعم | ✓ / ✓ |
| 1024 | اليوم (كامل) | 1024 | 984 | 960 | 3 | لا | ✓ / ✗ (تمرير أفقي) |
| 1024 | بجوار قائمة مفتوحة | 824 | 800 (حشوة 12) | 776 | 3 | لا | **✗ / ✗** |
| 1024 | مطوي 56 | 968 | 928 | 904 | 3 | لا | ✓ / ✗ |
| 900 | اليوم (كامل) | 900 | 876 (حشوة 12) | 852 | 3 | لا | ✓ بالكاد / ✗ |
| 900 | بجوار قائمة مفتوحة | 700 | 676 | 652 | 3 | لا | **✗ / ✗** |
| 900 | مطوي 56 | 844 | 820 | 796 | 3 | لا | ✗ / ✗ |

**الارتفاع** [استنتاج تقريبي، لم أقسه]:
- الشاشة 768 ناقص شريط مهام النظام وشريط عنوان النافذة يترك نحو 690px للتطبيق إن كان مكبَّراً لا بملء الشاشة.
- داخل منطقة المحتوى يُطرح أيضاً شريط التبويبات (38) ومسار التنقل، والشرائط إن ظهرت. فيبقى نحو 610–630px.
- تقديري لتصميم ص5 دون تمرير بخط 1.0:
  - رأس الصفحة نحو 50px.
  - الترويسة بصفّين نحو 180px.
  - شريط الأصناف نحو 56px.
  - رأس الجدول وصفّان وزر الإضافة نحو 200px.
  - الشريط السفلي بصفّيه نحو 130px.
  - المسافات نحو 40px.
  - المجموع نحو 650px: يتسع بكامل النافذة، ولا يتسع بجوار القائمة دون تمرير.

**الشريط السفلي:**
- في ص5 يمتد على سطر واحد بنحو 1200px، فيه خمسة أزرار وصندوق الإجمالي وثلاث قيم [استنتاج من نسب الصورة].
- على سطر واحد يحتاج محتوىً ≥ نحو 1210px. يتحقق ذلك بكامل النافذة على 1366 (1326). على 1280 (1240) هو على الحد. وبجوار القائمة لا يتحقق في أي قياس. وقد صمّمته المعاينة أصلاً ليلتف إلى سطرين.

### أ-4 هل يستجيب النموذج لتغيّر عرض الحاوية؟ ومواضع الخطأ

- **نعم من حيث المبدأ** [قرأت]:
  - كل نقاط الانكسار في `lib/presentation/invoice_form_picpos/` تُقرأ من `LayoutBuilder`: الحاوية (`c.maxWidth`) في [picpos_invoice_layout.dart:28-30](<../../lib/presentation/invoice_form_picpos/picpos_invoice_layout.dart#L28-L30>) و[picpos_invoice_form.dart:967-973](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L967-L973>).
  - بحثت عن `MediaQuery` في المجلد كله فلم أجد شيئاً.
  - النتيجة: لا يستعمل حجم النافذة بدل قيود الحاوية، ولن يخطئ بسبب وجود الشريط.
  - [استنتاج] لو نُقل إلى منطقة المحتوى: تحريك عرض القائمة خلال 200ms يعيد التخطيط في كل إطار، وقد يقفز عدد أعمدة الترويسة بين 4 و3 أثناء الحركة. هذا مقبول.
- **مواضع قد تخطئ أو هشّة، بصرف النظر عن الشريط:**
  1. **المعاينة تقرأ عرض الإطار** (`S.w<1100`، `index.html:569`). عند التنفيذ يجب أن تُقرأ قيود الحاوية بـ`LayoutBuilder` كالكود الحالي، لا `MediaQuery.sizeOf`. وإلا أخطأت نقطة 1100 بمقدار عرض الشريط (200) إن نُقل النموذج يوماً إلى منطقة المحتوى [استنتاج].
  2. **صف الإضافة السريعة الحالي يفيض عند عرض 1000** بحسب تعليق الاختبار [picpos_invoice_lines_composition_test.dart:47-49](<../../test/widget/picpos_invoice_lines_composition_test.dart#L47-L49>) [قرأت]. يقع العرض 1024 (محتوى 984) في هذا النطاق تقريباً، ولم يُختبر [استنتاج]. التصميم الجديد يستبدل هذا الصف، فيجب ألا يرث عرضاً ثابتاً: مربع الكمية `width: 112` في [picpos_invoice_lines.dart:228](<../../lib/presentation/invoice_form_picpos/picpos_invoice_lines.dart#L228>).
  3. **خلايا الترويسة بارتفاع ثابت 72** ([picpos_invoice_form.dart:978](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L978>)). تُقصّ مع تكبير الخط، والمعاينة تعالج ذلك بارتفاع يتبع المحتوى.
  4. **جدول البنود** ارتفاعه محصور بين 200 و420 ([picpos_invoice_layout.dart:17-20](<../../lib/presentation/invoice_form_picpos/picpos_invoice_layout.dart#L17-L20>))، ولا عرض أدنى له ولا تمرير أفقي. أعمدته مرنة بنسب ([picpos_invoice_lines.dart:5-29](<../../lib/presentation/invoice_form_picpos/picpos_invoice_lines.dart#L5-L29>)، قرأها الوكيل). عمودا الخصم والكمية بمبدّليهما يحتاجان عرضاً أدنى ثابتاً (132 و146 في المعاينة)، فيلزم `minWidth` مع تمرير أفقي أو بطاقات تحت نحو 900 [استنتاج].
  5. **مسار المشتريات الخارجية** يضع لوحة المستند فوق النموذج، فيأكل ارتفاعاً إضافياً لم يُحسب في أي قياس.

### أ-5 الاختبارات الحالية

[قرأت] كل اختبارات النموذج تركّبه وحده داخل `MaterialApp(home: Scaffold(body: PicPosInvoiceForm))`، **بلا `AppShell` ولا شريط جانبي**، وبـ`devicePixelRatio = 1`:

| الاختبار | القياسات |
|---|---|
| [picpos_invoice_form_test.dart:54](<../../test/widget/picpos_invoice_form_test.dart#L54>) | 1440×900 |
| [picpos_invoice_form_real_font_overflow_test.dart:150](<../../test/widget/picpos_invoice_form_real_font_overflow_test.dart#L150>) | 1366×768 و1600×900 و1920×1080. النمطان، والاتجاهان، والسمتان، بالخط الحقيقي |
| [picpos_invoice_form_redesign_c1_test.dart:57](<../../test/widget/picpos_invoice_form_redesign_c1_test.dart#L57>) | 1366×768 |
| [picpos_invoice_lines_composition_test.dart:43-62](<../../test/widget/picpos_invoice_lines_composition_test.dart#L43-L62>) | العروض 1600/1200/1000/980/820 بارتفاع 900 |
| [picpos_invoice_one_time_customer_test.dart:34](<../../test/widget/picpos_invoice_one_time_customer_test.dart#L34>) | 1440×900 |
| [sidebar_header_layout_test.dart](<../../test/widget/sidebar_header_layout_test.dart>) | يركّب `AppShell` بمحتوى فارغ. لا يضع النموذج داخله (قراءة الوكيل) |

**ما لا يغطيه أي اختبار** [قرأت نتيجة البحث: لا `textScaler` ولا `textScaleFactor` في ملفات النموذج]:
- تكبير الخط.
- العرضان 1280 و1024 للنموذج كاملاً.
- النموذج بجوار الشريط الجانبي.
- الارتفاع 720.

خطة S5.3 في الخارطة تضيف 1280×720 والمقياس 1.3، وكلاهما بكامل النافذة.

### أ-6 التقييم والتوصية

**هل `Dialog.fullscreen` أو `showGeneralDialog` بكامل النافذة مناسب للفاتورة؟ نعم، وهو ما يفعله الكود الآن. الأسباب:**
1. ص5 ترسم الفاتورة **بلا قائمة جانبية**. ص6–8 (طلب البيع وإذن التسليم وعرض السعر) ترسم القائمة. فالـPDF نفسه يميّز الفاتورة [قرأت الصورتين].
2. بجوار قائمة عرضها 200px لا يتسع التصميم الجديد إلا على 1366. على 1280 تسقط الترويسة إلى ثلاثة أعمدة بصفوف ملتفة، فيهبط الجدول تحت الطيّ على 768. وعلى 1024 لا يتسع الجدول أصلاً (الجدول في أ-3).
3. لا يوجد زر «طي» يقلّص القائمة إلى 56px. زر «إخفاء» الموجود يسقط رفع الصلاحية، ولا يعيده غير المدير إلا بكلمة مرور. فالاعتماد عليه لـ«توسيع» الفاتورة يكسر سير الكاشير وعمليات المدير المرفوعة [قرأت: app_shell.dart:1231-1249 و:274-319].
4. الكود والاختبارات الحالية كلها مبنية على كامل النافذة، فلا عمل إضافي ولا مخاطرة.

**الثمن والتحفظات:**
- أثناء الفاتورة تختفي الشرائط العلوية (`ShellBanners` و`MirrorStatusStrip`)، وفيها تنبيهات العمل دون اتصال والأمان. هذا قائم اليوم، وأذكره ليُعرف [استنتاج].
- لا حاجة إلى تحويل `showGeneralDialog` إلى `Dialog.fullscreen`. الأثر واحد، والتحويل يضيف نمطاً ثانياً بلا فائدة.

**الحد الأدنى للعرض المتاح وما يكفي التصميم الجديد** (بكامل النافذة، والعرض بعد الحشوة):

| العرض | الترويسة | الجدول | الشريط السفلي | الحكم |
|---|---|---|---|---|
| 1366 (1326) | 6+5 على صفّين | 9 أعمدة دون تمرير، حتى بخط 1.3 | سطر واحد للأزرار والقيم + صف خصم الفاتورة والاستحقاق | يكفي كما في ص5 |
| 1280 (1240) | 6+5 | دون تمرير | قد يلتف | يكفي بالتفاف بسيط |
| 1024 (984) | 3 أعمدة | دون تمرير بخط 1.0، وبتمرير أفقي بخط 1.3 | 2–3 أسطر | **الحد الأدنى المقبول** |
| أقل من نحو 960 | — | — | — | يحتاج تمريراً أفقياً للجدول أو بطاقات للأسطر، كما اقترحت المعاينة |

**ما يتغيّر على المعاينة إن اعتُمدت التوصية:** لا شيء جوهري، فهي مرسومة أصلاً بلا قائمة. يبقى أمران:
- تثبيت أن نقاط انكسارها تُقاس بعرض النموذج لا النافذة.
- تعريف أيقونة «ملء الشاشة» في شريط الأصناف (ص5)، لأن النافذة ممتلئة أصلاً. أقترح أن تطوي الترويسة لتكبير جدول الأصناف، وتعيدها بنقرة ثانية. وإلا فلتُحذف.

**البديل إن أراد المالك بقاء القائمة ظاهرة (تناسقاً مع ص6–8):** يلزم كل ما يلي:
1. فتح النموذج كمسار على `appShellNestedNavigatorKey` أو كتبويب، لا على الملّاح الجذري.
2. إضافة زر طي حقيقي (200↔56) منفصل عن «إخفاء» وعن رفع الصلاحية. القيمة 56 موجودة في الكود ولا ينقصها إلا الزر وحالة محفوظة.
3. قبول ثلاثة أعمدة للترويسة على 1280 وما دونه، وتمرير أفقي للجدول تحت نحو 1100 لعرض النافذة.
4. اختبارات widget تركّب النموذج داخل `AppShell` أو بعرض النافذة ناقص 200 و56، عند 1366 و1280 و1024 مع تبديل الطي.

الحجم التقديري: 1–1.5 جلسة إضافية فوق المرحلة 5 [استنتاج].

---

## ب) مقارنة افتراضات المعاينة بالكود

### ب-1 حساب خصم الفاتورة والضريبة والإجمالي — **يتعارض جزئياً، وكشف عيباً قائماً في الكود**

**ما يعرضه النموذج اليوم** [قرأت] من `PicPosInvoiceTotals` في [picpos_invoice_draft.dart:313-335](<../../lib/domain/models/picpos_invoice_draft.dart#L313-L335>) و[:426-433](<../../lib/domain/models/picpos_invoice_draft.dart#L426-L433>):
- ضريبة السطر على صافي السطر بعد خصم السطر.
- ثم `net = subtotal + tax − (headerDiscount + lineDiscount)`. أي أن **خصم الفاتورة يُطرح بعد الضريبة ولا يخفّضها**.
- يثبّت ذلك اختبار الوحدة [picpos_invoice_draft_test.dart:149-157](<../../test/unit/picpos_invoice_draft_test.dart#L149-L157>): سطر 2×50 بضريبة 14% وخصم فاتورة 10 يعطي **104**.

**ما يحفظه المحرك** [قرأت]:
- مسار حفظ A4 للمبيعات يحوّل مبلغ الخصم إلى نسبة من المجموع الفرعي ويرسلها في `SaleRequest.discountPercent` ([sales_invoice_save_edit.dart:240-265](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart#L240-L265>)).
- المنسّق يستدعي `FinancialUtils.calculateInvoiceTotals` ([sales_transaction_orchestrator.dart:701-714](<../../lib/data/repositories/sales_transaction_orchestrator.dart#L701-L714>)). هذه الدالة:
  - تطرح خصوم الأسطر أولاً.
  - تطبّق خصم الفاتورة على الباقي.
  - توزّعه نسبياً على الأسطر (الباقي للسطر الأكبر).
  - تحسب الضريبة على كل سطر بعد الخصمين.
  - ([financial_utils.dart:167-222](<../../lib/core/utils/financial_utils.dart#L167-L222>)).
- **إذن قاعدة النظام: الخصم قبل الضريبة، والضريبة تتناسب معه، وJOD بثلاث خانات** عبر `FinancialUtils.round` (قرأها الوكيل، `financial_utils.dart:62-66`).
- المشتريات تتبع القاعدة نفسها في التوزيع: `resolvePurchaseLineNets` ([purchase_line_discount.dart:42-94](<../../lib/domain/models/purchase_line_discount.dart#L42-L94>)). لم أتتبع هل يعيد مسار حفظ المشتريات حساب الضريبة على الصافي الموزَّع.

**[استنتاج] العيب القائم:**
- المثال السابق يُحفظ (100−10)×1.14 = **102.600**، بينما شاشة الفاتورة **ومعاينة A4** تعرضان 104.000.
- الفرق = خصم الفاتورة × نسبة الضريبة.
- تعليق [sales_invoice_save_edit.dart:234-239](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart#L234-L239>) يدّعي أن «المحفوظ يطابق ما رآه الكاشير». هذا صحيح بلا ضريبة فقط.
- يحتاج اختبار تكامل يحفظ فاتورة A4 بضريبة وخصم فاتورة ويقارن `total` المحفوظ بالمعروض.

**«خصم الرأس يشمل خصوم الأسطر»** [قرأت]:
- نعم في التخزين: `invoice.discount` = خصم الحقل + خصوم الأسطر ([picpos_invoice_draft.dart:186-190](<../../lib/domain/models/picpos_invoice_draft.dart#L186-L190>)).
- الخادم يستخرج الجزء الخاص بالفاتورة بطرح خصوم الأسطر بحد أدنى صفر ([server_invoice_math.dart:63-67](<../../lib/services/api/server_invoice_math.dart#L63-L67>)، قرأها الوكيل).
- وهذا ما أعاد إليه إصلاح DEFECT-093 مسار الهاتف: `discountIncludesLines: true` في الإنشاء فقط ([defects_register.md:744-748](<defects_register.md#L744>)).

**المعاينة** [قرأت `calc`، index.html:407-419]:
- خصم الفاتورة على المجموع بعد خصم الأسطر، والضريبة × المعامل.
- **يطابق المحرك** في حالتين: «شامل الضريبة»، وخصم النسبة.
- **يخالف المحرك** في حالة «غير شامل» مع خصم بالقيمة: يطبّق القيمة على مجموع شامل للضريبة (`base += b + t`)، فينقص الإجمالي بالقيمة نفسها لا بالقيمة × (1+نسبة الضريبة).
- أي أن المعاينة ورثت دلالة الشاشة الحالية الخاطئة في هذه الحالة.

**التصنيف:** يتعارض في حالة «غير شامل + قيمة»، ومتوافق في غيرها. ويحتاج تغييراً في الكود: العرض يُحسب بقاعدة المحرك نفسها، ويُحدَّث الاختبار السابق. الحجم صغير إلى متوسط، ومخاطرته مالية.

**تنبيه للتنفيذ:**
- عند وصل خصم السطر للمبيعات (ب-2)، يجب ألا يُحوَّل `discountTotal` كله إلى نسبة رأس كما في :240-241.
- السبب: سيُطرح خصم السطر مرتين، وهو نمط DEFECT-093 نفسه.
- الحل: يُرسل الجزء الخاص بالفاتورة فقط، أو يُستعمل `invoiceDiscountAmount` ([sales_repository.dart:440](<../../lib/domain/repositories/sales_repository.dart#L440>)).

### ب-2 خصم السطر نسبة أو قيمة — **يحتاج تغييراً في الكود (متوسط)، بلا مخطط**

**ما يخزّنه النظام** [قرأت]:
- `SalesInvoiceItems.discount` عمود واحد ([sales_purchase_tables.dart:432](<../../lib/data/database/tables/sales_purchase_tables.dart#L432>))، يُقرأ **نسبةً**: `CartItemEntity.discountPercent` في [line_discount.dart:1-6](<../../lib/domain/models/line_discount.dart#L1-L6>) والمنسّق في :683-687.
- `PurchaseInvoiceItems.discount` ([:249](<../../lib/data/database/tables/sales_purchase_tables.dart#L249>)) يُخزَّن **مبلغاً** ([picpos_invoice_draft.dart:288-291](<../../lib/domain/models/picpos_invoice_draft.dart#L288-L291>)).
- لا عمودا `discount_percent` و`discount_amount` منفصلان. وفي PostgreSQL للخادم عمود `discount` واحد (قراءة الوكيل، `server/lib/src/db/migrations.dart:279`).

**ما تعرضه الواجهة اليوم** [قرأت]:
- عمود الخصم يظهر للمشتريات فقط: `supportsLineDiscount => purchase` في [picpos_invoice_draft.dart:42](<../../lib/domain/models/picpos_invoice_draft.dart#L42>).
- فيه مبدّل ¤/% يحوّل النسبة إلى مبلغ ([picpos_line_discount_field.dart:62-72](<../../lib/presentation/invoice_form_picpos/picpos_line_discount_field.dart#L62-L72>) و[:102-114](<../../lib/presentation/invoice_form_picpos/picpos_line_discount_field.dart#L102-L114>)).
- مسار حفظ المبيعات لا يمرّر خصم السطر أصلاً: `CartItemEntity` بلا `discountPercent` في [sales_invoice_save_edit.dart:215-229](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart#L215-L229>).

**ما يلزم:**
- للمبيعات يوجد تحويل قيمة→نسبة جاهز بلا تقريب: `lineDiscountPercentFromAmount` ([line_discount.dart:27-44](<../../lib/domain/models/line_discount.dart#L27-L44>)). للمشتريات: `lineDiscountAmountFromPercentInput` (:65-72).
- الحارس يفرض صلاحية `pos_discount` وسقفاً (`server_price_discount_guard.dart`)، ومسار A4 فيه أصلاً إعادة المحاولة بموافقة مسؤول ([sale_approval_retry.dart:14-33](<../../lib/presentation/shared_widgets/sale_approval_retry.dart#L14-L33>)).
- خصم الفاتورة بالنسبة: `SaleRequest` يقبل `discountPercent` و`invoiceDiscountAmount` معاً ([sales_repository.dart:439-440](<../../lib/domain/repositories/sales_repository.dart#L439-L440>)). اليوم يُدخَل مبلغاً فقط ([picpos_invoice_money.dart:351-370](<../../lib/presentation/invoice_form_picpos/picpos_invoice_money.dart#L351-L370>)).

**الواجهة الجديدة تصلح** بشرط واحد: ما يُخزَّن يبقى نسبة للمبيعات ومبلغاً للمشتريات، والمبدّل للعرض فقط. هذا مع التنبيه في ب-1 عن الحساب المزدوج.

### ب-3 المسح الضوئي من أي حقل — **يحتاج تغييراً في الكود (متوسط، نحو جلسة مع اختبارات)**

**البيع السريع اليوم** [قرأت]:
- الالتقاط العام موجود في البيع السريع وحده: `HardwareKeyboard.instance.addHandler(_captureScannerKey)` في [pos_barcode_input.dart:65](<../../lib/presentation/pos/widgets/pos_barcode_input.dart#L65>).
- `BarcodeBurstAssembler` يفصل الرشقات بفجوة خمول 80ms، ويشترط 4 محارف أو أكثر ([barcode_burst_assembler.dart:6](<../../packages/picpos_api_client/lib/src/barcode_burst_assembler.dart#L6>) و[:41](<../../packages/picpos_api_client/lib/src/barcode_burst_assembler.dart#L41>)).
- اللاحقة Enter أو NumpadEnter أو Tab، أو محرف CR/LF/Tab يقع في الحقل ([pos_barcode_input.dart:58](<../../lib/presentation/pos/widgets/pos_barcode_input.dart#L58>) و[:130-133](<../../lib/presentation/pos/widgets/pos_barcode_input.dart#L130-L133>)). لا معالجة لبادئة.
- **وهو يتعمّد عدم الالتقاط حين يكون التركيز في حقل نص آخر** (`_canCapture` في [:83-91](<../../lib/presentation/pos/widgets/pos_barcode_input.dart#L83-L91>)) حتى لا يفسد الكتابة.
- توجد أيضاً `KeyboardWedgeBuffer` (60ms، و3 محارف أو أكثر) في `packages/picpos_device/lib/src/scan/scanner_input.dart:13`. قرأها الوكيل، ولم أتتبع مستعمليها.

**فاتورة A4 اليوم** [قرأت]:
- لا التقاط عاماً. حقل البحث الموحّد المركَّز هو وحده المدخل ([picpos_invoice_lines.dart:180-189](<../../lib/presentation/invoice_form_picpos/picpos_invoice_lines.dart#L180-L189>)).
- Enter يضيف عند تطابق الباركود حرفياً، ثم الاسم حرفياً، وإلا فتح المنتقي (:325-346).
- F2 يركّز البحث، وF9 يحفظ ([picpos_invoice_form.dart:696-701](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L696-L701>)).
- بعد الإضافة يعود التركيز إلى حقل البحث، ويُدمج الصنف المكرر في سطره ([picpos_invoice_form.dart:489-524](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L489-L524>)).

**ما يلزم لالتقاط المسح من أي حقل دون إفساد الكتابة** [استنتاج تصميمي]:
1. معالج `HardwareKeyboard` على مستوى النموذج يعمل مهما كان التركيز، مع حد سرعة أضيق من 80ms بين المفاتيح. 80ms يلتقط كتابة بشرية سريعة لأربعة أرقام في حقل الكمية؛ الأنسب نحو 25–35ms بين المحارف، مع طول أدنى 6 محارف ولاحقة Enter أو Tab إلزامية.
2. **استرجاع نص الحقل**: لا يُعرف أن الرشقة ماسح إلا بعد محرفين أو ثلاثة، وتكون قد وقعت في الحقل المركَّز (الكمية أو الملاحظات). لذلك تُحفظ قيمة الحقل لحظة أول محرف، وتُستعاد عند تأكيد الرشقة. هذا ممكن لأن النموذج يملك متحكمات حقوله.
3. **البديل الأمتن:** بادئة يبرمجها الماسح (مفتاح وظيفي غير مستعمل) تجعل الالتقاط حتمياً. هذا يحتاج إعداد الماسح عند العميل.
4. الدالة الواحدة لـ«آخر إضافة» (قرار المالك أ) يجب أن تعالج **الدمج**: الصنف المكرر يزيد كمية سطره ولا يُلحق سطراً، فيُؤشَّر السطر القائم لا سطر جديد.

**قرار المالك يتطلب الالتقاط من أي حقل**، وهذا شرط مسبق لنقل التركيز إلى «الكمية» بعد الإضافة. بدونه يدخل المسح التالي في حقل الكمية، كما نبّهت المعاينة في سؤالها 2.

### ب-4 «تاريخ الاستحقاق» و«خصم على الفاتورة» في الشريط السفلي

**خصم على الفاتورة** — نقله **متوافق** (عرض فقط):
- [قرأت] حقل مبلغ في بطاقة الدفع ([picpos_invoice_money.dart:351-370](<../../lib/presentation/invoice_form_picpos/picpos_invoice_money.dart#L351-L370>))، ويُقرأ في [picpos_invoice_form.dart:460-461](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L460-L461>).
- إضافة مبدّل % تحتاج تغييراً صغيراً (ب-2).

**تاريخ الاستحقاق** — **يتعارض**:
- [قرأت] هو **مرآة مشتقة مقفلة بقرار مالك سابق (2026-09-18)** ([picpos_invoice_money.dart:419-429](<../../lib/presentation/invoice_form_picpos/picpos_invoice_money.dart#L419-L429>)).
- يُحسب من مهلة الطرف بالدالة نفسها التي يختم بها `PartyDao` وقت الحفظ ([picpos_invoice_form.dart:472-482](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L472-L482>)).
- `onSave` لا يحمل تاريخ استحقاق أصلاً ([sales_invoice_dialogs.dart:726-745](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L726-L745>)).
- عمود `dueDate` لقطة موجودة ([sales_purchase_tables.dart:298-308](<../../lib/data/database/tables/sales_purchase_tables.dart#L298-L308>)).

المعاينة جعلته حقل تاريخ قابلاً للكتابة («يُرفض إن سبق تاريخ الفاتورة»). جعله قابلاً للكتابة يحتاج تمريره عبر `onSave` و`SaleRequest` والمنسّق مع تجاوز الاشتقاق، أي تغييراً متوسطاً بلا مخطط، ويناقض قراراً سابقاً. **المقترح:** يبقى للقراءة في الشريط، ويُكتب «بلا مهلة متفقة» حين لا مهلة.

### ب-5 تثبيت المستودع ومركز الكلفة على الفرع — **يحتاج تغييراً في الكود (متوسط)، بلا مخطط**

**اليوم** [قرأت]:
- المخزن ومركز الكلفة يُختاران بحوار `_pick` ([picpos_invoice_form.dart:873-909](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L873-L909>)).
- الفرع مقفل ويتبع المخزن (:849-872).
- يُختار مخزن مسبقاً فقط إن كان وحيداً ([sales_invoice_dialogs.dart:721](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L721>)).
- الحصر **بفرع الجهاز لا بنطاق المستخدم**، وفي وضع العميل فقط ([sales_invoice_dialogs.dart:486-494](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L486-L494>)). وإن لم يطابق شيء تعود القائمة كاملة ([warehouse_branch_scope.dart:29-38](<../../lib/domain/models/warehouse_branch_scope.dart#L29-L38>)).
- على المضيف تظهر كل المخازن، ومراكز الكلفة بلا حصر.
- الحاجز الوحيد بنطاق المستخدم وقت الحفظ: رفض النطاق الفارغ ([sales_invoice_save_edit.dart:199-206](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart#L199-L206>)).

**ما يتيح الاشتقاق بلا مخطط** [قرأت]: `Branches.costCenterId` و`Warehouses.isDefault` و`Warehouses.costCenterId` ([inventory_tables.dart:32](<../../lib/data/database/tables/inventory_tables.dart#L32>) و[:51-54](<../../lib/data/database/tables/inventory_tables.dart#L51-L54>)). ملاحظة: `isDefault` علَم عام لا مقيّد بفرع.

**DEFECT-094** [قرأت، [defects_register.md:756-761](<defects_register.md#L756>)]:
- يخص مسار الهاتف M1 لا فاتورة A4.
- الإصلاح: أول مستودع مسموح بترتيب `id`، ويُحترم المستودع المرسل إن كان في النطاق.
- باقٍ مفتوحاً: طلب بلا `warehouseId` لصنف في مستودع غير افتراضي يعيد 500.
- الدرس للتنفيذ: الاشتقاق يجب أن يكون حتمياً وموحّداً مع قاعدة M1.

**المدير العام بلا فرع:**
- [قرأت] في M1 النطاق `null` = رفض ([api_routes_m1_pos.dart:46-49](<../../lib/services/api/routes/api_routes_m1_pos.dart#L46-L49>)، قراءة الوكيل).
- [استنتاج] في A4 على المضيف لا فرع واحد يُشتق منه، فالقفل مستحيل.
- **الافتراض المقترح:** يُقفل المخزن فقط حين يتعيّن فرع واحد (فرع الجهاز في وضع العميل، أو مستخدم مسنَد لفرع واحد)، ويُختار له مخزن الفرع الافتراضي أو الأدنى `id`. وإلا يبقى منتقي المخزن محصوراً في فروع نطاق المستخدم. ومركز الكلفة يُشتق دائماً من المخزن ثم الفرع، للقراءة.
- خطة الخارطة S5.1 تذكر اختبار «المدير بلا فرع» ولا تحدد السلوك. هذا الافتراض يحدده.

### ب-6 «البائع/المندوب» — **متوافق للبائع؛ إظهار «المندوب» بحسب المصدر يحتاج مخطط 201**

**المخطط المحلي** [قرأت]:
- `SalesInvoices` فيه `userId` إلزامي ([sales_purchase_tables.dart:295](<../../lib/data/database/tables/sales_purchase_tables.dart#L295>)).
- لا `sold_by` ولا `rep_id` ولا عمود مصدر أو قناة أو طرفية (الجدول كله في :286-422).
- `adhocCustomerName` و`adhocCustomerPhone` موجودان (:405-406).
- الخادم المنفصل في `server/` فيه `rep_employee_id` و`source` (قراءة الوكيل، `migrations.dart:254-267`). لكنه ليس الجدول المحلي الذي تقرأ منه الشاشة.

**الشاشة اليوم** [قرأت]: تعرض «البائع» = `displayName` للمستخدم الحالي ([sales_invoice_dialogs.dart:720](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L720>) و[picpos_invoice_form.dart:840-848](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L840-L848>)). وفي المشتريات يحل محله «رقم فاتورة المورد» (:838-839)، فقرار «المشتريات لا تُظهر المُصدِر» **متوافق**.

**فاتورة الهاتف** [قرأت]:
- مسار M1 يختم `userId` من الجلسة، أي حساب المندوب نفسه، ويتجاهل ما يرسله الهاتف ([api_routes_m1_pos.dart:406-412](<../../lib/services/api/routes/api_routes_m1_pos.dart#L406-L412>)).
- يتحقق من `terminalId` (:416-424)، ولا عمود يحفظه على الفاتورة.
- مسارات التوزيع تربط المندوب بـ`Employees` ([distribution_tables.dart:8-13](<../../lib/data/database/tables/distribution_tables.dart#L8-L13>)). `Employees` بلا `userId` ([hr_tables.dart:7-22](<../../lib/data/database/tables/hr_tables.dart#L7-L22>)).

**[استنتاج] ما يمكن بلا مخطط وما يحتاجه:**
- **اسم المندوب على فاتورة الهاتف:** ممكن بلا مخطط، وهو اسم مستخدم `userId`.
- **التمييز «صدرت من الهاتف» مقابل «من النظام»:** غير ممكن بلا مخطط، لا عمود يميّزه. يلزم في 201 عمود `source` بجانب `sales_rep_id` المخطط ([company_requests_roadmap.md:559](<company_requests_roadmap.md#L559>))، أو اعتماد قاعدة «`sales_rep_id` غير فارغ = مندوب».
- **فاتورة المندوب لعميل نقدي** (قرار المالك: اسم العميل النقدي + اسم المندوب): الاسم من `adhocCustomerName`. لم أتحقق هل يقبل مسار M1 هذا الحقل.

**ملاحظة جوهرية** [استنتاج من أ-1]:
- نموذج الإنشاء A4 لا يُنشئ إلا فواتير النظام، فهو يُظهر «البائع» دائماً.
- حالة «المصدر = الهاتف» في لوحة المعاينة لا تُبلغ في نموذج الإنشاء. لا تظهر إلا حيث تُعرض فاتورة محفوظة: الطباعة والقوائم والتعديل، والتعديل نموذج قديم آخر.
- مطلوب أيضاً للطباعة: `printSalesInvoice` لا يقبل اسم بائع أو مندوب ([invoice_generator.dart:169-205](<../../lib/services/invoice_generator.dart#L169-L205>))، رغم أن المصيّر يدعم رمز `cashier_name` ([template_pdf_renderer.dart:434](<../../lib/services/printing/template_pdf_renderer.dart#L434>)). التغيير صغير.

### ب-7 منع الحفظ عند تجاوز حد الائتمان — **يتعارض مع سلوك قائم في ثلاث نقاط**

**[قرأت] الحارس الموحّد `enforceCreditLimit`** ([credit_limit_guard.dart:1-31](<../../lib/services/credit_limit_guard.dart#L1-L31>) و[:60-122](<../../lib/services/credit_limit_guard.dart#L60-L122>)):
- **`credit_limit = 0` يعني «بلا حد»** (:5 و:78). أما المعاينة فتعامل الصفر على أنه «آجل غير مسموح» وتمنع (`index.html:303` و`creditBlock`). **تعارض صريح.**
- السياسة إعداد قابل للتغيير: `credit_limit_policy` للعملاء و`supplier_credit_limit_policy` للموردين، وقيمها `block` (الافتراضي) أو `warn` أو `off`. وتظهر في بطاقة الإعدادات `credit_limit_policy_card.dart`. **أما المعاينة فتمنع منعاً مطلقاً بصرف النظر عن الإعداد. تعارض.**
- تحت `block` يمرّ حامل صلاحية `override_credit_limit` ويُسجَّل `credit_limit_override` (:116-121). **فالتجاوز بصلاحية موجود، والمعاينة تلغيه. تعارض.**
- الحارس يعمل في المنسّق قبل الحفظ ([sales_transaction_orchestrator.dart:826-836](<../../lib/data/repositories/sales_transaction_orchestrator.dart#L826-L836>))، وفي DAO المبيعات والتعديل والمشتريات (قراءة الوكيل).
- يصل المستخدمَ اليوم رسالةً منبثقة «خطأ: …» بعد الضغط ([sales_invoice_save_edit.dart:292-299](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart#L292-L299>)). النموذج لا يمنع مسبقاً، بل يعرض المؤشر فقط ([picpos_party_credit_line.dart:32-41](<../../lib/presentation/invoice_form_picpos/picpos_party_credit_line.dart#L32-L41>)).
- إعادة المحاولة بموافقة مسؤول تعالج أكواد `permission_denied` (الخصم والسعر) فقط، لا تجاوز الائتمان ([sale_approval_retry.dart:20-31](<../../lib/presentation/shared_widgets/sale_approval_retry.dart#L20-L31>)).
- المشتريات أيضاً قد تُمنع بسياسة الموردين، والمعاينة لا تذكر ذلك.

**الافتراض المقترح من الكود:** الواجهة تعكس الحارس حرفياً، فلا يُعطَّل زر الحفظ إلا عند اجتماع أربعة شروط:
1. السياسة `block`.
2. الحد أكبر من صفر.
3. الرصيد + المتبقي > الحد.
4. المستخدم **لا** يملك `override_credit_limit`.

وفي الحالات الأخرى:
- **حامل الصلاحية:** صندوق أصفر «سيُتجاوز الحد بصلاحيتك ويُسجَّل».
- **سياسة `warn`:** تحذير بلا منع.
- **الحد صفر:** لا قيد.

الحجم صغير إلى متوسط. يحتاج تمرير السياسة والصلاحية إلى النموذج. لا مخطط.

### ب-8 «شامل الضريبة» — **الإعداد موجود، لكن مسار A4 يتجاهله؛ يحتاج تغييراً**

**ما قرأته:**
- الإعداد `prices_include_tax` عام للشركة، ويُضبط في إعدادات البيع والتهيئة الأولى (قراءة الوكيل).
- يحترمه البيع السريع ([checkout_controller.dart:250](<../../lib/presentation/pos/providers/checkout_controller.dart#L250>) و[:290](<../../lib/presentation/pos/providers/checkout_controller.dart#L290>)).
- يحترمه مسار الهاتف ([api_routes_m1_pos.dart:322-326](<../../lib/services/api/routes/api_routes_m1_pos.dart#L322-L326>)).
- يحترمه مصالِح التعديل ([sales_invoice_edit_reconciler.dart:35](<../../lib/data/repositories/sales_invoice_edit_reconciler.dart#L35>)).

**ما يخالفه:**
- **مسار إنشاء A4 لا يمرّره.** `SaleRequest` في [sales_invoice_save_edit.dart:255-270](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart#L255-L270>) بلا `pricesIncludeTax`، وافتراضيه `false` ([sales_repository.dart:445](<../../lib/domain/repositories/sales_repository.dart#L445>)).
- النموذج يضيف الضريبة فوق السعر دائماً ([picpos_invoice_draft.dart:328-330](<../../lib/domain/models/picpos_invoice_draft.dart#L328-L330>) و[:433](<../../lib/domain/models/picpos_invoice_draft.dart#L433>)).

**دليل الخارطة مضلِّل:** دليلها على «الإعداد يقرأه محرك الحساب ✔» هو `sales_invoice_save_edit.dart:413-414` (`company_requests_roadmap.md:99`). لكن هذين السطرين داخل `_editInvoice`، وهو حوار التعديل القديم، لا مسار الإنشاء.

**[استنتاج]:**
1. لشركة إعدادها «شامل»: الفاتورة A4 تُحسب وتُحفظ «غير شاملة».
2. وتعديلها لاحقاً يعيد حسابها «شاملة»، فيتغير إجماليها.
3. خانة «الضريبة: شامل الضريبة» في الترويسة ستقول ما لا يفعله الحساب.

**التصنيف:** يحتاج تغييراً في الكود قبل عرض الخانة: تمرير الإعداد في `SaleRequest` وفي حساب العرض. الحجم صغير، لكن المخاطرة مالية لأنه يغيّر إجماليات شركات الإعداد «شامل»، فهو سؤال للمالك (القائمة الأخيرة). المعاينة تفترض الحساب الصحيح.

**تابع:** عمود «ضريبة %» في المعاينة قابل للكتابة لكل سطر (`index.html:509` و`:722`). الكود يشتق النسبة من الصنف والإعفاء (`effectiveItemTaxRate` في [picpos_invoice_form.dart:499-514](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L499-L514>))، ولا يسمح إلا بتشغيلها وإطفائها. نسبة حرة لكل سطر تتعارض مع الامتثال الضريبي. **المقترح:** للقراءة. ثم إن «مجموع الضريبة (16%)» لا يصح بنسبة ثابتة حين تختلط أسطر معفاة.

### ب-9 رقم الفاتورة «يُولَّد تلقائياً» — **متوافق**

[قرأت]:
- النص `tr('يُولَّد تلقائياً')` في [sales_invoice_dialogs.dart:719](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L719>)، وحقل مقفل في [picpos_invoice_form.dart:828-837](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L828-L837>).
- الرقم يولَّد داخل معاملة الحفظ (التعليق في [sales_invoice_dialogs.dart:771-776](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L771-L776>)).
- لا رقم متوقع اليوم.

### ب-10 «حفظ مسودة» وحالات الفاتورة — **متوافق مع تحفّظين**

[قرأت]:
- «حفظ مسودة (عرض سعر)» يستدعي `_saveDraft` ([picpos_invoice_form.dart:645-670](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L645-L670>))، فيُحفظ **عرض سعر** برقم `Q-<millis>` (قراءة الوكيل، `sales_invoice_save_edit.dart:46-48`).
- لا يطلب مخزناً ولا عميلاً، بل سطراً واحداً.
- حالات الفاتورة: `pending` و`completed` و`returned` و`booked` ([sales_purchase_tables.dart:382-384](<../../lib/data/database/tables/sales_purchase_tables.dart#L382-L384>)). **لا مسودة فاتورة حقيقية.**
- المشتريات بلا مسودة ([picpos_invoice_layout.dart:10-11](<../../lib/presentation/invoice_form_picpos/picpos_invoice_layout.dart#L10-L11>))، فقرار المالك 5 **متوافق**.

**التحفظان:**
1. **شارة «مسودة» في الرأس توحي بحالة لا وجود لها.** الصحيح: «جديدة» أو «غير محفوظة».
2. **إعادة فتح «المسودة» تفتح النموذج القديم** `SalesInvoiceForm` ([sales_invoice_dialogs.dart:522-531](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L522-L531>)). فالمستخدم يحفظ في التصميم الجديد ثم يعود إلى القديم.

بقاء «حفظ مسودة» متاحاً عند تجاوز الائتمان متسق، لأن عرض السعر لا يمرّ بالحارس [استنتاج].

### ب-11 «طباعة (A4)» = معاينة بلا حفظ — **متوافق، مع عيب في طباعة الفاتورة المحفوظة (صغير)**

**المعاينة اليوم** [قرأت]:
- `_previewA4` ([picpos_invoice_form.dart:615-643](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L615-L643>)) يمرّر قيم الشاشة إلى `previewSalesInvoiceA4`.
- العنوان «معاينة فاتورة مبيعات — غير محفوظة»، والرقم «—»، وبلا حفظ ولا سجل ([printing_service.dart:88-121](<../../lib/services/printing_service.dart#L88-L121>)).
- يرفض المعاينة بلا أسطر (:619-622). أما المعاينة الجديدة فتقول «لا تتحقق من الحقول»، فهذا فرق طفيف يُبقى عليه.
- **ترث المعاينة عيب ب-1:** تعرض إجمالي الشاشة لا إجمالي المحرك.

**هاتف العميل:**
- يصل إلى **المعاينة** ([sales_invoice_dialogs.dart:800-802](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L800-L802>)).
- لا يصل إلى **طباعة الفاتورة المحفوظة**: `printSalesInvoiceA4` لا يمرّر `customerPhone` ([printing_service.dart:141-171](<../../lib/services/printing_service.dart#L141-L171>)).
- هذا رغم أن بيانات الطباعة تحمله، بما فيه هاتف العميل النقدي لمرة واحدة ([sales_repository_print_data.dart:134-165](<../../lib/data/repositories/sales_repository_print_data.dart#L134-L165>))، وأن قالب A4 الافتراضي فيه عنصر `customer_phone` ظاهر ([a4_sales_tax_invoice.json:217-221](<../../invoice_templates/a4_sales_tax_invoice.json>)).

**الحجم:**
- سطر واحد: `customerPhone: printData.customerPhone`.
- اختبار يتحقق من ظهور الهاتف.
- تحديث متوقع لـ`printing_characterization_test`، والخارطة تتوقعه (`company_requests_roadmap.md:513`).
- لم أتحقق أي قالب مربوط فعلاً على تنصيبة بعينها.

### ب-12 افتراضات أخرى في المعاينة

| الافتراض | الكود | التصنيف |
|---|---|---|
| مشتريات: «السعر قابل للتعديل» (`index.html:284`) | التعديل مشروط بصلاحية `purchasesCostEdit` ([purchases_picpos_crud.dart:252](<../../lib/presentation/purchases_picpos/screens/purchases_picpos_crud.dart#L252>)) [قرأت] | **يتعارض.** يبقى بالصلاحية. والمعاينة تعرض الحالتين |
| «طريقة الدفع = نقدي تختار العميل النقدي تلقائياً» (جدول أ) | الكود يختار العميل النقدي فقط في فاتورة جديدة بلا طرف ([picpos_invoice_cash_rules.dart:31-41](<../../lib/presentation/invoice_form_picpos/picpos_invoice_cash_rules.dart#L31-L41>)). واختيار العميل النقدي يحوّل «آجل» إلى «نقدي» (:55-68) [قرأت]. وكود المعاينة نفسه لا يغيّر العميل عند تغيير طريقة الدفع (`index.html:712`) | متوافق سلوكاً. **صياغة الجدول تحتاج تصحيحاً**: البيع النقدي لعميل مسجَّل مسموح |
| «آجل» معطّل للعميل النقدي | `_creditBlocked` (:27-29)، ويطابقه `SaleCreditPartyGuard` في الخادم (التعليق :5-6) [قرأت] | متوافق |
| «رقم طلب البيع» يمتلئ عند التحويل | تحويل الطلب إلى فاتورة يجري في DAO بلا نموذج (`sales_orders_screen.dart:277`، قراءة الوكيل). ولا عمود يربط الفاتورة بالطلب قبل 201 (`company_requests_roadmap.md:559`) [قرأت] | يتطلب مخططاً (201). حتى ذلك الحين تبقى الخانة «—» دائماً في نموذج الإنشاء |
| «المندوب» حقل اختيار في ص5 («اختر المندوب») | المعاينة جعلته للقراءة بقرار المالك 6. والخارطة جعلته اختياراً في S6C.4 (`company_requests_roadmap.md:94`) | غير محدد بين المصدرين. **قرار المالك 6 يحكم**، وتُحدَّث الخارطة |
| أخطاء التحقق تحت الحقل نفسه | اليوم `SnackBar` واحد ([picpos_invoice_form.dart:672-684](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L672-L684>)) [قرأت] | تغيير متوسط في الواجهة. الـPDF صامت |
| صفّان فارغان لا يُحفظان | غير موجود اليوم. في S5.2 بحارس تصفية | تغيير مخطَّط في الخارطة |
| الصف الفارغ والسطر المكرر | الكود يدمج المكرر في سطره (ب-3) | يحتاج تحديد سلوك «آخر إضافة» عند الدمج |

---

## جدول التصنيف المختصر

| # | البند | التصنيف | الحجم |
|---|---|---|---|
| 1 | خصم الفاتورة والضريبة | يتعارض في حالة «غير شامل + قيمة»، وعيب قائم بين العرض والحفظ | صغير–متوسط، مالي |
| 2 | خصم السطر % / قيمة | يحتاج تغييراً، بلا مخطط | متوسط |
| 3 | المسح من أي حقل | يحتاج تغييراً | متوسط (نحو جلسة) |
| 4 | خصم الفاتورة في الشريط | متوافق (نقل عرض) | صغير |
| 4 | تاريخ الاستحقاق قابل للكتابة | يتعارض مع قرار 2026-09-18 | يبقى للقراءة |
| 5 | تثبيت المخزن ومركز الكلفة | يحتاج تغييراً، بلا مخطط. غير محدد للمدير بلا فرع (افتراض مقترح) | متوسط |
| 6 | البائع | متوافق | — |
| 6 | المندوب بحسب المصدر | يتطلب مخططاً (201: `source` و`sales_rep_id`) | — |
| 6 | المشتريات بلا مُصدِر | متوافق | — |
| 7 | منع الائتمان المطلق | يتعارض (الصفر = بلا حد، والسياسة، والتجاوز بصلاحية) | صغير–متوسط |
| 8 | «شامل الضريبة» | الإعداد موجود ويتجاهله A4 | صغير، مالي، سؤال للمالك |
| 8 | ضريبة % قابلة للكتابة | يتعارض (امتثال) | للقراءة |
| 9 | رقم الفاتورة | متوافق | — |
| 10 | حفظ مسودة | متوافق (هو عرض سعر). شارة «مسودة» مضللة | صغير |
| 11 | طباعة (A4) معاينة | متوافق. الطباعة المحفوظة بلا هاتف | سطر + اختبار |
| 12 | سعر المشتريات حر | يتعارض مع الصلاحية | — |

---

## عيوب قائمة في الكود اكتشفتها أثناء التحقق (لم أصلحها، بحسب النطاق)

1. **إجمالي الشاشة ومعاينة A4 يخالفان المحفوظ** حين يجتمع خصم فاتورة وضريبة (ب-1). [استنتاج] يحتاج اختباراً أحمر أولاً.
2. **مسار إنشاء A4 يتجاهل `prices_include_tax`**، بينما يحترمه التعديل والبيع السريع والهاتف (ب-8). [استنتاج] للأثر.
3. **طباعة فاتورة A4 المحفوظة لا تمرّر هاتف العميل** (ب-11). [قرأت]
4. **دليل الخارطة على «شامل الضريبة»** يشير إلى سطرين في حوار التعديل القديم لا مسار الإنشاء (ب-8). [قرأت]
5. **تعديل فاتورة المبيعات وتعديل عرض السعر ما زالا بنموذجين قديمين** (أ-1). التصميم الجديد لن يظهر فيهما ما لم يُضمّا إلى النطاق. [قرأت]

---

## تعديلات يجب إدخالها على المعاينة قبل الاعتماد

1. **الحساب:** خصم الفاتورة يُطبَّق على المجموع **قبل الضريبة** بعد خصم الأسطر، والضريبة تُحسب على الصافي الموزَّع. في «غير شامل» يُستبدل `base` الشامل بمجموع `b`، فينقص الإجمالي بالقيمة × (1+النسبة) كما في المحرك.
2. **تاريخ الاستحقاق** خانة قراءة مشتقة من مهلة العميل، و«بلا مهلة متفقة» عند غيابها. لا حقل تاريخ.
3. **الائتمان:**
   - الحد 0 = «بلا حد» ولا منع.
   - المنع فقط تحت سياسة «منع» ولمن لا يملك `override_credit_limit`.
   - لحامل الصلاحية صندوق أصفر «سيُتجاوز الحد بصلاحيتك ويُسجَّل».
   - تحت «تحذير» شارة بلا منع.
4. **«ضريبة %»** للقراءة في كل سطر. و«مجموع الضريبة» بلا نسبة ثابتة حين تختلط النسب.
5. **سعر المشتريات** قابل للتعديل فقط بصلاحية تعديل التكلفة، مع حالتي العرض.
6. **«البائع/المندوب»:** نموذج الإنشاء يُظهر «البائع» دائماً. يُنقل مفتاح «مصدر = الهاتف» إلى مثال الطباعة أو العرض، مع ملاحظة «يتطلب 201».
7. **شارة «مسودة»** تصير «جديدة/غير محفوظة». ويُكتب تحت «حفظ مسودة» أنه يحفظ عرض سعر.
8. **«رقم طلب البيع»** يظهر «—» في الإنشاء، مع ملاحظة «يمتلئ بعد 201/S6C.4».
9. **صياغة جدول أ:** اختيار «عميل نقدي» يفرض «نقدي». أما اختيار «نقدي» فلا يبدّل عميلاً مسجَّلاً.
10. **«آخر إضافة»** عند مسح صنف موجود: يُؤشَّر سطره القائم وتزيد كميته، لا سطر جديد.
11. **التخطيط:**
    - يُنص على أن الفاتورة تُفتح بكامل النافذة (القائمة الجانبية لا تظهر).
    - نقاط الانكسار (1100 للترويسة، ونحو 900 للجدول) تُقاس بعرض النموذج.
    - أيقونة «ملء الشاشة» تطوي الترويسة لتكبير الجدول، أو تُحذف.
12. **قسم «ما لم أتحقق منه»** يُضاف إليه:
    - لم يُختبر الالتقاط من أي حقل مع ماسح حقيقي.
    - تُقدَّر الارتفاعات على 768 بشريط مهام النظام.

---

## أسئلة للمالك (ما لا يُستنتج من الكود فقط)

1. **مكان الفاتورة:** نوصي بأن تبقى فاتورة A4 بكامل النافذة كما هي اليوم، مع «رجوع» يعيد القائمة الجانبية. فهل توافق؟ أم تريدها بجوار القائمة الجانبية كصفحات طلب البيع وإذن التسليم؟ البديل يكلّف زر طي جديداً، ونحو 1–1.5 جلسة، وترويسة بثلاثة أعمدة على 1280 وما دونه.
2. **«شامل الضريبة»:** فاتورة A4 اليوم تضيف الضريبة فوق السعر دائماً، حتى لو كان إعداد الشركة «الأسعار شاملة الضريبة»، بخلاف البيع السريع والهاتف. هل تتبع فاتورة A4 الإعداد من الآن؟ هذا سيغيّر إجماليات الفواتير الجديدة للشركات التي إعدادها «شامل».

(لم أسأل عن تجاوز المدير لحد الائتمان: الكود يجيب. يمرّ حامل `override_credit_limit` ويُسجَّل، والافتراض المقترح في ب-7 يتبعه.)

---

## حدود التحقق

- **لم يُشغَّل شيء:** لا التطبيق، ولا اختبارات widget ولا تكامل، ولا قاعدة PostgreSQL، ولا هاتف.
- **أرقام العرض** حساب من قواعد الكود والمعاينة. **أرقام الارتفاع** تقديرية من نسب ص5 ولم تُقس.
- **قراءة الوكيل وحده** ولم أعد قراءتها: `purchases_picpos_crud.dart:426-436`، و`import_purchases_picpos_screen.dart:973-986`، و`server/lib/src/db/migrations.dart`، و`scanner_input.dart`، و`sales_orders_screen.dart:277`، و`api_routes_m1_pos.dart:46-77`، ومواضع إعداد `prices_include_tax` في الواجهة.
- **لم أتحقق من:**
  - نسخة الويب (`web_shell.dart`).
  - مسار حفظ المشتريات في إعادة حساب الضريبة بعد التوزيع.
  - قبول M1 لاسم العميل النقدي.
  - القالب المربوط فعلياً للطباعة على تنصيبة بعينها.
