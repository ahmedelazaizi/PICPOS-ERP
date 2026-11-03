# تقرير فرق معاينة القالب وPDF — أشرطة الفواصل

## النتيجة والسبب

في `SheetPreviewView` كان `PaintKind.line` يرسم `Rect` ممتلئًا بعرض العنصر وارتفاعه المخزّن، وباللون الداكن الثابت `_ink`. أما `PdfPainter` فيرسم خطًا أفقيًا متمركزًا داخل صندوق العملية بسماكة `0.5pt`، ويستخدم `colorHex` أو الأسود عند غيابه. لذلك كانت عناصر الفاصل ذات الارتفاع الكبير تظهر كأشرطة سوداء في المعاينة ولا تظهر كذلك في PDF.

عُدّل فرع الخط في المعاينة فقط: يرسم الآن خط stroke أفقيًا في منتصف الصندوق، بسماكة `0.5pt` محوّلة بمقياس المعاينة (`0.5 * 0.3528 * previewPixelsPerMm`) ولون يطابق قاعدة `PdfPainter`. بقيت أنواع الرسم الأخرى كما كانت.

## فحص الأصول والخطة

أُضيف `test/widget/sheet_preview_line_parity_test.dart` لفحص أصول 58mm و80mm وA5، القديمة والجديدة التي لها عناصر خطوط. يبني الاختبار المستند وصفحات التخطيط والخطة، ويفحص حدود هندسة الخط ويمرر نفس عناصر `PaintOp` إلى الودجت. بعض الأصول، ومنها `thermal58_shift_closing.json` و`thermal80_sales_return.json`، لا تتضمن عناصر `line` في المسار الذي يبنيه `TemplateMapper`؛ في هذه الحالة يستخدم الاختبار عملية اختبارية ذات شكل `PaintOp` لتغطية سلوك الرسم.

## التحقق المنفذ

- نجحت الاختبارات السابقة: `test/widget/print_test_screen_test.dart` و`test/unit/printing_layout_v2_test.dart` و`test/unit/printing_characterization_test.dart`.
- نجح تشغيل مجموعة التحقق المطلوبة معًا: اختبار الهندسة الجديد، `print_test_screen_test.dart`، `printing_layout_v2_test.dart`، `printing_characterization_test.dart`، والحراس الستة (`file_size_ratchet_test` و`i18n_coverage_test` و`i18n_runtime_safety_test` و`dark_mode_guard_test` و`analytics_parity_test` و`presentation_db_import_guard_test`). النتيجة `All tests passed!` بعد أن أكمل التغيير المتزامن في `en.json` مفاتيح باركود الميزان.
- `flutter analyze lib` انتهى بالرمز 1 مع المعلومتين المعروفَتين فقط: `use_build_context_synchronously` في `purchase_returns_picpos_logic.dart:48` و`sales_returns_picpos_logic.dart:84`. أزيل التحذير الذي أضافه التعديل (`fill` غير المستخدم) وصُحح تحويل سماكة النقطة.

## التحقق المرئي والحدود

حوّلت PDF المرجعي الموجود في `D:\\qa\\print_live3\\return_58mm_preview.pdf` إلى صورة باستيراد `tool/print_audit/render_scale_label.py` عبر `importlib` واستخدام `render_page`. الصورة الناتجة خارج المشروع: `D:\\qa\\print_live3\\return_58mm_preview_importlib.png` (312×941). قارنتها بصريًا مع لقطة المعاينة المقدمة: الـPDF نظيف والفواصل فيه خطوط رفيعة، بينما اللقطة القديمة للمعاينة تُظهر المستطيلات السوداء. لم تُنشأ PDFs جديدة لكل الأصول؛ استُخدمت المخرجات المرجعية المتاحة فقط.

اختبار widget parameterized يبني خطط الأصول التي تغطي 58mm و80mm وA5 ويقارن هندسة `PaintOp` في الخطة (التي يستهلكها PDF) مع العمليات التي تمررها المعاينة، ثم يبني `SheetPreviewView` ويتحقق من عدم وجود استثناء. لا يعتمد الاختبار على لقطة بكسلية ثابتة؛ محاولة التقاط صورة `RepaintBoundary` علقت، فاستُبعد الالتقاط وأُعيد الاختبار بنجاح. وعليه، إثبات عدم الملء البكسلي مصدره فحص كود الرسم مع نجاح widget لا golden بكسلي. لا يوجد دليل على اختلاف آخر؛ لم تُقارن PDFs مولدة حديثًا لكل قالب.

## نطاق الملفات

التعديل المقصود محصور في `lib/presentation/print_test_picpos/widgets/sheet_preview_view.dart` والاختبار الجديد `test/widget/sheet_preview_line_parity_test.dart` وهذا التقرير. لم تُمس ملفات POS ولا ملفات إعداد/نافذة باركود الميزان التابعة للعاملين الآخرين، ولم تُجرَ تغييرات schema أو build_runner أو git history.
