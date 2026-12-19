import '../../../core/config/einvoice_gate.dart';
import '../../../core/edition/edition_modules.dart';
import 'jo_credentials_store.dart';

enum JoMode { off, validate, send }

/// يُصدر التصريح هنا فقط، ويُعاد تقييمه لكل فاتورة.
final class JoTransmitPermit {
  const JoTransmitPermit._();
}

final class JoActivation {
  const JoActivation._({
    required this.mode,
    required this.licensed,
    required this.credentialsPresent,
    required this.gateCanTransmit,
    required this.permit,
  });

  final JoMode mode;
  final bool licensed;
  final bool credentialsPresent;
  final bool gateCanTransmit;
  final JoTransmitPermit? permit;
}

JoMode parseJoMode(String? setting) => switch (setting) {
      'validate' => JoMode.validate,
      'send' => JoMode.send,
      _ => JoMode.off,
    };

/// قيمة مقترحة عند منح الوحدة؛ لا تغيّر معنى الإعداد الغائب.
JoMode defaultJoMode({required bool licensed}) =>
    licensed ? JoMode.validate : JoMode.off;

/// يجب أن يعتمد [isHost] على هوية المضيف الفعلية، لا على إعداد مزامَن.
Future<JoActivation> evaluateJoActivation({
  required String? modeSetting,
  required JoCredentialsStore credentialsStore,
  required EInvoiceGate gate,
  required bool Function() isHost,
}) async {
  final mode = parseJoMode(modeSetting);
  final credentialsPresent = await credentialsStore.read() != null;
  final licensed = hasModule(kModuleEInvoiceJo);
  final permit = isHost() && licensed && mode == JoMode.send &&
          credentialsPresent && gate.canTransmit
      ? const JoTransmitPermit._()
      : null;
  return JoActivation._(
    mode: mode,
    licensed: licensed,
    credentialsPresent: credentialsPresent,
    gateCanTransmit: gate.canTransmit,
    permit: permit,
  );
}
