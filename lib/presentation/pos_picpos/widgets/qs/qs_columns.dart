import 'dart:math' as math;

/// عروضُ أعمدة البيع السريع الثلاثة: كتالوج 26% · وسط 52% · أيسر 22%.
///
/// العمودُ الأيسر ثابتُ النسبة؛ والمقبضُ (أو قفلُ العرض من الإعدادات) يوزّع
/// الباقي بين الكتالوج والوسط. والحدودُ الدنيا بالبكسل تغلب النسبَ في النوافذ
/// الضيّقة.
class QsColumns {
  final double catalog;
  final double center;
  final double side;

  const QsColumns._(this.catalog, this.center, this.side);

  /// عرضُ مقبض السحب (أو الفاصل حين يُقفل العرض) وفاصلُ العمود الأيسر.
  static const double handle = 12;
  static const double gap = 6;

  /// نصيبُ الوسط من عرض الشاشة.
  static const double defaultCenterShare = 0.52;
  static const double minCenterShare = 0.40;
  static const double maxCenterShare = 0.60;

  static const double _sideShare = 0.22;
  static const double _minSide = 244;
  static const double _maxSide = 400;
  static const double _minCatalog = 250;

  static double clampShare(double share) =>
      share.clamp(minCenterShare, maxCenterShare);

  factory QsColumns.of(double width, {required double centerShare}) {
    final usable = math.max(0.0, width - handle - gap);
    final side = math.min(
      (width * _sideShare).clamp(_minSide, _maxSide),
      usable / 2,
    );
    final rest = usable - side;
    final center = math.min(
      width * clampShare(centerShare),
      math.max(rest / 2, rest - _minCatalog),
    );
    return QsColumns._(rest - center, center, side);
  }

  /// أعمدةُ بطاقات الأصناف: إعدادُ `pos_grid_columns` ([configured]) ضُبط حين
  /// كانت الشبكةُ نصفَ الشاشة، فيُقصّ هنا كي لا تضيق البطاقةُ عن حدّ القراءة.
  int gridColumns(int configured) {
    const card = 92.0;
    return math.max(2, math.min(configured, (catalog - 16) ~/ card));
  }
}
