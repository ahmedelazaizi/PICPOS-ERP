# نقل تحرير ملصقات الباركود إلى المحرّر الجديد — 2026-11-03

قرار المالك: المحرّر الجديد (`TemplateEditorPicposScreen` + `TemplateLibraryPicposScreen`) هو المعتمد، والمصمّم القديم (`InvoiceDesignerScreen`) يُخفى بعد اكتمال التكافؤ للملصقات (`templateCategory == 'barcode'`).

الحالة: **اكتمل التكافؤ وأُخفيت البلاطة القديمة** (الكود باقٍ). النتائج الحقيقية في §٥.

## ١ · ما قُرئ

- القديم: `lib/presentation/screens/invoice_designer_screen.dart` + `invoice_designer/` (templates/ui/canvas/properties/section_editor/preview/toolbar).
- الجديد: `lib/presentation/template_editor_picpos/**`، `lib/presentation/template_library_picpos/**`، `lib/data/providers/template_{editor,library}_providers.dart`، `lib/data/repositories/template_layout_writer.dart`.
- مسار طباعة الملصقات: `lib/services/templated_invoice_service/template_barcode_labels.dart` (لم يُلمس).
- البذّار: `invoice_template_seeder_dao.dart` `_seedBarcodeTemplates` (لم يُلمس).
- كتب التصميم: `docs/plans/2026-10-30-study-setup-dev-settings.md` §13 (مخزنٌ واحد، v1 تدفّق / v2 نطاقات، اقتراحُ إخفاء البلاطة :187)، و`docs/plans/2026-11-03-print-audit-setup-path.md` (الملصقات ليست نوعَ رابطة، ومسارُها مستقلّ). لا يوجد في `docs/plans` كتابٌ خاصٌّ بـ«layout v2» للملصقات.

## ٢ · مقارنة التكافؤ

### ما يفعله مسارُ الطباعة (العقد الذي يجب الحفاظ عليه)

`printBarcodeWithTemplate` يقرأ القالبَ بمعرِّفه أو الافتراضيَّ لـ`('thermal','barcode')`:

- القالب: `paper_width`، و`paper_height` (والاحتياطُ ٢٥ مم حين يغيب).
- العنصر: `element_type`، و`x_position/y_position/width/height` **بالمليمتر من يسار الملصق** (`pw.Positioned(left:)`)، و`font_size/is_bold/is_italic/font_color/text_align/content/border_width`.
- الأنواع: `product_name` (يُقصّ عند ٣٠ حرفاً)، و`product_code`، و`barcode_image` (`content` = الرمز: code128/ean13/ean8/upcA/code39/code93/codabar/qrCode)، و`product_price`، و`company_name`، و`text`، و`line/divider`، و`rectangle`. أيُّ نوعٍ آخر يُرسم `content` نصّاً خاماً.
- **لا يقرأ** `layout_version` ولا `x_mm/y_mm/w_mm/h_mm` ولا `band_id` ولا `is_visible` ولا `sort_order`.

### المصمّم القديم للملصق — ما يفعله فعلاً (لا ما يوحي به)

