import '../../core/config/country_profile.dart';
import '../../core/config/einvoice_gate.dart';
import '../../domain/models/receipt_qr_decision.dart'
    show kEInvoiceEnabledSettingKey;

/// يقرأ الإعداداتِ ويحسب [einvoiceEffective] — **المدخلُ الوحيد** الذي يستعمله
/// كلُّ موضعٍ يتعامل مع الفوترة الإلكترونيّة (الإرسالُ الخلفيّ، الطوابير،
/// رمزُ الإيصال، مُصدِّرُ السحابة، الواجهات، التنبيهات).
///
/// [read] = `db.getSettingValue` (لا متزامنة، فلا حاجةَ إلى `preloadKeys`).
///
/// [providerConfigEnabled]: على **الخادم** يُمرَّر الحكمُ من صفوف
/// `EInvoiceConfigs`؛ وعلى **الأجهزة** يُقرأ من المرآة المزامَنة
/// `einvoice_enabled` (تعني «توجد منصّةٌ مفعَّلة»).
///
/// ⚠️ **الفشلُ يُقفِل**: إخفاقُ القراءة ⇒ مطفأ (لا يرمي): فوترةٌ لا يُعرف حكمُها
/// لا تُرسِل ولا تحجب بيعاً.
Future<EInvoiceGate> readEInvoiceGate(
  Future<String?> Function(String key) read, {
  bool? providerConfigEnabled,
}) async {
  try {
    final profile = resolveCountryProfile(
      countryCode: await read(kCountryCodeSettingKey),
      currency: await read('system_currency'),
    );
    return einvoiceEffective(
      profile: profile,
      master: await read(kEInvoiceMasterSettingKey),
      taxpayerKind: await read(kEInvoiceTaxpayerKindSettingKey),
      startAt: await read(kEInvoiceStartAtSettingKey),
      providerConfigEnabled: providerConfigEnabled ??
          await read(kEInvoiceEnabledSettingKey) == 'true',
    );
  } catch (_) {
    return EInvoiceGate.off;
  }
}
