# نشر القوالب الجاهزة إلى القواعد القائمة + مقاس صفحة الملصق — 2026-11-03

نقطة البدء HEAD `b175ba25`. يعالج هذا العمل ثلاثة عيوب كشفها [التحقق الحي](2026-11-03-live-print-verification-final.md) في قاعدة sandbox (`picpos-ui-audit` على `127.0.0.1:56000`). الحاوية قُرئت فقط عبر `psql` بأوامر `select`، ولم يُلمس `localhost:5432`. لم يُشغَّل build_runner، ولا تغيير في schema، ولم يُنفَّذ commit/push/reset/checkout/stash.

## (أ) إيصال المرتجع 80mm: أي قالب يطبع حياً؟

### التحقق

- **مسار الحسم:** `invoice_generator` يستدعي `printWithTemplate(type: 'thermal', category: 'sales_return', documentType: 'sales_return')`. بعدها يستدعي `_resolveTemplate` الدالة `resolveTemplateFor`، ثم `TemplateResolver` بسلسلته (ربط ← … ← المستوى 6: صف `isDefault` لـ`('thermal','sales_return')`). **المصدر دائماً صف في قاعدة البيانات**، ولا يُقرأ ملف JSON من الأصول عند الطباعة.
- **مصادر الأصول:** ملفات `assets/invoice_templates/*.json` لا تدخل القاعدة إلا من «قالب جديد» ([new_template_sheet.dart](../../lib/presentation/template_library_picpos/widgets/new_template_sheet.dart)) أو من المصمم القديم، وكلاهما عبر `importTemplateFromJson`.
- **صف sandbox الفعلي:** `id=4` «إيصال مرتجع مبيعات»، `thermal/sales_return/80mm`، `is_default=t`، `layout_version=2`، `band_heights=NULL`. فيه 19 عنصراً هي حرفياً بذرة `_seedSalesReturnElements` (خطوط 12/14/16)، وقد رقّتها الهجرة الكسولة `TemplateMigration` إلى v2 عند فتحها في المحرر (`w_mm=62`). إعدادات الجدول: `columns_json=NULL`، `font_size=12`، `header_font_size=12`، `show_index/name/quantity/unit_price/discount/total=t`. **النتيجة ستة أعمدة بخط 12 في 68mm**، وهي أرقام «40.» و«0.0» المقصوصة والأسماء الملتفة الظاهرة في [اللقطة الحية](live_print_final_2026-11-03/livefinal-93-return-test-preview.png).
- **الأصل المُصلَح لم يصل:** [thermal80_sales_return.json](../../assets/invoice_templates/thermal80_sales_return.json) فيه 14 عنصراً وثلاثة أعمدة (`columnsJson`: الصنف · الكمية · قيمة المرتجع) بخط 9. لكنه لم يُستورد قط في القاعدة القائمة. الفرضية **مؤكدة**: إصلاحات الأصول لا تصل قاعدة موجودة.
- **عرض 72mm ليس عيباً هنا:** هذا قرار تصميم في المسارين. `TemplateRenderPipeline.buildPaper` (v2) والمسار القديم (v1) كلاهما يرسم `paperWidth - 8` (عرض رأس الطباعة الفعلي من ورق 80mm)، ويثبّته [تقرير تدقيق الفواتير](2026-11-03-print-audit-invoices.md) و27 بصمة ذهبية. **لم أغيّره.** إن أراد المالك MediaBox بعرض 80mm فهذا قرار منفصل يكسر البصمات عمداً.
- **ملاحظة جانبية:** الأصل `thermal80_sales_return.json` نفسه مصنّف `templateCategory: "receipt"` لا `sales_return`. لم أعدّل الأصل، ونسخ النشر أدناه تفرض الفئة الصحيحة.

### الآلية المختارة: نشر عند الإقلاع ببصمة البذرة القديمة

