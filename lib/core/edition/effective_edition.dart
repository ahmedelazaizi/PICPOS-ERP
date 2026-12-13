// الإصدار الفعلي (lite/full): قيدٌ تجاريٌّ يُشتقّ عند القراءة، لا اختيار.
//
// الأولوية: (1) بناءٌ داخليٌّ كاملٌ صريح (`FULL_BUILD`)، (2) ادّعاءُ ترخيصٍ
// موقَّعٍ متحقَّقٍ منه، (3) علامةُ البناء (`Brand.defaultProfileCode`): بناءُ
// PicPos = lite. اختيارُ معالج التشغيل الأول («النظام الكامل») **لا يدخل**
// هنا إطلاقاً. خالصٌ بلا قاعدة ولا Flutter (تستعمله طبقةُ DAO والخادم).
library;

import '../config/brand.dart';
import 'edition_state.dart';
import 'license_claims.dart';

const String kEditionLite = 'lite';

class EffectiveEdition {
  EffectiveEdition._();

  /// للاختبار فقط: يفرض إصداراً بعينه.
  // ignore: non_constant_identifier_names
  static String? debugOverride;

  static String resolve({
    required LicenseEntitlement entitlement,
    String buildDefault = Brand.defaultProfileCode,
  }) {
    switch (entitlement.source) {
      case EntitlementSource.fullBuild:
        return kEditionFull;
      case EntitlementSource.license:
        return entitlement.edition == kEditionFull ? kEditionFull : kEditionLite;
      case EntitlementSource.trial:
        return buildDefault == kEditionLite ? kEditionLite : kEditionFull;
    }
  }

  static String get current =>
      debugOverride ?? resolve(entitlement: EditionState.current);

  static bool get isLite => current == kEditionLite;
}
