// رموزُ المقاسات المضغوطة لفاتورتَي المبيعات والمشتريات (PicPos).
//
// المرجع: معاينة المالك المعتمدة `D:\qa\mockups\invoice_layout\index.html`
// (قسم «رموز المقاسات») — قرارُ المالك: «نُصغّر الفاتورة والخطوطَ والأزرارَ
// والخانات بحيث تبقى متناسقةً مع القائمة الجانبية» (خطّ ١٣ وارتفاعُ ٣٦).
//
// ⚠️ ثوابتُ عرضٍ خالصة: لا منطقَ مالياً ولا قراءةَ قاعدة. وتُعمَّم على
// الفاتورتَين وحدَهما الآن (قرارُ المالك)، فلا تستوردها شاشةٌ أخرى.
//
// القيمُ عند مقياس خطٍّ ١٫٠. وعند مقياس S: الخطوطُ ×S والارتفاعاتُ
// ×(١+٠٫٧(S−١)) — فعند ١٫٣ تبقى الأهدافُ ≥ ٣٦×١٫٢١ ≈ ٤٣٫٦.
import 'package:flutter/widgets.dart';

/// رموزُ كثافةٍ واحدةٌ — [compact] الافتراضيُّ الجديد و[touch] لوضع اللمس.
@immutable
class PicPosInvoiceDensity {
  const PicPosInvoiceDensity._({
    required this.fieldLabel,
    required this.fieldText,
    required this.number,
    required this.button,
    required this.grandTotal,
    required this.fieldHeight,
    required this.buttonHeight,
    required this.rowPad,
    required this.cellPad,
    required this.gap,
  });

  /// خطُّ التسميات (عناوين الخانات ورؤوس الأعمدة) — `--fsl`.
  final double fieldLabel;

  /// خطُّ النصّ داخل الحقول والقوائم — `--fsi`.
  final double fieldText;

  /// خطُّ الأرقام (الكمّيّة والسعر والإجمالي) — `--fsn`.
  final double number;

  /// خطُّ الأزرار — `--fsb`.
  final double button;

  /// خطُّ «الإجمالي النهائي» وحدَه — `--fst`.
  final double grandTotal;

  /// ارتفاعُ الحقل — `--hf`: ٣٦ مكتبيّاً (الحدُّ الأدنى) و٤٤ للمس.
  final double fieldHeight;

  /// ارتفاعُ الزرّ — `--hb`.
  final double buttonHeight;

  /// حشوُ صفّ الجدول — `--rp`.
  final double rowPad;

  /// حشوُ الخليّة والبطاقة — `--pd`.
  final double cellPad;

  /// الفجوةُ بين العناصر — `--gp`.
  final double gap;

  /// المضغوطُ — الافتراضيُّ الجديد (خطّ ١٣ كالقائمة الجانبية).
  static const compact = PicPosInvoiceDensity._(
    fieldLabel: 12,
    fieldText: 13,
    number: 13,
    button: 13,
    grandTotal: 17,
    fieldHeight: 36,
    buttonHeight: 36,
    rowPad: 3,
    cellPad: 6,
    gap: 6,
  );

  /// وضعُ اللمس — الخطوطُ مضغوطةٌ والأهدافُ ٤٤.
  static const touch = PicPosInvoiceDensity._(
    fieldLabel: 12,
    fieldText: 13,
    number: 13,
    button: 13,
    grandTotal: 17,
    fieldHeight: 44,
    buttonHeight: 44,
    rowPad: 3,
    cellPad: 6,
    gap: 6,
  );

  /// الكثافةُ بحسب وضع اللمس.
  static PicPosInvoiceDensity of({required bool touchMode}) =>
      touchMode ? touch : compact;

  /// مُضاعِفُ الارتفاع عند مقياس خطٍّ [textScale] — `1+0.7(S−1)`.
  static double heightScale(double textScale) =>
      textScale <= 1 ? 1.0 : 1 + 0.7 * (textScale - 1);