الملف الجديد [ready_template_deployment.dart](../../lib/data/database/ready_template_deployment.dart) يضيف `deployReadyTemplates()`، وتناديه [database_startup.dart](../../lib/data/database/database_startup.dart) بجوار إصلاحات القوالب الأخرى. الدالة متعادلة ولا ترمي أبداً.

1. **المرشحون:** صفوف `thermal/sales_return/paperWidth=80`.
2. **القالب الذي لم يُمسّ** يُستبدل محتواه **في مكانه** بمحتوى الأصل المُصلَح، عبر `replaceTemplateContentFromJson` الجديدة في [invoice_template_dao.dart](../../lib/data/database/daos/invoice_template_dao.dart). يُعدّ القالب «لم يُمسّ» بشرطين معاً:
   - بصمة SHA-256 لكل ما يصل الورقة (نوع العنصر، المحتوى، التسميات، الخط، المحاذاة، اللون، `flexWidth`، الترتيب، الشرط، وأعلام الجدول وألوانه وأعمدته) تساوي `kLegacySalesReturn80Fingerprint`. البصمة تستثني `section` لأن الهجرة الآلية تعيد كتابته.
   - إن كان القالب v2، فمواضع `band_id/x_mm..h_mm` تساوي ما يشتقه `TemplateMapper.fromLegacy` بالضبط، وليس فيه `band_heights`. أي أنه لم يُسحب فيه شيء في المحرر.

   ويبقى الصف نفسه: المعرف والاسم والفئة و`isDefault` وكل `template_bindings`.
3. **القالب الذي عدّله المستخدم لا يُلمس** حرفاً، وتُضاف بجانبه نسخة باسم «إيصال مرتجع مبيعات — النسخة الجاهزة المحدثة» (فئة `sales_return`، و`isDefault=false` كي لا تخطف افتراضية قالبه).
4. **بلا تكرار:** يُسجَّل كل بند بعد تسليمه في `app_settings.ready_templates_delivered` (قائمة JSON، دون عمود جديد). فلا تتكرر النسخة، ولا يعود قالب حذفه المستخدم عمداً.

**لماذا هذه الآلية:**
- تحقق ما طُلب حرفياً: تحديث غير المعدَّل، ونسخة مميزة للمعدَّل، وبلا فقد.
- لا تحتاج واجهة جديدة ولا ترجمات.
- تعمل على SQLite وPostgreSQL لأنها استعلامات drift فقط.
- البصمة **مثبتة على صف sandbox الحقيقي**: صُدِّر الصف إلى [fixture](../../test/fixtures/sandbox_sales_return_template_2026-11-03.json)، والاختبار يثبت أنه يطابق البصمة وأن مواضعه مشتقة، وأنه يُرقّى.

**ما لم أختره:** زر «استعادة النسخة الجاهزة» في المكتبة. يحتاج واجهة وترجمات ووضعاً داكناً، ولا يصل القاعدة إلا إن عرف المستخدم الزر، وهي نفس فئة العطب التي يحرسها `startup_repairs_wired_test`. يمكن إضافته لاحقاً فوق `replaceTemplateContentFromJson` نفسها.

**التوسيع لاحقاً:** أي قالب مبذور آخر يُضاف بسطر في `kReadyTemplateUpgrades` مع بصمته القديمة واختبار يثبّتها.

## (ب) «ملصق ميزان» وقوالب 58mm/A5 غائبة

### السبب

- `seedDefaultTemplates` لها منادٍ واحد في `lib/`: `loadTemplate()` في [invoice_designer_templates.dart](../../lib/presentation/screens/invoice_designer/invoice_designer_templates.dart) (المصمم القديم). وقد أخفى `a43cace1` بلاطته. الإقلاع لا يناديها، وإنما ينادي إصلاحات محددة فقط.
- و`_seedScaleBarcodeTemplateIfMissing` تُنادى من ذيل `seedDefaultTemplates` وحده. **لهذا لم يصل «ملصق ميزان» قاعدةً قائمة قط.** حراستها بالاسم، وكانت ستعمل لو نوديت.
- قوالب 58mm/A5 الستة مسجلة في `kReadyTemplateFiles`، وتُستورد **فقط** من قائمة «قالب جديد» يدوياً.

