// PicPos-lite يفتح المطبخَ والإضافات.
//
// ── ثابتان مُسمّيان يُقاسان مباشرةً ───────────────────────────────────────
// `FeaturePolicy.litePicpos` يُقاس مباشرةً (نفسُ نمط `ScreenRegistry.litePicpos`
// في `test/widget/picpos_scale_plu_test.dart`).
//
// ── لماذا المطبخُ مع الإضافات معاً ─────────────────────────────────────────
// مقيسٌ من الملفات الشخصية الأربعة التي تفتح المطبخ (restaurant · cafe ·
// supermarketPlus · unified): كلُّها بلا استثناء تفتح `modifiersEnabled`
// معه. و`FeatureDependencyGraph.requires` يفرض `restaurantModifiers →
// posKitchen`، و`implies` يقترح العكس. ففتحُ المطبخ وحدَه كان يترك اقتراحاً
// معلَّقاً في الڤاليديتور، وفتحُ الإضافات وحدَه كان يُشعل قاعدةً صلبة.

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/business_profile.dart';
import 'package:picpos_erp/core/config/feature_policy.dart';
import 'package:picpos_erp/core/config/feature_validator.dart';

void main() {
  test('PicPos-lite يفتح المطبخ والإضافات', () {
    expect(FeaturePolicy.litePicpos.kitchenEnabled, isTrue);
    expect(FeaturePolicy.litePicpos.modifiersEnabled, isTrue);
  });

  // قرارُ المالك 2026-08-21 (مهمّة علَم الحجوزات ٧): فتحُ الحجوزات لـ
  // PicPos-lite صار فرقاً ثالثاً متعمَّداً عن [lite] — بجانب المطبخ
  // والإضافات. ([lite] ثابتٌ يتيمٌ يحذفه ع-3 مع هذا الاختبار أو يُعاد
  // تعريفُ القاعدة بقيمٍ حرفية.)
  // والعروضُ فرقٌ رابع: طلبُ العميل ظهورَ شاشة العروض في PicPos (كانون الأوّل 2026).
  test('الفرقُ محصورٌ في أربعةِ أعلامٍ — لا شيءَ آخرَ انزلق', () {
    expect(
      FeaturePolicy.lite.copyWith(
        kitchenEnabled: true,
        modifiersEnabled: true,
        reservationsEnabled: true,
        offersEnabled: true,
      ),
      FeaturePolicy.litePicpos,
    );
  });

  test('`fromProfile(lite)` تُرجع litePicpos', () {
    final resolved = FeaturePolicy.fromProfile(BusinessProfile.lite);
    expect(resolved, FeaturePolicy.litePicpos);
    expect(resolved.kitchenEnabled, isTrue);
  });

  test('litePicpos تمرّ الڤاليديتور بلا قاعدةٍ مطبَّقةٍ ولا رفض', () {
    final result = FeatureValidator.validate(FeaturePolicy.litePicpos, const {});
    expect(result.appliedRules, isEmpty);
    expect(result.rejectedOverrides, isEmpty);
    expect(result.policy, FeaturePolicy.litePicpos);
  });
}
