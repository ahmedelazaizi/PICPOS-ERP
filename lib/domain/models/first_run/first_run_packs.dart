// «الباقات» = اختيارُ ملفّ النشاط فقط (قرارُ المالك 2026-10-23): لا استحقاقَ
// ولا ترخيصَ بالأقسام — التفعيلُ في الإعدادات. الباقةُ تضبط ما يظهر من
// الأقسام (‏`business_profile`) ويمكن تعديلُها لاحقاً من الإعدادات.
//
// الربطُ (‏E2 — مبدئيّ بانتظار تأكيد المالك):
//   pos → lite · restaurant → restaurant · cafe → cafe · business → supermarket
//   · full → unified
// ولا باقةَ `custom` في هذه المرحلة: الأقسامُ غيرُ المعرَّفة بـ`FeatureKey` لا
// تُعرض (‏B6) و«حسب الطلب» تنتظر قرارَ E2.
library;

//
// «تجزئة / مطعم / كافيه / شامل» أنواعُ نظامٍ لا إصدارات: في «لايت» تمثّل `pos`
// التجزئةَ وتُخفى `business` (‏`first_run_pack_texts.dart`).
enum FirstRunPack {
  pos(profileName: 'lite'),
  restaurant(profileName: 'restaurant', foodServiceMode: 'restaurant'),
  cafe(profileName: 'cafe', foodServiceMode: 'cafe'),
  business(profileName: 'supermarket'),
  full(profileName: 'unified', foodServiceMode: 'restaurant');

  const FirstRunPack({required this.profileName, this.foodServiceMode});

  /// اسمُ قيمة `BusinessProfile` المقابلة (‏`BusinessProfile.values.byName`).
  final String profileName;

  /// `industry_mode` لأنشطة الطعام؛ `null` للتجزئة.
  final String? foodServiceMode;

  /// هل تعرض الباقةُ إعدادَ الطاولات وطريقةَ خدمة المطعم؟
  bool get hasTables => foodServiceMode != null;
}

/// طريقةُ خدمة المطعم (‏تُترجم إلى `feature.pos.tables` و`feature.pos.delivery`).
enum FirstRunServiceType {
  /// طاولات + سفري + توصيل.
  all(tables: true, delivery: true),

  /// سفري وتوصيل فقط.
  takeawayDelivery(tables: false, delivery: true),

  /// طاولات فقط.
  tablesOnly(tables: true, delivery: false);

  const FirstRunServiceType({required this.tables, required this.delivery});

  final bool tables;
  final bool delivery;
}
