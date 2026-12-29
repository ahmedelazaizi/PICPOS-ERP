// هل يخدم الرئيسي الطاولاتِ على الشبكة؟ (النمطُ نفسُه في `host_voucher_feature`.)
import '../server_proxy.dart';
import 'table_wire.dart';

/// يمرّ إن أجاب الرئيسي وأعلن [kTablesHostFeature]، وإلا يرمي `host_unreachable`
/// أو `host_too_old`.
///
/// يُسأل قبل **كلِّ** أمر لا مرّةً واحدة: فشلُه يعني يقيناً أن الأمرَ لم يُرسَل،
/// فتصحّ رسالةُ «لم يُحفظ شيء»؛ أما انقطاعٌ بعد الإرسال فلا يُعرَف أثرُه.
///
/// [v2] أمرٌ يلزمه [kTablesHostFeatureV2] أيضاً، وإلا `host_needs_v2`.
Future<void> requireTablesHost({bool v2 = false}) async {
  final health = await ServerProxy.instance.hostHealth();
  if (health == null) {
    throw TableApiException(TableErrorCode.hostUnreachable);
  }
  final features = health['hostFeatures'];
  if (features is! List || !features.contains(kTablesHostFeature)) {
    throw TableApiException(TableErrorCode.hostTooOld);
  }
  if (v2 && !features.contains(kTablesHostFeatureV2)) {
    throw TableApiException(TableErrorCode.hostNeedsV2);
  }
}

/// هل يعلن الرئيسي [kTablesHostFeatureV2] الآن؟ بلا جوابٍ: لا.
Future<bool> hostServesTablesV2() async {
  try {
    await requireTablesHost(v2: true);
    return true;
  } on TableApiException {
    return false;
  }
}