| القدرة | القديم | ملاحظة مقيسة |
|---|---|---|
| قماشٌ حرٌّ بإحداثيّات x,y,w,h بالمليمتر | ✗ | السطحُ الحيُّ `InvoiceSectionEditor`، تدفّقٌ بـ`sortOrder/flexWidth`. و`InvoiceDesignerCanvas` بالبكسل لا المليمتر وارتفاعُه ثابت ولا يُركَّب في أيّ مكان من `lib/` |
| حجمُ الملصق | ✗ | الحفظ لا يكتب `paper_width/paper_height` أصلاً (`invoice_designer_templates.dart:108`) |
| إضافةُ اسم/كود/باركود/سعر | ⚠️ مكسور | اللوحةُ تُدرج `element_type='variable'` و`content='product_name'`، والراسمُ لا يعرف `variable` فيطبع الكلمة «product_name» حرفيّاً |
| نص/خط/مستطيل/صورة | ⚠️ | تُضاف بـ`x=50,y=50,w=100..200` (وحداتُ بكسل) فتقع خارج ملصق ٥٠×٢٥ مم. والصورة لا يرسمها راسمُ الملصقات (تسقط نصّاً) |
| QR | ⚠️ | عنصرُ `variable/qr_code` يُطبع نصّاً، والـQR الحقيقيُّ للملصق هو `barcode_image` بمحتوى `qrCode` |
| خصائص خط/حجم/محاذاة/لون | ✓ | عبر محرّر الأقسام |
| معاينة | ⚠️ | `InvoicePreviewDialog` ورقةٌ ثابتةٌ ٣٠٠/٥٠٠ بكسل لا تعرف الملصق |
| حفظ | ✓ | `updateTemplate` + `updateTemplateElement` لكلّ عنصر، و`layout_version` لا يُلمس |
| استيراد/تصدير JSON | ✓ | `FilePicker` + `export/importTemplateFromJson` |
| قالب جديد | ⚠️ | `createTemplate` يبذر عناصرَ **إيصالٍ حراريٍّ** لكلّ `type='thermal'` |
| تعيين افتراضي | ✓ | `setDefaultTemplate` (يُلغي افتراضيَّ نفس النوع والفئة) |

### المحرّر الجديد قبل هذا العمل

- المكتبة تستبعد `barcode` (`template_library_providers.dart:89`).
- المحرّر نطاقاتٌ v2 (`TemplateDocument`، `BandId`، `xMm` من حافّة **البداية**)، ويهاجر القالبَ عند الفتح (`migrateTemplateLayout`) فيكتب `x_mm` ويرفع `layout_version=2`، والحفظ يحذف العناصر ويعيد إدراجها بأعمدة النطاقات — **وكلُّ ذلك لا يقرؤه راسمُ الملصقات**. ففتحُ ملصقٍ فيه كما هو كان سيفصل ما يُحرَّك عمّا يُطبع.

## ٣ · أصغرُ تصميمٍ يحقّق التكافؤ (المنفَّذ)

1. **تبويب «ملصقات الباركود» في المكتبة**: `TemplateFilter.barcode`. الملصقاتُ تدخل المكتبةَ بمرشّحها **وحدَه** (و«الكل» يبقى للفواتير)، ومصغَّرتُها من `labelPaintOps` لا من محرّك النطاقات (`labelCardFor`). في لوحة التفاصيل: «تحرير» يفتح `TemplateEditorPicposScreen(templateId, labelMode: true)`، و«تعيين كافتراضي» للملصق، وتُخفى «معاينة تجريبية» (تمرّ بالنطاقات). النسخ والحذف كما هما (التصدير/الاستيراد يحفظان الفئة).
2. **وضع «قماش ملصق» في المحرّر الجديد** (`labelMode`): يُقرَّر قبل أيّ قراءة فلا تقع هجرةٌ إلى النطاقات. نموذجٌ خالصٌ `LabelDesign/LabelElement` هو مرآةٌ حرفيّةٌ لأعمدة الراسم، وتعديلاتٌ خالصة (`moveLabelElement` بمحاذاة ٠٫٥ مم وحبسٍ داخل الملصق، `resizeLabelElement`، `editLabelElement`، `addLabelElement`، `removeLabelElement`، `resizeLabel`).
   - **الحفظ** (`label_layout_writer.dart`): معاملةٌ واحدة — UPDATE القالب (الاسم، `paper_size`/`paper_width`/`paper_height`)، وDELETE المحذوف بمعرِّفه، وUPDATE الباقي بمعرِّفه (فتبقى `label_ar`/`section`/أعمدةُ النطاقات كما هي)، وINSERT الجديد. **`layout_version` لا يُلمس، ولا تُكتب `x_mm`**.
   - **إعادة الاستعمال بلا نسخ**: لبِناتُ لوحات المحرّر (`_Section/_Stepper/_Toggle/_MiniButton/_Chip/_Badge`) استُخرجت إلى `editor_panel_parts.dart` عامّةً، والملفّان الأصليّان يستعملانها عبر `typedef`. وحوارُ ملفّ JSON استُخرج من المصمّم القديم إلى `template_json_file.dart` ويناديه الاثنان. والمعاينةُ بـ`SheetPreviewView` المشتركة. أمّا قماشُ المصمّم القديم فلم يُعَد استعمالُه عن قصد: بكسلٌ لا مليمتر، وارتفاعٌ ثابت، وأشرطةُ أقسام الفاتورة مرسومةٌ عليه دائماً (§٢). لم يُحذف شيءٌ من القديم.
   - الأنواعُ في لوحة الإضافة هي مفاتيحُ الراسم مباشرةً (+QR = `barcode_image/qrCode`)، و«الصورة» غائبةٌ لأنّ الراسمَ لا يرسمها. ولا «إظهار/إخفاء» لأنّ الراسمَ لا يقرأ `is_visible`.