### الإصلاح

`deployReadyTemplates` نفسها تضيف الناقص:
- يُضاف «ملصق ميزان» عبر `seedScaleBarcodeTemplateIfMissing`. أصبحت عامة بلا `_`، والسلوك نفسه.
- تُضاف الأصول الستة: `thermal58_sales_return`، `thermal58_kitchen`، `thermal58_shift_closing`، `thermal58_purchase_invoice`، `a5_sales_return`، `a5_purchase_invoice`.
- التكرار يُمنع بالاسم والفئة. مثلاً `id=16` «مرتجع مبيعات حراري — 58mm» المستورد يدوياً في sandbox لا يُكرَّر.
- كل ما يُضاف `isDefault=false`، فلا يتغير الحسم.

قيدان مقصودان:
- **لا يُنادى `seedDefaultTemplates` عند الإقلاع.** خطوتها `_migrateOldFormatElements` تحوّل عنصر `company_name` في **ملصقات الباركود** (مثل «ملصق كرتون كبير» `id=12` في sandbox) إلى `variable`، فيطبعه راسم الملصقات نصاً خاماً «company_name». هذا عطب كامن قائم كلما فُتح المصمم القديم، **ولم أصلحه**، ويثبت الاختبار أن النشر لا يمسّه.
- **لا يُفسد قرار البذرة.** البذرة تحرس بالنوع (`thermal/kitchen/shift_closing`) والفئة (`invoice/sales_return/purchase/purchase_return/barcode`). فلا يُضاف قالب إلا إذا كان نوعه وفئته المحروسان موجودين سلفاً، وإلا يُؤجَّل للإقلاع التالي. وقاعدة بلا أي قالب لا يُضاف إليها شيء. بدون هذا كانت إضافة «طلب مطبخ 58mm» إلى قاعدة لم تُبذر ستمنع بذر مطبخ 80mm إلى الأبد.

## (ج) ملصق `QA 58x40`: صفحة A4 ومعاينة بالاسم فقط

### تتبع المسار

1. [barcode_print_dialog.dart](../../lib/presentation/screens/products/widgets/barcode_print_dialog.dart) يستدعي `TemplatedInvoiceService.printBarcodeWithTemplate(templateId, directPrint: false)`، ثم `_TemplatedBarcodeLabels`. الصفحة تُبنى فعلاً بـ`PdfPageFormat(58mm, 40mm)`، أي أن MediaBox الملف سليم. commit `35b3c358` صادق في هذا الجزء.
2. البايتات تذهب إلى `PdfComputeHelper.layoutBytes`، ثم `Printing.layoutPdf(onLayout: (_) => bytes)` **بلا `format`**، فتأخذ الحزمة قيمتها الافتراضية `PdfPageFormat.standard` (A4).
3. على Windows (`printing-5.14.3/windows/print_job.cpp`)، تبني `printPdf` بنية `DEVMODE` من **`format` وحده**: `dmPaperSize=0` و`dmPaperWidth/Length` من عرض وطول `format`، وتمرّرها لـ`PrintDlg`. ثم ترسم `writeJob` كل صفحة PDF **بمقاسها الأصلي** عند `(-marginLeft, -marginTop)` بلا تحجيم.
4. **النتيجة:** ورقة A4 عليها ملصق 58×40 في الركن الأعلى الأيسر، وهي بالضبط [النتيجة الحية](<D:/qa/print_live2/scale_label_custom_test.pdf>). هذا **عيب كود** لا حد للطابعة. المسار القديم بلا قالب (`BarcodeLabelPrinter.print`، رول 50×25) والمسار المباشر (`Printing.directPrintPdf` في نفس الملف) كان فيهما العيب نفسه.
5. **المعاينة:** `LabelPagePreview` ترسم خلايا المقاس وتكتب في كل منها `item.name` فقط، ولا تعرف أن للقالب عناصر. هذا سبب «الاسم فقط بلا السعر ولا الباركود». أسماء الأنواع بين المحرر والراسم متطابقة (`product_name/barcode_image/product_price`)، فلا عطب في الربط.

