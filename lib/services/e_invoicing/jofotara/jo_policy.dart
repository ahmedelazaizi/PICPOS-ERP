import 'jo_amount.dart';

const String kJoCashBuyerThresholdSettingKey =
    'einvoice_jo_cash_buyer_threshold';

/// سياسة محلية مستقلة عن تخزين الإعدادات.
final class JoPolicy {
  JoPolicy({JoAmount? cashBuyerThreshold})
      : cashBuyerThreshold = cashBuyerThreshold ?? JoAmount.fromInt(5000) {
    if (this.cashBuyerThreshold < JoAmount.zero) {
      throw ArgumentError.value(cashBuyerThreshold, 'cashBuyerThreshold');
    }
  }

  factory JoPolicy.fromSettings(Map<String, String> settings) {
    final raw = settings[kJoCashBuyerThresholdSettingKey];
    return JoPolicy(cashBuyerThreshold: raw == null ? null : JoAmount.parse(raw));
  }

  final JoAmount cashBuyerThreshold;
}
