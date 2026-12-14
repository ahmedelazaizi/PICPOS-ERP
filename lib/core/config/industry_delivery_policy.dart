// «التوصيل» في ملف «لايت» بحسب «نوع النشاط» (LITE-2b · ف-7).
//
// ملفُّ «لايت» (`FeaturePolicy.litePicpos`) يُطفئ التوصيل (`deliveryEnabled:
// false`)، و`withIndustryTablesOverride` يشعل الطاولاتِ وحدَها لمطعم/كافيه
// فبقي مطعمٌ على «لايت» بلا إعدادات التوصيل ولا شريحة «توصيل». قرارُ المالك:
// يُشعَل التوصيلُ في «لايت» عند وضع المطعم/الكافيه **فقط**، ويبقى مطفأً في
// التجزئة. وهو مقيَّدٌ في الواجهة بصلاحياته القائمة (`pos_delivery` وغيرها)
// دون أيّ رمزٍ جديد.
//
// ⚠️ **لا تمسّ النسخةَ الكاملة ولا غيرَ «لايت»**: [isLite] صريحٌ كي يُقاس
// الفرعان معاً (نفسُ علاج `withIndustryTablesOverride`). وفي «لايت» الإطفاءُ
// **صريحٌ** للتجزئة لا حذف: «نوعُ النشاط» هو الحاكمُ، فتجاوزٌ مخزَّنٌ
// `feature.pos.delivery=true` لا يفتح التوصيلَ لمتجرِ تجزئة على «لايت».
//
// خالصٌ بلا قاعدةٍ ولا ودجت، ويرجع **نسخةً** لا يعدّل [base].
library;

import 'feature_key.dart';
import 'industry_tables_policy.dart';

Map<FeatureKey, bool> withLiteIndustryDeliveryOverride(
  Map<FeatureKey, bool> base,
  String? industryModeName, {
  required bool isLite,
}) {
  if (!isLite) return base;
  return {
    ...base,
    FeatureKey.posDelivery: industryImpliesTables(industryModeName),
  };
}