### الإصلاح

- [pdf_compute_helper.dart](../../lib/services/printing/pdf_compute_helper.dart): `layoutPdf/layoutBytes/directPrintBytes` تقبل `format` وتمرّره للحزمة، وغيابه يُبقي `PdfPageFormat.standard` كما كان، فلا تغيير لأي منادٍ آخر. وأضيف `lastRequestedFormat` (`@visibleForTesting`) ليُثبَت المقاس المطلوب من السائق بلا طابعة.
- [template_barcode_labels.dart](../../lib/services/templated_invoice_service/template_barcode_labels.dart): المساران (الحوار والمباشر) يمرّران `format: labelFormat`، والمباشر صار عبر `PdfComputeHelper.directPrintBytes`.
- [barcode_label_printer.dart](../../lib/services/printing/barcode_label_printer.dart): المسار القديم يمرّر مقاس صفحة الرول.
- **المعاينة = الخرج:** [label_item_sample.dart](../../lib/services/printing/label_item_sample.dart) مصدر واحد لقيم الملصق، يستعمله الحوار للطباعة والمعاينة معاً. وتعرض [label_template_preview.dart](../../lib/presentation/screens/products/widgets/label_template_preview.dart) الجديدة القالب من `labelPaintOps`، وهي خطة الرسم نفسها التي يستعملها المحرر والمكتبة. يحمّل الحوار `LabelDesign` لكل قالب عبر `getLabelDesign` من المستودع، فلا يستورد presentation أي شيء من `data/database`. وأضيفت لـ`labelElementText` حالات `scale_*` بنص الراسم حرفياً (الوزن/سعر الوحدة/الإجمالي/تاريخ التعبئة)، وكانت تُعرض فارغة.
- **حد الطابعة:** مع `format` الصحيح يطلب التطبيق الآن من السائق ورقاً مخصصاً 58×40. سائق طابعة ملصقات حقيقي (Zebra/Xprinter/TSC) يقبله. أما `Microsoft Print to PDF` فقد يرفض المقاس المخصص ويعود إلى نموذجه الافتراضي A4. **إن ظهر ذلك في إعادة التحقق الحي فهو حد للسائق لا عيب كود**، ويُعالج بنموذج ورق مخصص في Windows أو بطابعة الملصقات. لم أشغّل طباعة حية في هذه الجولة (لم يُعَد بناء `PicPos.exe`).

## الاختبارات الجديدة

- [ready_template_deployment_test.dart](../../test/unit/ready_template_deployment_test.dart) (هجرة/ترقية على SQLite فيها البذرة القديمة):
  - البصمة تساوي البذرة الحية، في v1 وبعد الهجرة الآلية.
  - **صف sandbox الحرفي** (`id=4`، v2) يطابق البصمة، ومواضعه مشتقة، ويُرقّى.
  - ترقية v1 وv2 في المكان: المعرف والاسم والفئة و`isDefault` والربط باقية، والأعمدة `name/quantity/total`.
  - المطبوع قبل الترقية: «880.00» و«40.00» مقصوصة. وبعدها: كاملة في 5 صفوف، والاسم في سطر صفه. والصفحة 72mm حسب السياسة.
  - المعدَّل بتغيير خط، والمعدَّل بسحب عنصر في المحرر: لقطة العناصر لم تتغير حرفاً، ونسخة واحدة أضيفت بلا تكرار في الإقلاع التالي.
  - الناقص يُضاف: الميزان والخمسة الغائبة، ونسخة 58mm المستوردة يدوياً لا تُكرَّر. والتشغيل الثاني لا يغيّر شيئاً، والمحذوف بعد التسليم لا يعود.
  - «ملصق كرتون كبير» لا يُمسّ (`company_name` باقٍ).
  - قاعدة لم تُبذر: يُؤجَّل الحراري ثم تعمل البذرة كاملة، والإقلاع التالي يُكمل المؤجَّل.
  - **مسار الإقلاع الحقيقي:** قاعدة SQLite ملفية (`AppDatabase.withExecutor(NativeDatabase(file))`) مبذورة ومهاجرة بحال sandbox، تُغلق ثم يُعاد فتحها. عندها يمرّ `runBeforeOpen` على `deployReadyTemplates` بالأصول الحقيقية من `rootBundle`، فيُرقّى المرتجع ويُضاف الميزان وA5 بلا نسخة زائدة.
