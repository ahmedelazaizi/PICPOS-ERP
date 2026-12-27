// هل يخدم الرئيسي الطاولاتِ على الشبكة؟ (النمطُ نفسُه في `host_voucher_feature`.)
import '../server_proxy.dart';
import 'table_wire.dart';

/// يمرّ إن أجاب الرئيسي وأعلن [kTablesHostFeature]، وإلا يرمي `host_unreachable`
/// أو `host_too_old`.
///
/// يُسأل قبل **كلِّ** أمر لا مرّةً واحدة: فشلُه يعني يقيناً أن الأمرَ لم يُرسَل،
/// فتصحّ رسالةُ «لم يُحفظ شيء»؛ أما انقطاعٌ بعد الإرسال فلا يُعرَف أثرُه.
Future<void> requireTablesHost() async {
  final health = await ServerProxy.instance.hostHealth();
  if (health == null) {
    throw TableApiException(TableErrorCode.hostUnreachable);
  }
  final features = health['hostFeatures'];
  if (features is! List || !features.contains(kTablesHostFeature)) {
    throw TableApiException(TableErrorCode.hostTooOld);
  }
}
