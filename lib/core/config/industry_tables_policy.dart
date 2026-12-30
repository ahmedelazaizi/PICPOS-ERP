// «نوع النشاط التجاري» ⇒ هل تظهر الطاولاتُ والمطبخ؟
//
// ── العطبُ الذي يسدّه هذا الملفّ (مقيسٌ 2026-08-15) ────────────────────────
// إعداداتُ PicPos تعرض «نوع النشاط التجاري» وفيه خيارٌ نصُّه حرفياً «مطعم
// (طاولات وصالات)» — واختيارُه **لا يُظهر طاولةً ولا صالة**.
// `IndustryModeNotifier.setMode` يكتب `industry_mode` وحدَه، وهو منفصلٌ تماماً
// عن `business_profile` وعن `FeaturePolicy`؛ وقارئوه ثلاثةٌ لا رابعَ لهم:
// استراتيجيّةُ الصناعة، وحقلُ الباركود، ورأسُ شاشة **UralCash**.
//
// فالضابطُ كان يَعِد ولا يفي — نفسُ فئةِ عطبِ شريحة «حسب الكاشير» في §٤.
//
// ── قرارُ المالك 2026-08-15 ────────────────────────────────────────────────
// وصلُ الضابط القائم، لا مفتاحٌ ثانٍ بجواره. فهذه الدالّةُ هي الوصلة، وهي
// **خالصةٌ** كي تُقاس بلا قاعدةٍ ولا ودجت.
//
// ⚠️ ولا تُبدّل البروفايلَ: `IndustryMode` أربعةُ خيارات وليست
// `BusinessProfile`. التبديلُ إلى `restaurant` يقفز بالتشكيلة من ٢٠ شاشةً إلى
// ٢٦ فيُدخل التحليلاتِ والفوترةَ الإلكترونيةَ وتقاريرَ الضرائب وشاشةَ
// الأدوار — أثرٌ أوسعُ كثيراً مما طُلب. المسموسُ هنا رايةُ الطاولات وحدَها.

import 'feature_key.dart';

/// مفتاحُ الإعداد الذي يحمل «نوع النشاط التجاري».
///
/// ⚠️ لا بدّ أن يكون في `preloadKeys` بـ`main.dart`: القراءةُ متزامنةٌ عبر
/// `SettingsRepositoryCached.get`، وهي ترجع `null` عند إخفاق الكاش بنفس ما
/// ترجعه عند غياب المفتاح — فمفتاحٌ خارجَ التحميل يُقرأ `null` **دائماً**.
/// محروسٌ في `test/unit/industry_mode_preloaded_test.dart`.
const String industryModeSettingKey = 'industry_mode';

/// «سفري وتوصيل بلا طاولات»: المنشأةُ تبقى مطعماً أو كافيه (مطبخٌ وتذكرتُه
/// وتوصيل) بلا شاشتَي الطاولات ومصمّم القاعة. الغائبُ يعني «بطاولات»، فلا
/// يتغيّر تنصيبٌ قائم. ⚠️ في `preloadKeys` كأخيه.
const String tablelessServiceSettingKey = 'industry_without_tables';

bool isTablelessService(String? industryModeName, String? flag) =>
    industryImpliesTables(industryModeName) && flag == 'true';

/// أنشطةٌ تُدار بالطاولات — وتسميتاهما في الشاشة تقولان ذلك صراحةً
/// («مطعم (طاولات وصالات)» · «كافيه / كوفي شوب»).
const Set<String> _tableServiceIndustries = <String>{'restaurant', 'cafe'};

/// هل يستلزم [industryModeName] إظهارَ الطاولات والمطبخ؟
///
/// [industryModeName] قيمةُ الإعداد `industry_mode` كما تُخزَّن (`mode.name`).
///
/// ⚠️ الغائبُ والمجهولُ يُقرآن **إطفاءً** لا إشعالاً: تنصيبةٌ لم تُضبط بعد
/// لا يصحّ أن تُفاجأ بشاشتَي مطاعمَ لا تحتاجهما، وقيمةٌ تالفةٌ لا يصحّ أن
/// تفتح سطحاً. نفسُ قاعدة «الفشلُ يُقفِل» في `resolveAllowedPaymentMethods`.
bool industryImpliesTables(String? industryModeName) {
  if (industryModeName == null) return false;
  return _tableServiceIndustries.contains(industryModeName.trim().toLowerCase());
}

/// ما يكتبه معالجُ التشغيل الأوّل في `industry_mode` بحسب اختيار الطاولات.
///
/// ⚠️ يُكتب في الحالتين: رايةُ `feature.pos.tables` وحدَها يطمسها هذا الملفّ،
/// وإعادةُ المعالج كسوبر ماركت فوق تنصيبةِ مطعمٍ يجب أن تُخفي طاولاتها.
String industryModeForSetup({required bool tables}) =>
    tables ? 'restaurant' : 'supermarket';

/// مفتاحا «نوع النظام» كما يكتبهما التشغيلُ الأوّل. [foodService]
/// (`restaurant`/`cafe`) يبقي النوعَ ولو كانت الخدمةُ بلا طاولات.
Map<String, String> industrySettingsForSetup({
  String? foodService,
  required bool tables,
}) =>
    {
      industryModeSettingKey:
          foodService ?? industryModeForSetup(tables: tables),
      tablelessServiceSettingKey: '${foodService != null && !tables}',
    };

/// يحقن رايةَ الطاولات في خريطة التجاوزات بحسب «نوع النشاط».
///
/// ⚠️ **دالّةٌ مستقلّةٌ لا سطرٌ داخل `featureFlagsProvider`**: تمريرُ
/// [isPicPos] معاملاً صريحاً يجعل الفرعين مقيسين معاً (`featureFlagsProvider`
/// يمرّر `true`). نفسُ علاج `ScreenRegistry.litePicpos` و
/// `FeaturePolicy.litePicpos`.
///
/// ويرجع **نسخةً**: [base] هي حالةُ `featureOverridesProvider` نفسُها،
/// وتعديلُها في مكانها يفسدها لكلّ قارئ.
///
/// والإطفاءُ **صريحٌ** لا حذف: حذفُ المفتاح يترك رايةَ البروفايل سارية، بينما
/// المقصودُ أن «نوع النشاط» هو الحاكم.
Map<FeatureKey, bool> withIndustryTablesOverride(
  Map<FeatureKey, bool> base,
  String? industryModeName, {
  required bool isPicPos,
  bool tableless = false,
}) {
  if (!isPicPos) return base;
  return {
    ...base,
    FeatureKey.posTables: !tableless && industryImpliesTables(industryModeName),
    // بلا طاولات لا يعود `posTables` هو الذي يجرّ المطبخ.
    if (tableless) FeatureKey.posKitchen: true,
  };
}
