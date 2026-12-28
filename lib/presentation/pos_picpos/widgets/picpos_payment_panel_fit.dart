part of 'picpos_payment_panel.dart';

/// مقاسُ أزرار العمود الأيسر بحسب ارتفاعه: تظهر عملياتُ الفاتورة كلُّها دون
/// تمرير ما أمكن، ولا يتجاوز الزرُّ الارتفاعَ المضبوط في الإعدادات.
class _PanelFit {
  final double button;

  /// هوامشُ أضيق، وفاصلٌ بدل عنوانَي القسمين.
  final bool compact;

  const _PanelFit({required this.button, required this.compact});

  /// تسعةُ صفوفِ أزرارٍ، وزرُّ الدفع، وصفُّ الطرق المختصرة.
  static const int _rows = 11;

  /// ما ليس صفَّ أزرار (البطاقةُ والعناوينُ والملخصُ بثلاثة أسطر والهوامش)،
  /// مَقيساً بمقياس 1.
  static const double _roomyRest = 384;
  static const double _compactRest = 266;

  static const double _roomyMin = 28;
  static const double _compactMin = 26;

  factory _PanelFit.of(
    double height, {
    required double configured,
    required double scale,
  }) {
    final roomy = (height - _roomyRest * scale) / _rows;
    if (roomy >= math.min(configured, _roomyMin)) {
      return _PanelFit(button: math.min(configured, roomy), compact: false);
    }
    final tight = (height - _compactRest * scale) / _rows;
    return _PanelFit(
      button: math.min(configured, math.max(tight, _compactMin)),
      compact: true,
    );
  }
}