  /// ارتفاعُ الحقل بعد مقياس الخطّ.
  double fieldHeightAt(double textScale) =>
      fieldHeight * heightScale(textScale);

  /// ارتفاعُ الزرّ بعد مقياس الخطّ.
  double buttonHeightAt(double textScale) =>
      buttonHeight * heightScale(textScale);

  /// ارتفاعُ خليّة الترويسة (تسميةٌ + قيمة) — خطّيٌّ مع المقياس حتى لا يُقصّ
  /// النصُّ عند ١٫٣ (الخطُّ ينمو ×S لا ×heightScale).
  double headerCellHeightAt(double textScale) =>
      (headerCellHeight * (textScale < 1 ? 1.0 : textScale)).ceilToDouble();

  /// ارتفاعُ خليّة الترويسة عند ١٫٠.
  double get headerCellHeight => 72;
}

/// ارتفاعٌ تقديريٌّ لسطر الجدول (مقيسٌ بخطّ Cairo: حقلٌ ٣٦ + حشوٌ + سطرا الإجمالي) — لتمرير الجدول
/// إلى سطرٍ مكرَّرٍ في منتصفه قبل أن يُبنى.
const double kPicPosLineRowExtent = 46;

/// عرضُ عمود الصنف الأدنى (بكسل) قبل دمج «الوحدة» داخل خانته.
const double kPicPosNameColumnMin = 210;

/// الحدّان الأدنيان لعرض الجدول (مضغوط): كاملاً ٧٩٦ ومدمجَ الوحدة ٦٣٨ (بجانب
/// عمود بيانات المستند عند 1100×700).
const double kPicPosTableMinFull = 796;
const double kPicPosTableMinMerged = 638;

/// هل تُدمَج الوحدةُ داخل خانة الصنف؟ يُقدَّر عرضُ عمود الصنف من أوزان
/// الأعمدة (نفسِها في الرأس والصفوف) مطروحاً منها عمودُ الحذف (٤٢) والحشو.
bool picPosUnitMerged({
  required double width,
  required int nameFlex,
  required bool hasDiscount,
  required double textScale,
}) {
  // مجموعُ الأوزان: # ٤ + الصنف + الوحدة ١٠ + كمّيّة ١٨ + سعر ١٥ + (خصم ١٤)
  // + ضريبة ١٢ + إجمالي ١٤.
  final total = 4 + nameFlex + 10 + 18 + 15 + (hasDiscount ? 14 : 0) + 12 + 14;
  final usable = width - 42 - 12;
  final nameWidth = usable * nameFlex / total;
  return nameWidth < kPicPosNameColumnMin * (textScale < 1 ? 1.0 : textScale);
}

/// عرضُ الجدول الأدنى — دونه يتمرّر أفقيّاً داخل بطاقته وحدَها.
double picPosTableMinWidth({required bool merged, required double textScale}) =>
    (merged ? kPicPosTableMinMerged : kPicPosTableMinFull) *
    (textScale < 1 ? 1.0 : textScale);

/// نقطةُ تحوّل الترويسة من صفَّين إلى **ثلاثة أعمدة** — تُقاس بعرض **الحاوية**
/// لا النافذة (فتتبدّل فورَ طيّ القائمة)، وتتضاعف بنسبة مقياس الخط.
const double kPicPosHeaderThreeColumnsBelow = 1040;

/// عرضُ الحاوية الذي تتحوّل عنده الترويسة لثلاثة أعمدة بمقياس [textScale].
double picPosHeaderBreakpoint(double textScale) =>
    kPicPosHeaderThreeColumnsBelow * (textScale < 1 ? 1.0 : textScale);

/// هل تُعرَض الترويسة بثلاثة أعمدة؟
bool picPosHeaderIsThreeColumns(double containerWidth, double textScale) =>
    containerWidth < picPosHeaderBreakpoint(textScale);
