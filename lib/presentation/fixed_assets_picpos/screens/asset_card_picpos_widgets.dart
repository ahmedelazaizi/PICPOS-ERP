part of 'asset_card_picpos.dart';

/// أسماءُ الشهور ثابتةٌ — `DateFormat('MMMM','ar')` تحتاج
/// `initializeDateFormatting` وترمي بدونها، فتنهار الشاشةُ في أوّل اختبار.
List<String> get _monthsAr => [
  tr('يناير'), tr('فبراير'), tr('مارس'), tr('أبريل'), tr('مايو'), tr('يونيو'),
  tr('يوليو'), tr('أغسطس'), tr('سبتمبر'), tr('أكتوبر'), tr('نوفمبر'), tr('ديسمبر'),
];
