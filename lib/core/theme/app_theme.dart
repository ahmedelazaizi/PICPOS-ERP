import 'package:flutter/material.dart';
import 'picpos_theme.dart';

/// App theme configuration with RTL Arabic support.
///
/// الشكل كله بيتحدد من `ThemeData` واحدة: [PicPosTheme].
class AppTheme {
  AppTheme._();

  /// أي لغة تصميم البناء ده شغّال بيها. موجودة عشان الاختبارات تتحقق من
  /// الفرع من غير ما تبني `ThemeData`.
  static String get designLanguage => 'picpos';

  static ThemeData get lightTheme => PicPosTheme.lightTheme;

  static ThemeData get darkTheme => PicPosTheme.darkTheme;

}
