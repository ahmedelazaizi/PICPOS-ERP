// «عكس الملصق أفقياً (مرآة)»: يعوّض طابعاتٍ (Xprinter XP-490B / XP-365B عبر
// تعريف ويندوز) تعكس الصفحة. يُخزَّن في جدول الإعدادات (مفتاح/قيمة) ويُطبَّق
// عند توليد PDF ملصقات الباركود فقط — لا إيصالات ولا مطبخ ولا وثائق أخرى.
// الملف بلا اعتماد على قاعدة البيانات؛ القراءة في `label_mirror_setting.dart`.
import 'package:flutter/widgets.dart' show Matrix4;
import 'package:pdf/widgets.dart' as pw;

const kLabelMirrorSettingKey = 'barcode_label_mirror_horizontal';

abstract final class LabelMirror {
  /// قيمة الإعداد الخام ⇒ مفعّل؟ (غياب/غير `true` ⇒ معطّل).
  static bool parse(String? raw) => raw?.trim() == 'true';

  /// يقلب [child] أفقياً حول منتصف عرضه [width] (عرض المساحة المتاحة للصفحة).
  /// `mirror == false` ⇒ يرجع [child] نفسه بلا أي تغيير.
  static pw.Widget apply(
    pw.Widget child, {
    required bool mirror,
    required double width,
  }) {
    if (!mirror) return child;
    return pw.Transform(
      transform: Matrix4.diagonal3Values(-1, 1, 1),
      alignment: pw.Alignment.center,
      child: pw.SizedBox(
        width: width,
        child: pw.Align(alignment: pw.Alignment.topLeft, child: child),
      ),
    );
  }
}