3. **«ملصق جديد» بمقاسٍ مخصّص**: زرّ المكتبة في تبويب الملصقات يصير «ملصق جديد»، وفي لوحة «قالب جديد» بلاطةُ «ملصق باركود بمقاسٍ مخصّص». الحوار: اسم + مقاساتٌ جاهزة (مقاساتُ البذّار) + عرض/ارتفاع حرّان بين ١٠ و٢٠٠ مم، ثمّ يُفتح في القماش. الإنشاء `createLabelTemplate` (لا `createTemplate` الذي يبذر عناصرَ إيصال): `type='thermal'`، `template_category='barcode'`، `is_default=false`، واسمُ المنتج وباركود.
4. **المعاينة**: «معاينة الملصق» ترسم `labelPaintOps` (ترجمةُ فرع الراسم حرفاً بحرف إلى `PaintOp`) بـ`SheetPreviewView`، وهي نفسُ خطّة مصغَّرة المكتبة.
5. التصدير/الاستيراد JSON من القماش (الاستيراد يرفض ملفّاً ليس `templateCategory: barcode`).

## ٤ · الملفّات

جديدة: `lib/domain/printing/label_design.dart`، `lib/services/printing/label_paint_plan.dart`، `lib/data/repositories/label_layout_writer.dart`، `lib/data/providers/label_editor_providers.dart`، `lib/presentation/template_editor_picpos/label/{label_editor_view,label_canvas,label_properties_panel,label_elements_panel,label_texts,template_json_file}.dart`، `lib/presentation/template_editor_picpos/widgets/editor_panel_parts.dart`، `lib/presentation/template_library_picpos/widgets/new_label_dialog.dart`، `test/unit/label_design_store_test.dart`، `test/widget/label_editor_screen_test.dart`.

معدَّلة: `domain/repositories/invoice_templates_repository.dart` (+٣ دوال)، `data/repositories/invoice_templates_repository_impl.dart`، `data/providers/template_library_providers.dart`، `domain/models/picpos_template_card.dart`، `template_editor_picpos_screen.dart` (`labelMode` + typedefs)، `editor_properties_panel.dart` (typedefs)، `template_library_picpos_screen.dart`، `template_detail_panel.dart`، `new_template_sheet.dart`، `invoice_designer_screen.dart` و`invoice_designer_templates.dart` (تعليقُ الإخفاء + نداءُ حوار JSON المستخرَج)، `settings_picpos_tiles.dart` و`settings_picpos_screen.dart`، `assets/i18n/en.json` (+٤٠ مفتاحاً أُلحقت بآخر الملفّ بلا إعادة ترتيب).

لا build_runner، لا تغيير schema، ولم يُلمس: أصولُ القوالب، `lib/services/printing/*` القائمة، `invoice_template_dao.dart`، البذّار، `template_barcode_labels.dart`، باركود الميزان.

## ٥ · النتائج (مقيسة)

أوامر: `. D:\qa\luna_tools.ps1` ثم `flutter test --concurrency=1 --dart-define=APP_BRAND=picpos …`.

التشغيلُ النهائيّ لتسعةَ عشرَ ملفّاً معاً (السجلّ في `D:\qa\label_run2.txt`): **‏+125 −1**.

