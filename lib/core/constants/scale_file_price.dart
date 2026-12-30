import 'app_constants.dart';

/// سعرُ الصنف في ملف PLU النصّي للميزان.
///
/// الدينارُ ثلاثُ خانات، لكنّ السعرَ الذي تحمله خانتان يُكتب بخانتين كما كان،
/// فملفٌّ يقرؤه ميزانٌ قائمٌ لا يتغيّر. الخانةُ الثالثةُ تُكتب حين يكون فيها
/// فلسٌ فعلاً، و[twoDecimalsOnly] خيارُ من لا يقبلها ميزانُه.
class ScaleFilePrice {
  ScaleFilePrice._();

  static const String settingKey = 'scale_file_price_two_decimals';

  /// تُحمَّل مع عملة النظام عند الإقلاع ويبدّلها إعدادُ باركود الميزان.
  static bool twoDecimalsOnly = false;

  static String text(double price) {
    final two = price.toStringAsFixed(2);
    if (twoDecimalsOnly || AppConstants.decimalPlaces < 3) return two;
    final three = price.toStringAsFixed(3);
    return three.endsWith('0') ? two : three;
  }
}
