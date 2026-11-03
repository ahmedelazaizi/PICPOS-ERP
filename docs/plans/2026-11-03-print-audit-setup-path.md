# تدقيق مسار إعداد النماذج وربطها بالطباعة

## (أ) قائمة التحقق
- [x] ١ جرد المسار والأنواع — أدناه، مع تعريف المعلن مقابل الموصول.
- [x] ٢ 78mm بالأرقام — اختبار الحساب والكتابة/القراءة ناجح؛ خيار المحرر غير موجود.
- [ ] ٣ اختبارات التوافق والحسم والحذف والتفعيل — اختبارات التوافق/DAO والحراس القائمة نجحت، لكن اختبار كل مستوى حسم منفرداً على بيانات فعلية لم يكتمل؛ التفاصيل أدناه.
- [ ] ٤ اختبار الطباعة بقالبين لطابعتين والبذر — اختبار البذر نجح؛ لم يُثبت مسار `printWithTemplate` اختيار قالب مختلف لطابعتين لأن واجهة الخدمة لا تقبل printerId.
- [x] ٥ التقرير — هذا الملف، لكن لا يزال تحقق حي محدوداً.

**نقطة التفتيش 5:** أنشئ الاختبار `test/print_audit/setup_path/setup_path_audit_test.dart`، ومرّ `flutter analyze` عليه بلا مشاكل. شجرة العمل كانت تحتوي مسبقاً تغييرات أخرى، تُركت كما هي. لا تغيير في `lib/` أو `assets/`.

## مسار الإعداد من البداية إلى الطباعة
1. مكتبة القوالب تعرض الموجود وتبدأ الاستيراد من JSON في ورقة «قالب جديد»؛ الاختيار يستورد JSON ويحدد القالب. الإنشاء المباشر من محرر صفحة فارغة غير ظاهر بهذا التدفق، والقالب المستورد يبدأ بلا binding. المكتبة تعرض أنواع الربط المعرفة في `template_library_providers.dart`، مع وسم «بانتظار التوصيل» للنوع غير الموصول.
2. «تحرير» يفتح المحرر للـ ID؛ يعرض الشريط A4=210×297، A5=148×210، 80mm، 58mm فقط. تُحرر اللوحة والنطاقات والعناصر. لا خيار 78mm.
3. الحفظ يحدّث تعريف القالب/العناصر وإعدادات الجدول في Drift؛ JSON import/export يحمل `paperSize` نصاً و`paperWidth` رقماً وارتفاعاً اختيارياً. `paperSize` ليس enum مقيداً في schema، لذا 78mm يمكن تخزينه برمجياً/باستيراد JSON، لكن لا يمكن اختياره من UI اليوم.
4. «حفظ وتفعيل» يختار document type ولغة افتراضية؛ Binding يسمح بـ`documentType` وbranchId وprinterId وlocale وcopies وdirectPrint وpriority. قيد المقاس موجود فقط عندما يمرر المستدعي `printerWidthMm`؛ DAO الطابعة نفسه لا يحفظ عرضاً.
5. الحسم في `TemplateResolver`: 1) نوع+فرع+طابعة+لغة، 2) نوع+فرع+أي طابعة+لغة، 3) نوع+أي فرع/طابعة+لغة، 4) نوع فقط، 5) إعداد قالب البيع السريع، 6) افتراضي الفئة، 7) المدمج. يحسم الأعلى أولوية داخل المستوى؛ التفعيل يستبدل المفتاح الرباعي نفسه ويعيد الرابطات الملغاة.
6. `TemplatedInvoiceService.printWithTemplate` يحسم ثم يرسم، ويعيد bytes مع `debugBuildOnly:true` دون إرسال للطابعة. الطباعة الفعلية تدفع PDF إلى الطابعة. `printing_service.printReceipt` يمرر `sales_receipt`، وInvoiceGenerator يمرر أنواع الفواتير والمرتجعات، وparty statement يستعمل القوالب ثم fallback. شاشة Print Test لا تنفذ طباعة فعلية: زر Print/Save PDF يعرض حالات/تفاصيل.

