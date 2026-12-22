// لونُ المحتوى فوق تعبئةٍ ملوَّنة (زرّ «التالي»، شارات الخطوات): في الفاتح يبقى
// لونُ الثيم كما هو، وفي الداكن يُختار الأبيضُ أو الداكنُ بأعلى تباينٍ فعليٍّ مع
// التعبئة (≥ 4.5:1 متى أمكن) لأنّ onPrimary الداكن كحليٌّ فوق أزرقٍ ثابت.
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../picpos_shell/picpos_surface.dart';

/// نسبةُ التباين WCAG بين لونين معتمَين (1..21).
double firstRunContrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// لونُ نصّ/أيقونة مقروءٌ فوق [fill]؛ [themeOn] هو onPrimary للفاتح.
Color firstRunOnFill(BuildContext context, Color fill, Color themeOn) {
  if (!context.picposIsDark) return themeOn;
  const light = AppColors.textOnPrimary;
  const darkInk = Color(0xFF0B1220);
  return firstRunContrastRatio(light, fill) >= firstRunContrastRatio(darkInk, fill)
      ? light
      : darkInk;
}