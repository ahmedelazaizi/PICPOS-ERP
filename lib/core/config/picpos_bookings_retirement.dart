import '../i18n/tr.dart';
import 'brand.dart';
import 'feature_key.dart';

/// حارسُ إخفاء الحجوزات وتعطيلها في PicPos (قرارُ المالك، خارطة الشركة S2.2).
///
/// **حارسٌ واحدٌ لكلّ الأسطح**: حجزُ الطاولات ومواعيدُ الخدمات و«حجز مسبق»
/// وتبويبُ حجوزات العميل وصلاحياتُها ومسارُ الـAPI. العلامةُ الأخرى لا تتأثّر:
/// الثابتُ يساوي `false` فيها فيبقى كلُّ فرعٍ شرطيٍّ على سلوكه القديم.
///
/// إخفاءٌ وتعطيلٌ **بلا حذف جداول ولا تغيير مزامنة**: الصفوفُ التاريخيّةُ
/// باقيةٌ وتنتقل، والكودُ باقٍ ليُحذف لاحقاً بإصدارين (المرحلة 6-د).
///
/// ⚠️ `Brand.isPicPos` ثابتُ ترجمة، فكلُّ دالّةٍ تقرّر بهذا الحارس تقبل
/// معاملاً صريحاً `bookingsRetired` (افتراضُه [kBookingsRetired]) كي يقيس
/// الاختبارُ الفرعين معاً — نفسُ علاج `withIndustryTablesOverride`.
const bool kBookingsRetired = Brand.isPicPos;

/// الرمزُ الآليُّ الذي يعيده الـAPI وتحمله استثناءاتُ الخدمة.
const String kBookingsRetiredCode = 'bookings_retired';

/// مفتاحُ إعدادٍ يختم أنّ مهمّةَ تحرير الطاولات العالقة نُفِّذت مرّةً.
const String kBookingsRetirementTablesReleasedFlag =
    'picpos_bookings_retired_tables_released_v1';

/// هل يُخفى مفتاحُ الميزة [key] من واجهات الإعدادات؟ — `feature.pos.reservations`
/// وحدَه، حين تتقاعد الحجوزات.
///
/// **إخفاءٌ من الواجهة لا من السياسة**: `FeaturePolicy.reservationsEnabled`
/// مشتركٌ ومحروسٌ ولا يُمسّ، والترخيصُ `full` لا علاقةَ له.
bool isFeatureKeyHiddenByBookingsRetirement(
  FeatureKey key, {
  bool bookingsRetired = kBookingsRetired,
}) =>
    bookingsRetired && key == FeatureKey.posReservations;

/// رسالةُ الرفض (410 في الـAPI، واستثناءُ الخدمة). تُقرأ عند الاستعمال لا
/// في مهيّئ `final`، فتتبع لغةَ الواجهة.
String get bookingsRetiredMessage =>
    tr('الحجوزات متوقفة في هذا الإصدار ولا تقبل عمليات جديدة');

/// استثناءُ الخدمة حين يُطلب إنشاءُ حجزٍ والحجوزاتُ متقاعدة.
class BookingsRetiredException implements Exception {
  const BookingsRetiredException();

  String get code => kBookingsRetiredCode;

  String get message => bookingsRetiredMessage;

  @override
  String toString() => 'BookingsRetiredException($code): $message';
}
