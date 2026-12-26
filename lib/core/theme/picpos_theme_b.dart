import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';
import 'picpos_metrics.dart';
import 'readable_colors.dart';

/// يحوّل الثيمَ القديمَ [base] إلى التصميم B: كثافةُ العناصر وشكلُ الجداول
/// والرقائق والتبويبات. الألوانُ والزوايا المشتركةُ باقيةٌ من [base].
///
/// طبقةٌ فوق القديم لا تعديلٌ له: القديمُ يبقى حرفيّاً لـ«البيع السريع»
/// (`QuickSaleClassicScope`)، فما يتغيّر هنا لا يصل إليه.
ThemeData applyPicPosDesignB(ThemeData base) {
  final dark = base.brightness == Brightness.dark;
  final muted = dark ? PicPosMetrics.b.mutedDark : PicPosMetrics.b.mutedLight;
  final ink = dark ? Colors.white : Colors.black;
  final brandInk = dark ? kBrandInkDark : AppColors.primary;
  final field = base.inputDecorationTheme.fillColor!;
  final line = base.dividerColor;

  final buttonText = GoogleFonts.cairo(
    fontSize: 13,
    fontWeight: FontWeight.w700,
  );
  final button = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(56, picposMinHeightFor(36))),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 14),
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    textStyle: WidgetStatePropertyAll(buttonText),
  );

  return base.copyWith(
    extensions: const [PicPosMetrics.b],
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: button.merge(base.elevatedButtonTheme.style),
    ),
    filledButtonTheme: FilledButtonThemeData(
      // المقاسُ وحدَه: لونٌ هنا يصبغ `FilledButton.tonal` في الفاتح بالأزرق.
      style: button.merge(base.filledButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button.merge(base.outlinedButtonTheme.style),
    ),
    textButtonTheme: TextButtonThemeData(
      style: button
          .copyWith(foregroundColor: WidgetStatePropertyAll(brandInk))
          .merge(base.textButtonTheme.style),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      // ٣٦ = سطرُ `bodyLarge` (‏١٥×١٫٦٥) + الحشوُ − ما تطرحه كثافةُ المنصّة.
      contentPadding: EdgeInsets.symmetric(
        horizontal: 12,
        vertical: (picposMinHeightFor(36) - 15 * 1.65) / 2,
      ),
    ),
    // رأسٌ بلون الحقل ونصٍّ خافت بدل الكحليّ المصمت؛ والصفُّ ٤٤–٤٨.
    dataTableTheme: base.dataTableTheme.copyWith(
      headingTextStyle: GoogleFonts.cairo(
        fontWeight: FontWeight.w800,
        fontSize: 11.5,
        color: muted,
      ),
      dataTextStyle: GoogleFonts.cairo(
        fontWeight: FontWeight.w700,
        fontSize: 13,
        color: ink,
      ),
      headingRowColor: WidgetStatePropertyAll(field),
      headingRowHeight: 38,
      dataRowMinHeight: 44,
      dataRowMaxHeight: 48,
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      side: BorderSide(color: line),
    ),
    tabBarTheme: base.tabBarTheme.copyWith(
      labelColor: brandInk,
      unselectedLabelColor: muted,
      labelStyle: buttonText.copyWith(fontWeight: FontWeight.w800),
      unselectedLabelStyle: buttonText,
      indicator: const UnderlineTabIndicator(
        borderSide: BorderSide(color: AppColors.primary, width: 2.5),
      ),
    ),
    dialogTheme: base.dialogTheme.copyWith(
      barrierColor: AppColors.primaryDark.withValues(alpha: .45),
    ),
  );
}