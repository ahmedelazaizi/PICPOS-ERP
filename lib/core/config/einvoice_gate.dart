// المفتاحُ الرئيسيّ للفوترة الإلكترونيّة — الحكمُ الوحيد «هل هي فعّالة؟».
//
// ═══ القرار الملزم (المالك والمحاسب القانوني 6-12) ═══
//
// مفتاحٌ رئيسيّ يلغي **الفوترةَ الإلكترونيّة وحدَها**، ويبقى البيعُ والطباعةُ
// والشراءُ والمرتجعُ والإقفالُ تعمل دون توقّفٍ تماماً. والقيمةُ الافتراضيّة
// **مطفأ**: خدمةُ JoFotara القائمةُ لا تطابق دليلَ الربط v1.5 (دراسة الفوترة §4).
//
// ═══ لماذا دالّةٌ واحدة ═══
//
// قبل هذا كانت الحقيقةُ موزّعةً على خمسة مصادر (`show_*` ×2، `einvoice_enabled`
// المرآة، صفوفُ `EInvoiceConfigs`، و`companies.einvoice_enabled` في السحابة)
// وتتعارض: إيصالُ المندوب يفقد الرمزَ حين تبقى `show_jofotara_einvoice = true`
// بلا تفعيلٍ فعليّ. فكلُّ موضعٍ يتعامل مع الفوترة يسأل [einvoiceEffective]،
// ولا يقرأ المفاتيحَ القديمة للحكم.
//
// ⚠️ هذا الملفُّ **خالصٌ**: لا قاعدةَ ولا شبكة. والقراءةُ من الإعدادات في
// `services/e_invoicing/einvoice_gate_reader.dart`.
library;

import 'country_profile.dart';
import 'eta_issuer_settings.dart';

/// `on` / `off`. الغيابُ = `off`.
const String kEInvoiceMasterSettingKey = 'einvoice_master';

/// وضع الربط الأردني؛ الغياب يعني الإيقاف.
const String kEInvoiceJoModeSettingKey = 'einvoice_jo_mode';

/// تاريخُ بدء الإرسال التلقائيّ (ISO-8601). **لا يُرسَل ما سبقه** (ف-9).
/// يُسجَّل لحظةَ التفعيل؛ وغيابُه يمنع الإرسالَ (فشلٌ مُقفِل) فلا يُرسَل التاريخُ
/// كلُّه عند أوّل تفعيل.
const String kEInvoiceStartAtSettingKey = 'einvoice_start_at';

/// نوعُ المكلَّف للشركة (‏[TaxpayerKind.storageValue]). إلزاميٌّ قبل التفعيل
/// حيث يشترطه ملفُّ الدولة. **مفتاحُ إعدادٍ بلا واجهةٍ في هذه الدفعة.**
const String kEInvoiceTaxpayerKindSettingKey = 'einvoice_taxpayer_kind';

/// مرجعُ موافقة إدارة العميل على التفعيل/الإيقاف (ف-10) — نصٌّ حرّ يُحفَظ مع
/// آخر تفعيل؛ والتوثيقُ الكاملُ في سجلّ التدقيق.
const String kEInvoiceApprovalRefSettingKey = 'einvoice_approval_ref';

/// ض-1: إلزامُ العميل المسجَّل ضريبيّاً برقمه — **سياسةُ شركةٍ** (`true`/`false`)
/// تتجاوز افتراضَ ملفّ الدولة. الغيابُ = افتراضُ الملفّ (إن كانت الفوترةُ فعّالة).
const String kRequireTinForRegisteredSettingKey = 'require_tin_for_registered';

/// ض-1: إلزامُ اسم المشتري في فواتير الذمم — سياسةُ شركةٍ للدول التي لا تجعله
/// شرطَ بوّابة. الغيابُ = افتراضُ الملفّ (إن كانت الفوترةُ فعّالة).
const String kRequireBuyerNameForCreditSettingKey =
    'require_buyer_name_for_credit';

/// مفاتيحُ التحكّم بالفوترة التي **يكتبها مديرُ النظام محلّياً** وتهبط إلى
/// الفروع بالمزامنة، ولا تصعد عبر `POST /api/settings` (نمطُ `system_profile`
/// = مفتاحُ إعدادِ إصدار؛ ليست من `kHostOwnedSettingKeys` لأنّ ذلك يحجب الهبوطَ
/// فلا تصل الراية الكاشير).
const List<String> kEInvoiceControlSettingKeys = <String>[
  kEInvoiceMasterSettingKey,
  kEInvoiceJoModeSettingKey,
  kEInvoiceStartAtSettingKey,
  kEInvoiceTaxpayerKindSettingKey,
  kEInvoiceApprovalRefSettingKey,
  kCountryCodeSettingKey,
  kRequireTinForRegisteredSettingKey,
  kRequireBuyerNameForCreditSettingKey,
  ...kEtaIssuerSettingKeys,
];

bool isEInvoiceControlSettingKey(String key) =>
    kEInvoiceControlSettingKeys.contains(key);

/// لماذا لا تُرسَل الفوترةُ الإلكترونيّة الآن (للتدقيق والتشخيص لا للمنطق).
enum EInvoiceGateReason {
  /// فعّالةٌ ومسموحٌ الإرسال.
  ok,