- [label_template_page_and_preview_test.dart](../../test/unit/label_template_page_and_preview_test.dart) (بايتات PDF وخطة الرسم):
  - MediaBox يساوي `58×40mm`، و`lastRequestedFormat` يساوي `58×40mm` لا A4.
  - كل كلمة من الاسم والسعر وقيمة الباركود في خطة المعاينة وصلت PDF داخل صندوق عنصرها.
  - خطوط الباركود (أكثر من 20 مستطيلاً) داخل صندوقه.
  - المسار المباشر والمسار القديم (رول 50×25) يطلبان مقاس الورق الصحيح.
  - نصوص عناصر الميزان في الخطة.
- [barcode_label_batch_dialog_test.dart](../../test/widget/barcode_label_batch_dialog_test.dart): قالب محفوظ تُرسم في معاينته عناصره الثلاثة («Milk» و«12.50» و«6221234567891») بنسبة 58:40.
- [startup_repairs_wired_test.dart](../../test/structural/startup_repairs_wired_test.dart): الإقلاع ينادي `deployReadyTemplates`.

## ما شُغّل فعلاً

بعد `. D:\qa\luna_tools.ps1`، كل الأوامر بـ`flutter test --concurrency=1 --dart-define=APP_BRAND=picpos`:

- **الحراس والملصقات والاختبارات الجديدة: `+119: All tests passed!`** وتشمل:
  - الحراس الستة: `file_size_ratchet_test`، `i18n_coverage_test`، `i18n_runtime_safety_test`، `dark_mode_guard_test`، `analytics_parity_test`، `presentation_db_import_guard_test`.
  - `template_files_are_complete_test`، `print_dialog_funnel_guard_test`، `startup_repairs_wired_test`.
  - الاختباران الجديدان.
  - اختبارات الملصقات: `label_design_store_test`، `label_editor_screen_test`، `scale_barcode_label_pdf_test`، `barcode_label_batch_dialog_test`، `scale_barcode_label_dialog_test`، `barcode_label_layout_test`، `label_scale_service_test`، `scale_barcode_encoder_test`.
