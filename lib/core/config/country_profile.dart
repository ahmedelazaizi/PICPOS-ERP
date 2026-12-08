// ملفُّ الدولة (Country Profile) — قواعدُ الفوترة الإلكترونيّة بحسب الدولة.
//
// ═══ لماذا في الكود لا في جدول ═══
//
// القواعدُ تشريعيّةٌ وتتغيّر بإصدار دليلٍ جديد، فتصدر مع البرنامج وتُختبَر.
// والجدولُ يتيح تعديلاً صامتاً بلا اختبار. **ولا مخطّط**: لا جدولَ ولا عمودَ
// Drift ولا ترحيل (دراسة الفوترة §3-أ).
//
// ═══ القرار الملزم (المالك والمحاسب القانوني 6-12) ═══
//
// شروطُ الفوترة الأردنيّة تُطبَّق **على مستوى إعدادات الدولة لا النظامِ كلِّه**:
// لئلّا تتأثّر العراقُ ولا غيرُها. فكلُّ قيمةٍ أردنيّةٍ هنا تسكن في [kJordanProfile]
// وحدَه، ودولةٌ بلا ملفٍّ تُحَلّ إلى [kNoneProfile] (كلُّ شروط الفوترة مطفأة).
//
// ⚠️ هذا الملفُّ **بياناتٌ خالصة**: لا يقرأ قاعدةً ولا يرسل شيئاً. وحُكمُ «هل
// الفوترةُ فعّالةٌ أصلاً» في `einvoice_gate.dart` (المفتاحُ الرئيسيّ).
library;

import '../tax/einvoice_exempt_codes.dart';

/// مفتاحُ الإعداد الذي يختار الملفّ (`JO` / `EG` / غيرُهما = محايد).
///
/// يغيّره مدير النظام وحدَه قبل أوّل فاتورة (كقرار العملة «نهائيٌّ بعد أوّل
/// فاتورة»). وغيابُه يُشتقّ من `system_currency` (‏[resolveCountryProfile]).
const String kCountryCodeSettingKey = 'country_code';

/// منصّةُ الفوترة التي يحدّدها ملفُّ الدولة.
enum EInvoiceProvider { none, jofotara, eta }

/// نوعُ المكلَّف (ف-5): يحدّد عائلةَ الأكواد عند البوّابة الأردنيّة.
///
/// القيمةُ المخزَّنة في `einvoice_taxpayer_kind` هي [storageValue].
enum TaxpayerKind {
  /// دخل — غيرُ مسجَّلٍ في ضريبة المبيعات.
  income('income'),

  /// مبيعات عامّة.
  generalSales('general_sales'),

  /// مبيعات خاصّة.
  specialSales('special_sales');

  const TaxpayerKind(this.storageValue);
  final String storageValue;