## الأنواع المعروفة، مسارات الطباعة، وقابلية الربط
أنواع TemplateResolver المعلنة: `sales_invoice`, `sales_return`, `purchase_invoice`, `purchase_return`, `sales_receipt`, `quotation`, `kitchen_order`, `shift_closing`, `party_statement`, `report`. `TemplateBindingDao` يقبل أي نص `documentType` ولا يفرض allowlist، لذلك الربط ممكن تقنياً لكل نوع؛ لكن الموصول عبر callers فقط: sales_invoice, sales_return, purchase_invoice, purchase_return, sales_receipt, kitchen_order, shift_closing, party_statement. `report` معلن لكنه غير موصول (مولدات التقارير الثابتة)، و`quotation` معلن بلا مسار حالي. `receipt_voucher` و`payment_voucher`، و`customer_statement`/`supplier_statement` كنوعين منفصلين، و`report_table` و`barcode_label` ليست أنواعاً معلنة؛ كشف الطرفين يندرج تحت `party_statement`. طلب المطبخ يُوصل عبر خدمة المطبخ، تقارير إقفال الوردية تمر عبر snapshot printer، أما تقارير الجداول ومولدات التقارير وسندات القبض/الصرف وملصقات الباركود فمسارات طباعة مستقلة عن TemplateBinding.

| نوع المستند (المقابل) | 58mm | 78mm | 80mm | A5 | A4 | طريق النداء/فجوة الربط |
|---|---|---|---|---|---|---|
| sales_invoice | قالب thermal عام (JSON) | لا | thermal عام (JSON) | فاتورة ضريبية A5 (JSON) | عدة قوالب A4 (JSON) | موصول؛ category invoice/A4 وsales receipt thermal منفصل |
| sales_return | quick-sale thermal فقط (عام) | لا | sales-return + قوالب thermal عامة | لا | A4 sales-return (JSON) | موصول؛ category sales_return |
| purchase_invoice | قالب thermal عام | لا | thermal عام | لا | قوالب شراء A4 | موصول؛ غالباً A4 |
| purchase_return | قالب thermal عام | لا | thermal عام | لا | A4 purchase_return | موصول؛ قالب A4 موجود |
| sales_receipt (إيصال البيع) | thermal 58 عام | لا | إيصالات thermal متعددة | لا | لا | موصول من PrintingService |
| receipt_voucher / payment_voucher | thermal عام غير متخصص | لا | thermal عام | لا | A4 receipt_voucher فقط | **لا نوع binding**؛ VouchersPdfGenerator/ThermalVoucherGenerator |
| kitchen_order | thermal58 عام فقط | لا | kitchen JSON + thermal عام | لا | لا | موصول؛ خدمة المطبخ |
| shift_closing | thermal58 عام فقط | لا | shift_closing مبذور في DAO | لا | لا | موصول؛ printShiftClosingSnapshot |
| customer/supplier statement (party_statement) | thermal عام | لا | thermal عام | لا | customer + supplier statement JSON | موصول؛ InvoiceGenerator، مع fallback |
| report / report_table | thermal عام غير متخصص | لا | thermal عام غير متخصص | لا | report generic JSON | `report` غير موصول؛ ReportPdfGenerator مستقل، ولا binding لـ report_table |
| barcode label | لا JSON بعرض 58 | لا | لا | لا | لا | فئة barcode تُبذر 6 قياسات 30/40/50/60/100 (ليست 58/80/A5/A4)، خدمة/مطبوع مستقل |

«عام» هنا يعني JSON موجوداً بالمقاس، وليس قالباً دلالياً مخصصاً أو binding مهيأً لذلك النوع. JSON المكتشف: 11 A4, واحد A5, 6 حراري 80mm، واحد 58mm (19 إجمالاً). DAO يضيف 7 قوالب افتراضية عند قاعدة جديدة، منها 6 barcode presets؛ لا يوجد قالب 78mm. أرقام مصفوفة الأصول مأخوذة من أسماء/حقول ملفات JSON وseed DAO، وليست اختباراً بصرياً لمطبوع كل خلية.