| الملفّ | النتيجة |
|---|---|
| `test/unit/label_design_store_test.dart` (جديد، ١٤ اختباراً، قاعدةٌ حقيقيّة في الذاكرة) | ✓ كلُّها |
| `test/widget/label_editor_screen_test.dart` (جديد، ١٣ اختباراً) | ✓ كلُّها |
| `template_editor_screen_test`، `template_library_layout_test`، `template_library_repository_test` | ✓ |
| الحرّاسُ الستّة: `file_size_ratchet_test`، `i18n_coverage_test`، `i18n_runtime_safety_test`، `dark_mode_guard_test`، `analytics_parity_test`، `presentation_db_import_guard_test` | ✓ (‏لم يُرفع سقف، ولم يُضف شيءٌ إلى قوائم السماح) |
| `settings_unified_header_test`، `settings_unified_header_layout_test`، `settings_picpos_*` (٣)، `template_files_are_complete_test`، `template_resolution_screen_test` | ✓ |
| `print_test_screen_test` «قالبٌ سليمٌ ⇒ لا فشلَ والزرُّ يمرّ» | ✗ **ليس من هذا العمل**: الاختبار يبحث عن النصّ «صفحةً جاهزة»، والجلسةُ الأخرى حذفته من `print_test_picpos_screen.dart` (تعديلٌ غيرُ ملتزم، `git diff` يُظهر `-'${result.pages.length} صفحةً جاهزة'`). هذا العملُ لم يلمس ذلك الملفّ |

ما تقيسه الاختباراتُ الجديدة:

- **التكافؤ**: كلٌّ من الستّة (باركود قياسي، بطاقة سعر، ملصق كامل، ملصق رف مضغوط، ملصق مجوهرات، ملصق كرتون كبير) يُقرأ بكلّ عناصره (المعرِّف والنوع و١١ عموداً لكلّ عنصر = الصفّ). والحفظُ بلا تعديلٍ لا يغيّر **أيَّ عمودٍ من ٣١** في أيّ صفّ، ولا `layout_version` ولا الورق ولا `is_default`. وفي الودجت: كلّ ملصقٍ يُفتح في القماش بكلّ صناديقه، ومعاينتُه ترسم العددَ نفسَه بالمقاس نفسِه. وكلُّ قالبٍ آخرَ من فئة `barcode` في القاعدة (‏«ملصق ميزان») يُفتح كذلك.
- **التعديل والحفظ وإعادة التحميل** (قاعدةٌ حقيقيّة): تحريك، ومقاس، وخط/عريض/مائل/محاذاة/لون، وتغيير الرمز إلى ean13، وحذف، وإضافة نص، وتغيير مقاس الملصق إلى ٥٢×٣٠ ⇒ إعادةُ القراءة تساوي المحفوظ. والصفوف: `layout_version` كما كان، وأعمدةُ النطاقات لا تُكتب، و`sort_order` متسلسل، و`label_ar` محفوظ. وفي الودجت: سحبٌ على القماش وأزرار الخصائص ⇒ ما يصل `saveLabelDesign` هو الحالة، وإعادةُ الفتح تُرجعه.
- **ناتج الطباعة**: `printBarcodeWithTemplate(directPrint: false, copies: 3)` على الملصق المعدَّل يُرجع `true` ويُخرج بايتاتٍ تبدأ بـ`%PDF-` باسم مهمّة `Barcode_6221234567891_x3`، وخطّةُ الرسم من الصفوف المقروءة تعطي `[text, barcode, text]` والباركودَ عند `(4, 10, 40×12)` مم والنصَّ عند `(1, 24)`.
- **ملصق جديد**: الفئة والنوع والمقاس و`paper_size='70x35'` و`layout_version=1` وعنصران داخل الحدود، والافتراضيُّ القائم لا يُخطف، والمقاسُ خارج الحدود يُقصّ (في المستودع) ويُرفض بسببٍ (في الحوار).
- **الوضع الداكن**: القماش يُبنى بلا استثناء.

`flutter analyze lib`: معلومتا `use_build_context_synchronously` القديمتان، ومعلومةٌ ثالثةٌ في `lib/presentation/screens/products/widgets/barcode_print_dialog.dart:38` — ملفٌّ تعدّله الجلسةُ الأخرى (غيرُ ملتزم) ولم يلمسه هذا العمل. لا شيءَ في الملفّات الجديدة أو المعدَّلة هنا.

