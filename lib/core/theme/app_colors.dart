import 'package:flutter/material.dart';

/// Professional color palette for the POS system.
///
/// ── لوحة PicPos ──────────────────────────────────────────────────────────
///   PicPos — أزرق:    #012258 (غامق) / #0250D3 (أساسي) / #4A80E8 (فاتح)
///
/// لونا PicPos الغامق والأساسي **مسحوبين من ملف اللوجو نفسه** (أكثر لونين
/// تكراراً فيه)، مش مقدَّرين بالعين. الفاتح مشتق منهم.
///
/// كل لون هنا `const`: الألوان دي مستخدمة ٤٥٣٧ مرة عبر ٣٥٥ ملف، منهم ~٤٩١
/// جوّه سياق `const` زي `const Icon(..., color: AppColors.primary)`. أي لون
/// يبطل `const` بيحوّل كل المواضع دي لأخطاء ترجمة — متخليش أي لون getter.
class AppColors {
  AppColors._();

  // Primary Colors
  static const Color primary = Color(0xFF0250D3);
  static const Color primaryDark = Color(0xFF012258);
  static const Color primaryLight = Color(0xFF4A80E8);

  // Secondary Colors
  static const Color secondary = Color(0xFF1E293B); // Slate
  static const Color secondaryDark = Color(0xFF0F172A);
  static const Color secondaryLight = Color(0xFF334155);

  // Semantic Colors
  static const Color success = Color(0xFF22C55E); // Green
  static const Color successDark = Color(0xFF16A34A);
  static const Color warning = Color(0xFFF59E0B); // Amber
  static const Color warningDark = Color(0xFFD97706);
  static const Color error = Color(0xFFEF4444); // Red
  static const Color errorLight = Color(0xFFFEE2E2);
  static const Color errorDark = Color(0xFFDC2626);
  // مشتق من لون العلامة الفاتح.
  static const Color info = Color(0xFF4A80E8);
  static const Color booking = Color(
    0xFF8B5CF6,
  ); // Purple (Vibrant Purple for booking)
  static const Color bookingDark = Color(0xFF7C3AED);

  /// Theme-aware semantic status colors shared by dashboards and forms.
  static Color statusSuccess(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? successDark : success;
  static Color statusWarning(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? warningDark : warning;
  static Color statusError(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? errorDark : error;
  static Color statusInfo(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? primaryLight : info;

  // Surface Colors
  static const Color surface = Color(0xFFF8FAFC); // Slate 50
  static const Color surfaceDark = Color(0xFF012258);
  static const Color card = Colors.white;

  /// ⚠️ **يطابق `PicPosTheme._cardDark` عمداً.**
  ///
  /// كان `#0A2E63` وهو **لا يظهر في أيّ مكانٍ آخرَ من الشجرة**: ثيمُ PicPos
  /// يرسم بطاقاته بـ`#121C2E`. فكانت الشاشةُ الواحدةُ تحمل لونَي بطاقةٍ —
  /// ما يأخذ لونَه من الثيم، وما يأخذه من `picposCard` عبر هذا الثابت.
  /// وهو ما ظهر في صور المالك 2026-08-24.
  ///
  /// والقيمةُ الجديدةُ هي عينُ `--card` الداكنة في تصميم الإعدادات.
  static const Color cardDark = Color(0xFF121C2E);

  // Text Colors - Light Mode (All text should be BLACK for maximum readability)
  static const Color textPrimary = Color(
    0xFF000000,
  ); // Pure black for light mode
  static const Color textPrimaryDark = Color(
    0xFFFFFFFF,
  ); // Pure white for dark mode
  static const Color textSecondary = Color(0xFF374151); // Dark gray
  static const Color textMuted = Color(0xFF6B7280); // Medium gray
  static const textSecondaryDark = Color(0xFFCBD5E1),
      textMutedDark = Color(0xFFB8C4D6);
  static const Color textOnPrimary = Colors.white;
  static const Color textOnDark = Colors.white; // For text on dark backgrounds

  // Text Container for dark backgrounds (white frame/card)
  static const Color textContainerLight =
      Colors.white; // White background for text on dark
  static const Color textContainerBorder = Color(0xFFE5E7EB); // Light border

  // Border Colors
  static const Color border = Color(0xFFE2E8F0);

  /// ⚠️ **يطابق `PicPosTheme._hairlineDark` عمداً.**
  ///
  /// كان `#0250D3` — وهو لونُ العلامةِ الأساسيُّ لا لونَ حدّ. وثيمُ PicPos
  /// يرسم حدودَه بـ`#243247`، فكانت الشاشةُ الواحدةُ تحمل حدَّين: رماديّاً
  /// خافتاً من الثيم، وأزرقَ ساطعاً ممّا يقرأ هذا الثابت. والحدُّ بلونِ
  /// العلامةِ يسحب العينَ إلى الإطار بدلَ المحتوى.
  ///
  /// والقيمةُ الجديدةُ هي عينُ `--hairline` الداكنة في تصميم الإعدادات.
  static const Color borderDark = Color(0xFF243247);

  // Gradients - UralCash Brand
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primary, primaryDark],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient successGradient = LinearGradient(
    colors: [success, successDark],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient errorGradient = LinearGradient(
    colors: [error, errorDark],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient brandGradient = LinearGradient(
    colors: [primaryDark, primaryLight],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // POS Specific Colors
  static const Color posBackground = Color(0xFFF1F5F9);
  static const Color posCard = Colors.white;
  static const Color posCategoryActive = primary;
  static const Color posCategoryInactive = Color(0xFFE2E8F0);
  static const Color posPrice = success;
  static const Color posPriceDark = Color(
    0xFF4ADE80,
  ); // Brighter Green for Dark Mode
  static const Color posDiscount = error;
  static const Color posDiscountDark = Color(
    0xFFF87171,
  ); // Brighter Red for Dark Mode

  /// Get theme-aware price color
  static Color getPriceColor(BuildContext context) {
    return Theme.of(context).brightness == Brightness.light
        ? posPrice
        : posPriceDark;
  }
}