## 78mm بالأرقام
- محرر الورق يعرّف A4/A5/80mm/58mm فقط؛ لا يمكن إنشاء قالب 78mm من واجهته.
- قاعدة البيانات تخزن `paperSize` نصاً و`paperWidth` رقمياً بلا قيد enum، وJSON import يحفظ القيم كما هي؛ اختبارنا حفظ `78mm` و78 واسترجاعهما بنجاح.
- التدفق القديم في `printWithTemplate`: العرض المطبوع = `paperWidth - 8` للعرض ≤80: قالب 58→50mm، 78→70mm، 80→72mm؛ A5/A4 يحتفظان بعرض القالب في هذا الحساب. في layoutVersion 2 يتبع التخطيط أبعاد القالب/الهوامش، ولم نقس PDF لهنا.
- توافق الورق يستخدم تسامح 3mm: قالب 80 على طابعة 78 فرق 2mm ⇒ `ok` ويُقبل؛ قالب 78 على 72 فرق 6mm ⇒ `tooWide`. ذلك لا يثبت عرض رأس الطباعة الفعلي ولا يضمن عدم القص على جهاز محدد.
- `printer_dao.dart` لا يحتوي paperWidth في schema/CRUD. شاشات التحقق تستعمل عرضاً حرارياً مفترضاً 80 في بعض المواضع. لذا لا يملك النظام اليوم مقاس الطابعة الحقيقي لتقرير القص. إذا طبعت طابعة 78 بعرض فعلي 72mm، فمساحة قالب 80 المحسوبة 72mm بالضبط؛ قالب 78 يحسب 70mm في المسار القديم. 78mm لا يُقص نظرياً على رأس 72mm بهذا الحساب، لكن لا يوجد إثبات جهاز/driver حي.

## الاختبارات والدليل
شُغّل اختبارنا عبر الأداة الإلزامية (ليس `flutter test` مباشرة):
```
00:05 +7: All tests passed!
[Startup] ✅ Deferred phase 6 complete
00:05 +6: all declared document types resolve to binding-capable rules
00:05 +7: All tests passed!
```
الاختبارات السبعة: حفظ/قراءة 58/80/A5/A4 و78؛ مصفوفة 5×6 مع الحكم العددي (وتأكيد 80→78 مقبول و78→72 مرفوض)؛ رفض binding قبل الكتابة؛ استبدال binding وإرجاع الملغى؛ رفض حذف قالب مربوط ثم حذفه بعد الاستبدال؛ تفضيل الرابطة الأكثر تخصيصاً؛ تكرار البذر بلا أكثر من افتراضي لكل (type,category) والتحقق من الأنواع المعلنة.

شُغلت الحراس القائمة، وهذه النهايات الحرفية:
- `Invoke-FlutterTest test/unit/paper_width_guard_test.dart`: `00:00 +8: All tests passed!`
- `Invoke-FlutterTest test/unit/template_binding_dao_test.dart`: `00:15 +14: All tests passed!`؛ ظهر أيضاً تحذير startup غير فاشل: `[Startup] reservation parties backfill retry: Bad state: This database has already been closed`.
- `Invoke-FlutterTest test/unit/template_resolution_chain_test.dart`: `00:00 +7: All tests passed!`
- `Invoke-FlutterTest test/unit/template_binding_reaches_paper_test.dart`: `00:07 +6: All tests passed!`؛ سجل renderer قالب A4 وPDF بطول 3 عناصر.
- `Invoke-FlutterTest test/unit/migration_keeps_the_paper_test.dart`: `00:07 +6: All tests passed!`؛ اختبار الورق/المحتوى وهجرة القوالب نجح.
- المحاولة الأولى بعد تثبيت المصفوفة فشلت بسبب توقع خاطئ في 78→80؛ خرجها المختصر: `Expected: PaperFit:<PaperFit.narrower> / Actual: PaperFit:<PaperFit.ok> / 78.0 mm template / 80.0 mm printer`. عُدّل التوقع فقط وأعيد الاختبار.
- `flutter analyze test/print_audit/setup_path/setup_path_audit_test.dart` بعد التعديل الأخير: `Analyzing setup_path_audit_test.dart...` ثم `No issues found! (ran in 8.5s)`.