- **`printing_characterization_test` + `seeded_templates_map_to_bands_test` + `test/print_audit`: `+161 ~2: All tests passed!`** الاختباران المتخطيان هما مصفوفتا التدقيق opt-in (`RUN_PRINT_AUDIT=1`). لم أشغّلهما بالمتغير لأنهما تكتبان فوق أدلة العامل السابق في `D:\qa\print_fix_F\`، ولأن `TemplateRenderPipeline` لم يتغير.
- **`flutter analyze lib`:** معلومتا `use_build_context_synchronously` القديمتان فقط.
- **التشغيل النهائي المجمّع** بعد آخر تعديل، لكل ما سبق في أمر واحد (الحراس الستة + الاختبارات الجديدة + الملصقات + `printing_characterization_test` + `seeded_templates_map_to_bands_test` + `test/print_audit`): **`+281 ~2: All tests passed!`**
- **مجموعة أوسع (78 ملفاً: `*template*`، `*print*`، `*seed*`، `*startup*` خارج print_audit):** النتيجة `+781 ~1 -9`. الإخفاقات التسعة **سابقة لهذا العمل ومستقلة عنه**:
  - ستة في `shift_template_wired_test`: حارس بنيوي يبحث عن مفاتيح `shift_*` نصاً في `templated_invoice_service.dart`، وهو ملف لم ألمسه.
  - `category_header_survives_template_test`: مسار المطبخ.
  - `go_blockers_template_tax_rate_not_hardcoded_test`: الأصل `thermal80_quick_sale.json` يطبع `:7%`.
  - `templated_receipt_qr_reaches_paper_test`: وسم QR.

  للتأكد عطّلتُ سطر `deployReadyTemplates` في الإقلاع مؤقتاً وأعدت تشغيل الملفات الثلاثة الأخيرة، فبقيت الإخفاقات الثلاثة كما هي، ثم أعدت السطر. لم أصلحها لأنها خارج النطاق.

## ما لم يُشغَّل والحدود

- **PG parity:** لم يُشغَّل، فلا حاوية خاصة على منفذ 58xxx في هذه الجولة. الكود استعلامات drift وإعداد `app_settings` فقط، ويُستعمل `importTemplateFromJson` على PG أصلاً من المكتبة. ومع ذلك يبقى الاختبار غير مُشغَّل.
- **إعادة التحقق الحي:** لم تُجرَ، فتحتاج بناء `PicPos.exe` جديداً. المتوقع عند أول إقلاع على sandbox:
  - يُرقّى `id=4` في مكانه (بصمته مثبتة باختبار الـfixture).
  - يُضاف «ملصق ميزان» والقوالب الأربعة الغائبة: مطبخ/وردية/مشتريات 58mm و«فاتورة مشتريات — A5»، وتُتخطى `id=14` و`id=16` الموجودتان.
  - يخرج ملصق `QA 58x40` بطلب ورق 58×40 من السائق، مع حد `Microsoft Print to PDF` أعلاه.
- **ملفات مُعدَّلة جانبياً:** `scale_barcode_label_pdf_test` يعيد كتابة [scale_label_preview.pdf](scale_label_2026-11-03/scale_label_preview.pdf) عند كل تشغيل (معرف PDF زمني). أعدته إلى نسخة HEAD بعد التشغيل. وأُضيف مجلد `test/fixtures/` جديداً.

## ملاحظات خارج النطاق (لم تُصلح)

1. **مسارات الطباعة المباشرة الحرارية لا تمرّر `format`:** `thermal_receipt_generator` و`template_pdf_renderer` و`_pushToPrinter` وغيرها، فتطلب ورق A4 من السائق. قد يغذّي سائق حراري 297mm ورقاً. الآلية نفسها، والحل نفسه (`PdfComputeHelper.directPrintBytes(format:)`)، ويستحق جولة مستقلة باختبار طابعة حقيقية.
2. **`_migrateOldFormatElements` تُفسد `company_name` في ملصقات الباركود** كلما فُتح المصمم القديم (انظر ب).
3. **`addLabelElement` يضع العنصر الجديد عند `y=2`** فوق الاسم، وهذا سبب «السعر متداخل مع الاسم» في `QA 58x40` (في sandbox: `product_price` و`product_name` كلاهما عند `(2,2)`). هذا تخطيط المستخدم، والمعاينة الجديدة تُظهر التداخل نفسه الذي سيُطبع.
4. **EAN-13 الموزون** يتطلب ضبط بادئة الوزن وطول PLU والمقسوم في الإعدادات. وربط طابعة بمسار المرتجع («غير محددة» في الحسم) إعداد لا كود.
5. **أصل `thermal80_sales_return.json`** فئته `receipt`، و`a4_sales_return.json` فئته `invoice`. يستحقان تصحيح الفئة في الأصل بقرار مستقل، فتغييرها يغيّر ما تستورده «قالب جديد».