  /// المفتاحُ الرئيسيّ مطفأ (الافتراضيّ).
  masterOff,

  /// الدولةُ بلا منصّةٍ (محايد).
  noProvider,

  /// غيرُ مرخَّصة (سقفُ القدرة؛ يبقى `true` حتى يُبنى الترخيص).
  notLicensed,

  /// ملفُّ الدولة يشترط نوعَ المكلَّف ولم يُحدَّد/غيرُ صالح (ف-5).
  taxpayerKindMissing,

  /// فعّالةٌ للشروط لكنّ خدمةَ الإرسال لا تطابق الدليل (قرارٌ 4).
  serviceNotConformant,

  /// لا صفَّ إعدادٍ مفعَّلاً (بيانات اعتماد) للمنصّة.
  noProviderConfig,

  /// لا `einvoice_start_at` صالحاً (ف-9).
  startAtMissing,
}

/// حكمُ الفوترة الإلكترونيّة لشركةٍ واحدة.
class EInvoiceGate {
  const EInvoiceGate({
    required this.profile,
    required this.masterOn,
    required this.effective,
    required this.canTransmit,
    required this.reason,
    this.startAt,
    this.taxpayerKind,
  });

  final CountryProfile profile;
  final bool masterOn;

  /// **الفوترةُ سارية**: تعمل الشروطُ (اسمُ المشتري/الرقمُ الضريبيّ...) وتظهر
  /// الواجهاتُ والتنبيهات. لا تعني أنّ الإرسالَ مسموح.
  final bool effective;

  /// **مسموحٌ الإرسالُ الفعليّ للبوّابة** وطباعةُ رمزها: [effective] وخدمةُ
  /// الدولة مطابقةٌ للدليل وبيانات اعتمادٍ مفعَّلة وتاريخُ بدء. وهو ما يقرؤه
  /// العاملُ والمُرسِلُ و**رمزُ الإيصال** (الراية المزامَنة).
  final bool canTransmit;

  final EInvoiceGateReason reason;

  /// بدايةُ الإرسال؛ ما قبلها لا يُرسَل. `null` = غيرُ مسجَّل.
  final DateTime? startAt;

  final TaxpayerKind? taxpayerKind;

  /// الحالةُ الافتراضيّة: مطفأ. محايدُ الدولة، لا تاريخ.
  static const EInvoiceGate off = EInvoiceGate(
    profile: kNoneProfile,
    masterOn: false,
    effective: false,
    canTransmit: false,
    reason: EInvoiceGateReason.masterOff,
  );
}

/// **الدالّةُ الوحيدة** التي تحكم: هل الفوترةُ الإلكترونيّةُ فعّالة؟
///
/// ```
/// effective   = licensed ∧ profile.provider ≠ none ∧ master = on
///               ∧ (¬profile.requiresTaxpayerKind ∨ taxpayerKind صالح)
/// canTransmit = effective ∧ profile.providerServiceConformant
///               ∧ providerConfigEnabled ∧ startAt صالح
/// ```
///
/// [master] قيمةُ `einvoice_master` الخامّ (الغيابُ = مطفأ). [providerConfigEnabled]
/// = توجد منصّةٌ مفعَّلةٌ في `EInvoiceConfigs` (المرآةُ المزامَنة
/// `einvoice_enabled` على الأجهزة). [licensed] سقفُ القدرة (M28): `true` حتى
/// يُبنى الترخيص.
EInvoiceGate einvoiceEffective({
  required CountryProfile profile,
  String? master,
  String? taxpayerKind,
  String? startAt,
  bool providerConfigEnabled = false,
  bool licensed = true,
}) {
  final masterOn = master?.trim().toLowerCase() == 'on';
  final kind = TaxpayerKind.parse(taxpayerKind);
  final start = DateTime.tryParse(startAt?.trim() ?? '');

  EInvoiceGateReason reason;
  if (!masterOn) {
    reason = EInvoiceGateReason.masterOff;
  } else if (!profile.hasProvider) {
    reason = EInvoiceGateReason.noProvider;
  } else if (!licensed) {
    reason = EInvoiceGateReason.notLicensed;
  } else if (profile.requiresTaxpayerKind && kind == null) {
    reason = EInvoiceGateReason.taxpayerKindMissing;
  } else if (!profile.providerServiceConformant) {
    // فعّالةٌ للشروط، لا للإرسال.
    reason = EInvoiceGateReason.serviceNotConformant;
  } else if (!providerConfigEnabled) {
    reason = EInvoiceGateReason.noProviderConfig;
  } else if (start == null) {
    reason = EInvoiceGateReason.startAtMissing;
  } else {
    reason = EInvoiceGateReason.ok;
  }

  final effective = masterOn &&
      profile.hasProvider &&
      licensed &&
      (!profile.requiresTaxpayerKind || kind != null);
  return EInvoiceGate(
    profile: profile,
    masterOn: masterOn,
    effective: effective,
    canTransmit: reason == EInvoiceGateReason.ok,
    reason: reason,
    startAt: start,
    taxpayerKind: kind,
  );
}
