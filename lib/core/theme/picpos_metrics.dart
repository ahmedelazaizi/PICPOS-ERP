import 'package:flutter/material.dart';

/// أيُّ تصميمٍ يُرسَم به هذا الفرعُ من الشجرة: B، أم القديمُ المجمَّد.
///
/// يُحمَل في `ThemeData.extensions`، فيصل إلى الحوارات والقوائم المنبثقة مع
/// الثيم نفسِه (`InheritedTheme.capture`). ومكوّناتُ `picpos_shell` المشتركةُ
/// تقرأ مقاساتِها منه، فيُرسَم الحوارُ الواحدُ بالقديم حين يُفتح من «البيع
/// السريع» وبـB حين يُفتح من سواه.
///
/// وثيمٌ بلا هذا المُلحق (اختبارٌ يبني `MaterialApp` عارياً) = B.
@immutable
class PicPosMetrics extends ThemeExtension<PicPosMetrics> {
  const PicPosMetrics._({
    required this.isClassic,
    required this.mutedLight,
    required this.mutedDark,
    required this.dialogFieldHeight,
    required this.dialogLabelSize,
    required this.dialogActionPadding,
    required this.tabHeight,
    required this.pillHeight,
  });

  /// التصميمُ القديم كما كان عند `fa5bb78de` — ملاحظةُ الشركة ١. **لا يُعدَّل.**
  static const classic = PicPosMetrics._(
    isClassic: true,
    mutedLight: Color(0xFF6B7280),
    mutedDark: Color(0xFFB8C4D6),
    dialogFieldHeight: 42,
    dialogLabelSize: 11,
    dialogActionPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 13),
    tabHeight: 50,
    pillHeight: 40,
  );

  /// التصميمُ B (`_shared/picpos.css` و`dialogs.css`).
  static const b = PicPosMetrics._(
    isClassic: false,
    mutedLight: Color(0xFF5B6472),
    mutedDark: Color(0xFF94A3B8),
    dialogFieldHeight: 36,
    dialogLabelSize: 12,
    dialogActionPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 11),
    tabHeight: 44,
    pillHeight: 36,
  );

  final bool isClassic;

  /// النصُّ الخافت في الوضعين.
  final Color mutedLight;
  final Color mutedDark;

  final double dialogFieldHeight;
  final double dialogLabelSize;
  final EdgeInsets dialogActionPadding;

  /// التبويباتُ الداخليّة، ورقائقُ شريط الفلاتر.
  final double tabHeight;
  final double pillHeight;

  static PicPosMetrics of(BuildContext context) =>
      Theme.of(context).extension<PicPosMetrics>() ?? b;

  @override
  PicPosMetrics copyWith() => this;

  @override
  PicPosMetrics lerp(PicPosMetrics? other, double t) =>
      t < .5 ? this : (other ?? this);
}

/// الحدُّ الأدنى الذي يُكتب في نمط الزرّ كي يُرسَم بارتفاع [height] فعلاً.
///
/// كثافةُ ويندوز `compact` تطرح ٨ من `minimumSize` المكتوب: ٤٢ تُرسَم ٣٤.
double picposMinHeightFor(double height) =>
    height - VisualDensity.adaptivePlatformDensity.baseSizeAdjustment.dy;