  static TaxpayerKind? parse(String? raw) {
    final v = raw?.trim();
    if (v == null || v.isEmpty) return null;
    for (final k in TaxpayerKind.values) {
      if (k.storageValue == v) return k;
    }
    return null;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ثوابتُ الأردن التي **تنتظر ردَّ المحاسب** — قابلةٌ للتعديل في مكانٍ واحد.
// القيمةُ الموصى بها في الدراسة (§7)؛ تغييرُها هنا لا يمسّ منطقاً.
// ─────────────────────────────────────────────────────────────────────────────

/// بانتظار رد المحاسب ف-1: حدُّ اسم المشتري للبيع النقديّ (بالدينار).
/// الدليل الرسميّ v1.5 يقول «أكثر من» (`:2638`)، وردُّ المحاسب «فأكثر».
const double kJoCashBuyerNameThreshold = 10000;

/// بانتظار رد المحاسب ف-1: هل الحدُّ **شاملٌ** (`>=`)؟ الموصى به: نعم (الأحوط
/// ويشمل شرطَ الدليل). `false` = «أكثر من» (`>`).
const bool kJoCashBuyerNameThresholdInclusive = true;

/// بانتظار رد المحاسب ف-1: أساسُ قيمة الفاتورة: الإجماليّ **شاملَ الضريبة**.
const bool kJoCashBuyerNameThresholdIncludesTax = true;

/// بانتظار رد المحاسب ف-2: الطولُ الأدنى للرقم الضريبيّ قبل **التنبيه**.
const int kJoTaxIdWarnMinLength = 6;

/// بانتظار رد المحاسب ف-2: الطولُ الأقصى قبل التنبيه (تنبيهٌ لا منع).
const int kJoTaxIdWarnMaxLength = 10;

/// سلّمُ النسب الذي **تقبله بوّابةُ جو-فوترة** (الدليل `:1050`، ورفضُ غيرها 500
/// في `:2619`). ليس سلّمَ إدخال الأصناف (‏`TaxRatePolicy.activeRates` قرارُ
/// مالكٍ سابق ويضمّ 14 و15) — بل ما يُتحقَّق منه قبل **إرسالٍ** أردنيّ.
const List<double> kJoGatewayTaxRates = [0, 1, 2, 3, 4, 5, 7, 8, 10, 16];

/// أنواعُ هويّة المشتري التي تُرسَل (الدليل `:265-266`): TN ثمّ NIN ثمّ PN.
/// ⚠️ **جوازُ السفر ليس منها** (ف-4): يُحفَظ داخليّاً ولا يُرسَل رقماً شخصيّاً
/// ولا ضريبيّاً.
const List<String> kJoBuyerIdTypes = ['TN', 'NIN', 'PN'];

/// ملفُّ دولةٍ واحد. كلُّ حقلٍ إمّا **بيانُ دولة** (يُصدَر مع البرنامج) أو
/// **افتراضُ شركة** (يتجاوزه إعدادُ الشركة).
class CountryProfile {
  const CountryProfile({
    required this.code,
    required this.provider,
    this.providerServiceConformant = false,
    this.requiresTaxpayerKind = false,
    this.gatewayTaxRates,
    this.defaultVatRate,
    this.decimals,
    this.exemptTaxCode,
    this.buyerIdTypes = const [],
    this.taxIdDigitsOnly = false,
    this.taxIdWarnMinLength,
    this.taxIdWarnMaxLength,
    this.creditInvoiceBuyerNameRequired = false,
    this.mixedPaymentWithCreditIsCredit = false,
    this.cashBuyerNameThreshold,
    this.cashBuyerNameThresholdInclusive = true,
    this.devZoneBuyerTinRequired = false,
    this.requireTinForRegisteredDefault = false,
    this.passportIsInternalOnly = false,
  });

  /// `JO` أو `EG` أو `NONE`.
  final String code;

  /// المنصّةُ التي يرسل إليها هذا البلد. [EInvoiceProvider.none] = لا فوترة.
  final EInvoiceProvider provider;

  /// هل **خدمةُ الإرسال في الكود تطابق دليلَ الربط الرسميّ**؟
  ///
  /// `false` للأردن بقرارٍ ملزم (4): خدمةُ JoFotara الحاليّةُ لا تطابق الدليل
  /// v1.5 في البروتوكول (مصادقةٌ وعنوانٌ وصيغةٌ ورمز QR) فلا فاتورةَ تُقبَل.
  /// فتبقى الفوترةُ الأردنيّةُ **لا تُرسِل** مهما كان المفتاحُ الرئيسيّ حتى
  /// إعادةِ كتابتها (دفعةٌ لاحقة).
  final bool providerServiceConformant;

  /// هل يلزم تحديدُ [TaxpayerKind] قبل التفعيل (ف-5)؟
  final bool requiresTaxpayerKind;

  /// سلّمُ نسب البوّابة للتحقّق قبل الإرسال؛ `null` = بلا قيدٍ إضافيّ.
  final List<double>? gatewayTaxRates;

  final double? defaultVatRate;
  final int? decimals;

  /// كودُ تصنيف «معفى» عند هذه البوّابة (ETA: نوعٌ فرعيّ، JoFotara: فئة).
  final String? exemptTaxCode;

  final List<String> buyerIdTypes;

  /// الرقمُ الضريبيّ أرقامٌ فقط (ض-3).
  final bool taxIdDigitsOnly;
  final int? taxIdWarnMinLength;
  final int? taxIdWarnMaxLength;

  /// ض-1: فاتورةُ ذمم/آجل ⇒ اسمُ المشتري الحقيقيّ **شرطُ بوّابة** (الدليل
  /// `:235,2637`).
  final bool creditInvoiceBuyerNameRequired;

  /// ف-6: فاتورةٌ يبقى منها مبلغٌ آجل = ذمم مهما بلغ جزؤها النقديّ.
  final bool mixedPaymentWithCreditIsCredit;

  /// ض-1: حدُّ اسم المشتري للنقديّ؛ `null` = لا حدّ.
  final double? cashBuyerNameThreshold;
  final bool cashBuyerNameThresholdInclusive;

  /// ض-1/ف-3: فواتيرُ المناطق التنمويّة ⇒ رقمُ المشتري الضريبيّ إجباريّ.
  final bool devZoneBuyerTinRequired;

  /// ض-1 (سياسةٌ رقابيّةٌ لا شرطٌ حكوميّ): العميلُ «المسجَّلُ ضريبيّاً» يلزمه
  /// رقمُه. هذا **افتراضُ** الشركة؛ وتتجاوزه `require_tin_for_registered`.
  final bool requireTinForRegisteredDefault;

  /// ف-4: جوازُ السفر عمودٌ خامٌّ داخليّ لا يُرسَل.
  final bool passportIsInternalOnly;

  bool get hasProvider => provider != EInvoiceProvider.none;
}

/// الأردن — جو-فوترة. **مفعَّلةٌ افتراضيّاً فقط حين الدولةُ = الأردن.**
const CountryProfile kJordanProfile = CountryProfile(
  code: 'JO',
  provider: EInvoiceProvider.jofotara,
  // قرارٌ ملزم (4): الخدمةُ لا تطابق الدليل v1.5 فلا إرسالَ حتى إعادة الكتابة.
  providerServiceConformant: false,
  requiresTaxpayerKind: true,
  gatewayTaxRates: kJoGatewayTaxRates,
  defaultVatRate: 16,
  decimals: 3,
  // ⚠️ الدليلُ يقول `Z` للمعفى؛ والكودُ القائم `E` (عيبٌ مسجَّل، يُصحَّح في
  // إعادة كتابة JoFotara لا هنا — القيمةُ هنا هي ما تستعمله الخدمةُ اليوم).
  exemptTaxCode: kJofotaraExemptTaxCategory,
  buyerIdTypes: kJoBuyerIdTypes,
  taxIdDigitsOnly: true,
  taxIdWarnMinLength: kJoTaxIdWarnMinLength,
  taxIdWarnMaxLength: kJoTaxIdWarnMaxLength,
  creditInvoiceBuyerNameRequired: true,
  mixedPaymentWithCreditIsCredit: true,
  cashBuyerNameThreshold: kJoCashBuyerNameThreshold,
  cashBuyerNameThresholdInclusive: kJoCashBuyerNameThresholdInclusive,
  devZoneBuyerTinRequired: true,
  requireTinForRegisteredDefault: true,
  passportIsInternalOnly: true,
);

/// مصر — ETA.
const CountryProfile kEgyptProfile = CountryProfile(
  code: 'EG',
  provider: EInvoiceProvider.eta,
  // ⚠️ `false` (دراسة التطابق 8-12 §3 وقرارُ المالك): العلامةُ كانت `true`
  // لأنّ أحداً لم يحكم بالمخالفة، لا لأنّ خدمةً طابقت الدليل — وكلُّ اختبارٍ
  // لمصر يجري على خادمٍ وهميّ. بُنيت الدفعةُ أ (بنّاء الحمولة v1.0 والتسلسل
  // القانونيّ الرسميّ وواجهة `EtaSigner` وتصحيح البروتوكول) لكنّ **التوقيعَ
  // الحقيقيَّ CAdES-BES على USB token غيرُ مبنيّ (الدفعة ب)**، ولا اتصالَ
  // preprod حقيقياً أُثبت.
  //
  // تعود `true` **بعد** الدفعتين ب وج **و**دليلٍ ماديٍّ محفوظٍ في المستودع بأنّ
  // مستنداً واحداً على الأقلّ من كلّ نوعٍ (فاتورة · إشعار دائن · إشعار مدين)
  // بلغ `status = valid` على preprod عبر `GET …/documents/{uuid}/details`.
  providerServiceConformant: false,
  defaultVatRate: 14,
  decimals: 2,
  exemptTaxCode: kEtaExemptTaxSubtype,
);

/// «لا شيء / محايد» — العراقُ وكلُّ دولةٍ بلا ملف: **كلُّ شروط الفوترة مطفأة**.
const CountryProfile kNoneProfile = CountryProfile(
  code: 'NONE',
  provider: EInvoiceProvider.none,
);

/// يحلّ الملفَّ من الإعدادين.
///
/// * `country_code` صريحٌ (`JO`/`EG`) ⇒ ملفُّه؛ أيُّ رمزٍ آخر غيرُ فارغ ⇒ محايد
///   (فالعراقُ مثلاً لا تتأثّر بشروط غيرها).
/// * غائبٌ ⇒ يُشتقّ **مرّةً** من العملة كمنطق `currencyDefaultsFor`:
///   JOD ⇒ الأردن، EGP ⇒ مصر، غيرُهما ⇒ محايد.
CountryProfile resolveCountryProfile({String? countryCode, String? currency}) {
  final explicit = countryCode?.trim().toUpperCase();
  if (explicit != null && explicit.isNotEmpty) {
    return switch (explicit) {
      'JO' => kJordanProfile,
      'EG' => kEgyptProfile,
      _ => kNoneProfile,
    };
  }
  return switch (currency?.trim().toUpperCase()) {
    'JOD' => kJordanProfile,
    'EGP' => kEgyptProfile,
    _ => kNoneProfile,
  };
}