اختبار `template_binding_reaches_paper_test.dart` يثبت binding يغير PDF عبر `debugBuildOnly` لكن ليس اختبار اختيار قالبين بحسب printerId؛ لم ننشئ ذلك الادعاء.

لم يُنفذ اختبار PG: لم أجهز قاعدة خاصة على المنافذ المسموحة 58800–58899، ولم أستخدم حاوية/منفذاً ممنوعاً. الاختبارات الجديدة تعمل على `AppDatabase.forTesting()` SQLite بالذاكرة. لم يُنفذ اختبار PDF جديد بقالبين لطابعتين مختلفتين؛ السبب الدقيق: `printWithTemplate` لا يقبل printerId ضمن المعاملات، وتمريره غير ممكن من هذا المسار، رغم أن DAO/resolver يدعمان النطاق. كذلك لا تعرض الخدمة هذا المسار للمقاس الحقيقي للطابعة. إصلاح مقترح فقط: تمرير printerId عبر callers/service إلى resolver، وإضافة عرض الطابعة إلى سجلها/إعدادها، ثم اختبار قوالب مختلفة لاثنين printerId مع PDF widths المقيسة.

## العيوب والفجوات (مع الشدة والإصلاح المقترح، دون تنفيذ)
- **حرج — مسار الطباعة لا يمرر printerId إلى الحسم.** DAO يدعم مستوى نوع+فرع+طابعة+لغة، لكن `printWithTemplate` ومعاملات resolution لا تعرض printerId؛ ربط طابعتين بقالبين لا يضمن إخراج القالب الخاص بالطابعة. الدليل: توقيع الخدمة (type/category/documentType/branchId/locale) واستدعاء `_resolveTemplate` دون printerId، مقابل توافره في مستويات Resolver. الإصلاح المقترح: إضافة printerId إلى عقود callers ومسار الحسم واختبار جهازين. لم يُنفذ.
- **عالٍ — لا عرض طابعة محفوظاً ولا إمكانية تحقق موثوق من 78mm.** DAO لا يخزن width، وبعض الفحوص تفترض 80mm. ربط 80 على 78 يقبل بسبب tolerance، لكن الحساب لا يستعلم عرض رأس الطباعة/driver. اقترح إضافة paperWidthMm للطابعة وقراءة القدرة الفعلية قبل الربط/الرسم مع اختبار حدودها.
- **عالٍ — المقاس 78 غير قابل للاختيار من المحرر.** قيمة JSON/DB قابلة للحفظ فقط خارج UI؛ أضف اختياراً مستقلاً بعد قرار المنتج، دون استنتاج أن ورق 78 يعني head width 78.
- **عالٍ — report وquotation روابط ممكنة شكلياً لكنها غير موصولة للطباعة.** شاشة الربط قد تسجلها، بينما تقرير PDF الثابت لا يستشير binding. اقترح تعطيلها/وسم واضح حتى وصل callers، أو توصيل مسار التقرير.
- **عالٍ — أنواع السندات/ملصقات محددة غير موجودة في allowlist الدلالية.** `receipt_voucher`, `payment_voucher`, `report_table`, `barcode_label` لا تظهر في documentTypes؛ مسارات مستقلة وقوالب لا تتصل بالرابطات. إما توصيل أنواع محددة أو توثيق أن binding لا ينطبق.
- **حرج محتمل — افتراض افتراضي لكل نوع مجرد وليس قيداً عاماً.** اختبرنا أن seeder الافتراضي لا ينتج أكثر من افتراضي لكل (type,category) بعد تكراره، لكن schema بلا unique constraint على isDefault. أي إدخالات خارج DAO قد تخلق أكثر من افتراضي؛ اقتراح فهرس/معاملة تضمن وحدانية الافتراضي لكل المقصود (مع مراعاة مجموعات barcode).
- **منخفض — وضوح منع التوافق وازدحام واجهة الأدوات غير محسوم حيّاً.** نص الرفض يذكر رقمي العرض ويشرح القص؛ الاختبار القائم يثبت ذلك. يلزم التحقق من ظهور النص دون اقتطاع في الحوار، ومن كثافة شريط الأدوات على عرض نافذة حقيقي.

