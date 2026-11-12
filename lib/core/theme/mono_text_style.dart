import 'package:flutter/painting.dart';

/// نمط خطّ أحادي المسافة محلّي (بديل خطّ JetBrains Mono من الشبكة الذي لا يوجد
/// ضمن الأصول ويرمي استثناء عند تعطيل الجلب وقت التشغيل). لا يعتمد على شبكة.
TextStyle monoTextStyle({
  double? fontSize,
  FontWeight? fontWeight,
  Color? color,
  double? letterSpacing,
  double? height,
}) =>
    TextStyle(
      fontFamily: 'Consolas',
      fontFamilyFallback: const ['Cascadia Mono', 'Courier New', 'monospace'],
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
    );