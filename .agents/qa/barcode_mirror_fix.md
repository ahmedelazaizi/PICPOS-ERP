# تقرير: بلاغ «الباركود معكوس على الملصق»

## تحديث: خيار «عكس الملصق أفقياً (مرآة)» (قرار المالك)
المالك قرّر إضافة خيار تعويضي (افتراضه **معطّل**) لأن تعريف الطابعة الأرجح أنه يعكس الخرج.
- **التخزين:** جدول الإعدادات الحالي، المفتاح `barcode_label_mirror_horizontal` (قيمة `true`/غيرها). لا تغيير في مخطط Drift.
- **التطبيق:** عند توليد PDF ملصقات الباركود فقط، بقلب الصفحة أفقياً (`Transform` بمصفوفة x=-1 حول منتصف عرض الصفحة) في `BarcodeLabelPrinter.buildDocument(mirror:)` (ملصق الأصناف، و`print()`/`remote_label_print` يقرآن الإعداد) وفي `printBarcodeWithTemplate` (قالب الميزان، يقرأ الإعداد من `db`). لا أثر على ESC/POS أو المطبخ أو أي وثيقة أخرى.
- **الملفات:** `lib/services/printing/label_mirror.dart` (القلب + المفتاح، بلا اعتماد على قاعدة البيانات، ويُعاد تصديره من `pdf_compute_helper.dart` كي لا يكبر `templated_invoice_service.dart` فوق سقف الـratchet)، `label_mirror_setting.dart` (قراءة الإعداد)، `presentation/screens/products/widgets/label_mirror_switch.dart` (المفتاح في الواجهة)، وتوصيله في `barcode_label_batch_dialog.dart` و`barcode_print_dialog.dart` (الحفظ عبر `settingsRepositoryProvider`، فلا استيراد لـ data/database في الواجهة).
- **المعاينة:** تبقى كما هي؛ نص المفتاح يوضح أن الأثر على الطباعة فقط.
- **النصوص:** عربي في الكود + إضافة يدوية لثلاثة أسطر في `assets/i18n/en.json` (عنوان المفتاح ووصفه).
- **الاختبارات:** وُسّع `test/unit/barcode_label_not_mirrored_test.dart` (يقرأ مصفوفات `cm` فيرى القلب): عند التفعيل تنعكس القضبان حول منتصف الصفحة (ملصق الأصناف Code128، وقالب الميزان EAN13 وCode128) على 2×3 و3×4 بوصة، وعند التعطيل/الغياب لا يتغير شيء ولا توجد مصفوفة قلب. فشلت أولاً (لا يوجد `mirror` أصلاً ⇒ خطأ تصريف) ثم نجحت.
- **تنبيه:** إن كان التعريف يعكس فعلاً فالتفعيل يعيد الاتجاه الصحيح؛ وإن لم يكن (الأرجح غيرها) فسيخرج معكوساً. جرّب بملصق واحد على الطابعة الفعلية (لم أجرّب طابعة).

---
## التقرير الأصلي (قبل الخيار)

## الخلاصة
**لم أجد في كود التطبيق أي موضع يعكس الباركود، فلم أغيّر أي ملف في `lib/`.** لا يوجد فشل أولاً لأنه لا يوجد عيب قابل للتكرار في الكود. أضفتُ اختباراً حارساً يقيس القضبان الفعلية داخل الـPDF ويثبت أنها غير معكوسة، وهو يفشل إن حدث عكس (جُرّب بعكس مؤقت ثم أُلغي).

## ما فحصته
- مساران للملصقات، وكلاهما صفحة `pw.TextDirection.rtl` ويرسم الباركود بـ`pw.BarcodeWidget`:
  - `lib/services/printing/barcode_label_printer.dart` (ملصق الأصناف، Code128)
  - `lib/services/templated_invoice_service/template_barcode_labels.dart` (قالب الميزان، EAN13/Code128 وغيرهما)
- حزمة `pdf` 3.12: `BarcodeWidget` يرسم من `Barcode.make` يساراً لليمين دون اعتبار لـ`TextDirection`. جربتُ Stack/Positioned/Column تحت RTL وLTR فخرجت إحداثيات القضبان متطابقة.
- لا يوجد في `lib` أي Transform/mirror/flip/reverse للباركود، ولا أي وسيط يقلب المصفوفة.
- صورة `scale_label_crop.png` في docs تُظهر باركوداً طبيعياً. لم ألمس `scale_label_preview.pdf`.

## أي مسار تستعمله XP-490B / XP-365B فعلاً
**مسار PDF عبر تعريف ويندوز**: `Printing.directPrintPdf` / `layoutPdf` في `pdf_compute_helper.dart`، بطابعة غرض `barcode`. الكود لا يولّد TSPL ولا ZPL ولا CPCL ولا ESC/POS للملصقات، ولا يضبط `DIRECTION` أو `MIRROR`. فالقلب إن حدث فعلياً فمصدره خارج الكود: خيار **Mirror / Print direction / Flip** في تفضيلات تعريف الطابعة، أو اتجاه الورق (Orientation) أو نموذج ورق مخصص. هذا استنتاج من الكود ولم أجرّب طابعة فعلية. التوصية: افتح تفضيلات تعريف XP-490B وعطّل Mirror، وتأكد من تطابق مقاس الورق المخصص مع الملصق.
مسار ESC/POS (`packages/picpos_device`) خاص بالإيصالات وخارج النطاق، ولم أغيّره ولم أضف له اختباراً.

## الاختبار المضاف
`test/unit/barcode_label_not_mirrored_test.dart` (يقرأ بايتات الـPDF الناتجة ويقارن ترتيب القضبان بالمرجع `Barcode.make`):

| النوع | 2×3 بوصة | 3×4 بوصة |
|---|---|---|
| ملصق الأصناف Code128 (RTL) | مغطى | مغطى |
| قالب الميزان EAN13 (RTL) + ترتيب الأرقام تحته | مغطى | مغطى |
| قالب الميزان Code128 (RTL) | مغطى | مغطى |
| TSPL / ZPL / CPCL | غير موجود في الكود، لا اختبار | |
| ESC/POS للملصقات | غير موجود (ESC/POS للإيصالات فقط، خارج النطاق) | |
| QR على الملصق | غير مغطى | |
| تعريف الطابعة نفسه (Mirror في السائق) | غير قابل للاختبار آلياً | |

الحارس نفسه: بعكس مؤقت لبيانات Code128 في `template_barcode_labels.dart` فشل اختبارا Code128 للقالب (2×3 و3×4)، ثم أُعيد الملف كما كان (`git diff` فارغ له). ترتيب الأرقام يُتحقق منه بنمط تكرار الغلافات لا بقراءة نصية، وهو للمسار EAN13 فقط.

## الفحوص
- `flutter test` لـ: الاختبار الجديد، `barcode_label_layout_test`، `printing_characterization_test`، `test/structural` — نجحت (952 اختباراً)، والبصمات الذهبية لم تتغير.
- `flutter analyze lib`: ملاحظتان معروفتان فقط (`use_build_context_synchronously` في purchase/sales returns).
- لم أشغّل `test/unit/scale_barcode_label_pdf_test.dart` لأنه يكتب فوق `scale_label_preview.pdf` (تعديل المالك غير الملتزم).
- لم أعدّل `printing_service.dart` ولا `cash_tender_tag.dart` ولا Drift/pubspec/ratchet، ولم أعمل commit.