## «يحتاج تحقق حي»
- هل خيارات المقاس الأربع ومقاس الورقة واضحة ولا يزدحم شريط الأدوات على نافذة المحرر؟ لا تشغيل واجهة/فأرة امتثالاً للتكليف.
- هل رسالة PaperMismatchException مرئية كاملة ومفهومة في واجهة الربط؟ فحص وحدة الرسالة لا يثبت layout.
- تجربة طابعة/driver حقيقية رول 78mm: عرض الرأس، هوامش غير قابلة للطباعة، والقص عند محتوى 72mm. لا طابعة فعلية/تشغيل واجهة ضمن هذا النطاق.
- فحص بصري لكل خلية من الجدول غير منفذ هنا؛ خلايا «عام» ليست دليلاً أن التصميم يلائم نوع المستند.

## (ب) الأوامر وخرجها الحرفي
- `. D:\qa\luna_tools.ps1; git status --short`: كشف ملفات وتعديلات زملاء؛ لم تُلمس.
- `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/print_audit/setup_path/setup_path_audit_test.dart`: خرج النجاح أعلاه.
- `. D:\qa\luna_tools.ps1; flutter analyze test/print_audit/setup_path/setup_path_audit_test.dart`:
```
Analyzing setup_path_audit_test.dart...                         
No issues found! (ran in 6.4s)
```
- لم أشغّل PostgreSQL أو واجهة PicPos. اختبارات الوحدة المذكورة أعلاه شُغّلت.

## (ج) الملفات المعدّلة وفروقها
- أُنشئ `test/print_audit/setup_path/setup_path_audit_test.dart` (اختبارات الجولة فقط).
- أُنشئ هذا التقرير. لا يوجد تعديل في `lib/` أو `assets/`؛ لم أنفذ git diff/commit/restore.
- لم تُنسخ الملفات إلى backup؛ لم تكن هناك ملفات موجودة استُبدلت أو عُدلت. الملفات dirty السابقة خارج نطاقنا لم تُمس.

## (د) ما لم يُتحقق ولماذا
- PG: لم يُنشأ PostgreSQL خاص على نطاق 58800–58899، فلا ادعاء تكافؤ PG.
- الطباعة بقالبين حسب طابعتين: غير قابلة للإثبات عبر واجهة الخدمة الحالية التي لا تمرر printerId؛ هذه فجوة مكتشفة لا نتيجة اختبار نجاح.
- تفاعل UI ورسالة المنع حيّاً، وقياس PDF layoutVersion 2، وطباعة جهاز فعلي: غير منفذة حسب حظر الواجهة/عدم توفر جهاز، وتحتاج تحقق حي موضح أعلاه.
- اختبارات الترحيل القائمة قرئت فقط؛ لم تُشغّلها هذه الجولة.

## (هـ) المخاطر وكيفية التراجع
لم يتغير منطق إنتاجي؛ الخطر هو ما وثقناه لا تغيير سلوكي جديد. التراجع عن مساهمة الجولة يقتصر على إزالة ملف الاختبار والتقرير الجديدين فقط، دون أي أمر يغير/يعيد ملفات أخرى. لا commit/push.