خلال العمل: تشغيلٌ وسيطٌ فشل في **تحميل** `label_design_store_test` لأنّ `lib/services/printing/barcode_label_spec.dart` كان في منتصف تعديلٍ من الجلسة الأخرى (خطأ تركيب)، وعاد يُترجَم بعد دقيقة. لم يُلمس ذلك الملفّ.

## ٦ · الإخفاء (الخطوة د)

- البلاطةُ القديمة «مصمّم ملصقات الباركود» خلف `const bool _kLegacyLabelDesignerTileVisible = false;` في `settings_picpos_tiles.dart`، والتعليق ⚠️ عندها يشرح السبب. الكودُ باقٍ، فحارسُ `settings_unified_header_test` (‏`InvoiceDesignerScreen(picposChrome: true)`) ما زال صادقاً لو أُعيدت.
- حلّت محلَّها بلاطةُ «مكتبة ملصقات الباركود» تفتح `TemplateLibraryPicposScreen(initialFilter: TemplateFilter.barcode)`.
- `InvoiceDesignerScreen` يحمل تعليق «مُخفى عن الواجهة بعد التكافؤ — قرار المالك 2026-11-03». لم يُحذف شيءٌ من منطقه.

## ٧ · ما لم يُنجز أو يُقَس، وملاحظات

- **مقارنةُ إحداثيّات داخل بايتات الـPDF**: لم تُقَس. الاختبارُ يلتقط PDF حقيقيّاً من `printBarcodeWithTemplate(directPrint: false)` عبر `PdfComputeHelper.nativeLayoutOverride` (موجودٌ مسبقاً، فلم يُعدَّل ملفُّ الراسم الممنوع)، ويتحقّق أنّه PDF وأنّ اسمَ المهمّة صحيح، ثمّ يقارن الإحداثيّات **في الصفوف التي يقرؤها الراسمُ نفسُها وفي خطّة الرسم المبنيّة منها**. قراءةُ مواضعَ من مجرى PDF المضغوط هشّةٌ فلم تُبنَ. ولا يوجد خطّافُ `debugBuildOnly` لمسار الملصقات، وإضافتُه تقتضي لمسَ `template_barcode_labels.dart` الممنوع.
- **`printBarcodeWithTemplate` بلا مستدعٍ في `lib/` اليوم**: حوارُ طباعة الملصقات القائم (`barcode_label_batch_dialog.dart`) يستعمل `BarcodeLabelSpec/LabelLayout` لا القوالب. فقوالبُ الملصقات تُحرَّر ولا يطبعها مسارٌ حيّ حتّى يُوصَل. خارج نطاق هذا العمل.
- **قالبٌ سابع «ملصق ميزان»** ظهر في القاعدة المبذورة أثناء العمل (عملُ الجلسة الأخرى على البذّار). يُفتح في القماش بلا فقد، ويغطّيه اختبارٌ يمرّ على كلّ قوالب `barcode` بلا قائمةٍ مكتوبة.
- لقطات الودجت: `docs/plans/barcode_editor_2026-11-03/` (01 تبويب المكتبة، 02 القماش، 03 حوار الملصق الجديد، 04 معاينة كرتون كبير، 05 الوضع الداكن). الأيقوناتُ مربّعاتٌ لأنّ خطَّ Phosphor لا يُحمَّل في الاختبار. ليست golden مقارِنة، بل لقطاتٌ تُكتب بـ`--dart-define=LABEL_SNAPSHOTS=true`.
- ملاحظةٌ جانبيّة لم تُصلَح: `SheetPreviewView` يضع نصَّ `TextAlignSpec.start` عند **يسار** الصندوق (`dx = rect.left`، وعرضُ `TextPainter` هو عرضُ المحتوى). قماشُ الملصق يقابل ذلك صراحةً (`left→start`). أمّا في الفواتير RTL فقد يعني أنّ «البداية» تُعرض يساراً في المعاينة، ويستحقّ فحصاً مستقلّاً.
