// PERM-1 — مضيفٌ أقدمُ من جهاز العميل يُسقط خصمَ سند الصرف واختيارَ البنك بصمت.
// المضيفُ يعلن قدرتَه في `/api/health` (`hostFeatures`)، والجهازُ لا يرسل ما لن
// يُسجَّل.
import 'package:shared_preferences/shared_preferences.dart';

import '../core/i18n/tr.dart';
import 'network_service.dart';
import 'server_proxy.dart';

/// The host records a payment voucher's discount and its chosen bank.
const String kHostVoucherDiscountBank = 'voucher_discount_bank';

class HostCannotRecordVoucher implements Exception {
  const HostCannotRecordVoucher(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Throws unless the host is known to record a discount and a bank. An
/// unreachable host is judged by what it last announced.
Future<void> requireHostVoucherFeature() async {
  final prefs = await SharedPreferences.getInstance();
  final key = 'host_$kHostVoucherDiscountBank:'
      '${NetworkService.instance.serverAddress}';
  final health = await ServerProxy.instance.hostHealth();
  if (health != null) {
    final features = health['hostFeatures'];
    await prefs.setBool(key,
        features is List && features.contains(kHostVoucherDiscountBank));
  }
  switch (prefs.getBool(key)) {
    case true:
      return;
    case false:
      throw HostCannotRecordVoucher(tr(
          'حدّث الجهاز الرئيسي: إصداره لا يسجّل خصم سند الصرف ولا الدفع من البنك المختار. لم يُحفظ شيء.'));
    case null:
      throw HostCannotRecordVoucher(tr(
          'تعذّر التأكد من أن الجهاز الرئيسي يسجّل الخصم أو البنك. أعد الحفظ عند الاتصال به. لم يُحفظ شيء.'));
  }
}
