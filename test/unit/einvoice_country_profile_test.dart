// ملفُّ الدولة + المفتاحُ الرئيسيّ للفوترة (دفعة «أ») — دوالُّ خالصةٌ بلا قاعدة.
//
// القرارُ الملزم: شروطُ الفوترة الأردنيّة **على مستوى الدولة لا النظام**، والمفتاحُ
// الرئيسيّ **مطفأٌ افتراضيّاً**، ولا يُرسَل شيءٌ للأردن (الخدمةُ لا تطابق
// الدليل v1.5) حتى بعد التفعيل.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/country_profile.dart';
import 'package:picpos_erp/core/config/einvoice_gate.dart';
import 'package:picpos_erp/core/tax/einvoice_exempt_codes.dart';

/// ملفُّ مصر **كما لو** كانت خدمتُها مطابقةً — حكمٌ اختباريٌّ صريح.
///
/// تعديلُ الدفعة أ (ETA): `kEgyptProfile.providerServiceConformant` صار `false`
/// (دراسة التطابق 8-12 §3). فالاختباراتُ التي تقيس أسبابَ الحكم **بعد** عتبة
/// المطابقة (لا تاريخ بدء · لا صفَّ إعداد · الإرسالُ مسموح) تحقن هذا الملفَّ
/// بدل الاعتماد على علامة الإنتاج، وهي لا تُضعَف: يبقى أدناه اختبارٌ يثبت أنّ
/// إنتاجَ مصر `canTransmit = false` الآن.
const CountryProfile _egConformantForTest = CountryProfile(
  code: 'EG',
  provider: EInvoiceProvider.eta,
  providerServiceConformant: true,
  defaultVatRate: 14,
  decimals: 2,
  exemptTaxCode: kEtaExemptTaxSubtype,
);

void main() {
  group('resolveCountryProfile', () {
    test('country_code صريحٌ يغلب العملة', () {
      expect(resolveCountryProfile(countryCode: 'JO', currency: 'EGP').code,
          'JO');
      expect(resolveCountryProfile(countryCode: ' eg ', currency: 'JOD').code,
          'EG');
    });

    test('الغيابُ يُشتقّ من العملة (منطقُ currencyDefaultsFor)', () {
      expect(resolveCountryProfile(currency: 'JOD'), same(kJordanProfile));
      expect(resolveCountryProfile(currency: 'EGP'), same(kEgyptProfile));
      expect(resolveCountryProfile(currency: 'IQD'), same(kNoneProfile));
      expect(resolveCountryProfile(), same(kNoneProfile),
          reason: 'تثبيتٌ بلا أيّ إعداد = محايد: لا شروطَ فوترة');
    });

    test('🔴 العراقُ ورمزٌ غيرُ معروف ⇒ محايدٌ حتى لو العملةُ دينارٌ أردنيّ', () {
      expect(resolveCountryProfile(countryCode: 'IQ', currency: 'JOD'),
          same(kNoneProfile),
          reason: 'شروطُ الأردن لا تتسرّب إلى دولةٍ أخرى بسبب العملة');
    });
  });

  group('قيمُ الملفّات', () {
    test('الأردن: الشروطُ مفعَّلةٌ في ملفّه وحدَه', () {
      const jo = kJordanProfile;
      expect(jo.provider, EInvoiceProvider.jofotara);
      expect(jo.requiresTaxpayerKind, isTrue);
      expect(jo.creditInvoiceBuyerNameRequired, isTrue);
      expect(jo.devZoneBuyerTinRequired, isTrue);
      expect(jo.requireTinForRegisteredDefault, isTrue);
      expect(jo.taxIdDigitsOnly, isTrue);
      expect(jo.cashBuyerNameThreshold, 10000);
      expect(jo.gatewayTaxRates, isNot(contains(14)),
          reason: 'البوّابةُ ترفض 14 و15 (الدليل :2619)');
      expect(jo.gatewayTaxRates, containsAll([0, 3, 7, 8, 16]));
      expect(jo.buyerIdTypes, ['TN', 'NIN', 'PN']);
      expect(jo.passportIsInternalOnly, isTrue,
          reason: 'جوازُ السفر داخليٌّ ولا يُرسَل (ف-4)');
      expect(jo.exemptTaxCode, kJofotaraExemptTaxCategory);
      expect(jo.providerServiceConformant, isFalse,
          reason: 'قرارٌ ملزم (4): الخدمةُ لا تطابق الدليل v1.5');
    });

    test('مصر: ETA بلا شروطٍ أردنيّة', () {
      const eg = kEgyptProfile;
      expect(eg.provider, EInvoiceProvider.eta);
      expect(eg.creditInvoiceBuyerNameRequired, isFalse);
      expect(eg.cashBuyerNameThreshold, isNull);
      expect(eg.devZoneBuyerTinRequired, isFalse);
      expect(eg.requireTinForRegisteredDefault, isFalse);
      expect(eg.requiresTaxpayerKind, isFalse);
      expect(eg.exemptTaxCode, kEtaExemptTaxSubtype);
      expect(eg.providerServiceConformant, isFalse,
          reason: 'دراسة التطابق §3: الخدمةُ لم تُثبَت مطابقتها بعد (لا توقيعَ '
              'حقيقيَّ ولا اتصالَ preprod) — تعود true بعد الدفعتين ب وج');
    });

    test('المحايد: كلُّ شروط الفوترة مطفأة', () {
      const n = kNoneProfile;
      expect(n.hasProvider, isFalse);
      expect(n.creditInvoiceBuyerNameRequired, isFalse);
      expect(n.cashBuyerNameThreshold, isNull);
      expect(n.devZoneBuyerTinRequired, isFalse);
      expect(n.requireTinForRegisteredDefault, isFalse);
      expect(n.taxIdDigitsOnly, isFalse);
      expect(n.gatewayTaxRates, isNull);
    });

    test('ثوابتُ «بانتظار رد المحاسب» بالقيمة الموصى بها', () {
      expect(kJoCashBuyerNameThreshold, 10000);
      expect(kJoCashBuyerNameThresholdInclusive, isTrue); // ف-1
      expect(kJoCashBuyerNameThresholdIncludesTax, isTrue); // ف-1
      expect(kJoTaxIdWarnMinLength, 6); // ف-2
      expect(kJoTaxIdWarnMaxLength, 10); // ف-2
    });
  });

  group('einvoiceEffective — المفتاحُ الرئيسيّ', () {
    EInvoiceGate gate({
      CountryProfile profile = kEgyptProfile,
      String? master,
      String? kind,
      String? start = '2026-12-01T00:00:00',
      bool config = true,
      bool licensed = true,
    }) =>
        einvoiceEffective(
          profile: profile,
          master: master,
          taxpayerKind: kind,
          startAt: start,
          providerConfigEnabled: config,
          licensed: licensed,
        );

    test('🔴 الافتراضيُّ مطفأ: لا مفتاحَ ⇒ لا فعّالة ولا إرسال', () {
      final g = gate();
      expect(g.masterOn, isFalse);
      expect(g.effective, isFalse);
      expect(g.canTransmit, isFalse);
      expect(g.reason, EInvoiceGateReason.masterOff);
      expect(EInvoiceGate.off.effective, isFalse);
    });

    test('قيمةٌ غيرُ «on» ⇒ مطفأ (الفشلُ يُقفِل)', () {
      for (final v in <String?>['off', '', 'true', '1', 'yes', 'ON ?']) {
        expect(gate(master: v).effective, isFalse, reason: 'master=$v');
      }
      expect(gate(master: ' ON ').effective, isTrue);
    });

    // تعديل (الدفعة أ): حكمٌ اختباريٌّ صريح (`_egConformantForTest`) بدل علامة
    // الإنتاج التي صارت false — فالاختبارُ يقيس منطقَ الحكم لا قيمةَ العلامة.
    test('مصر (خدمةٌ مطابقةٌ بحكمٍ اختباريّ) + on + منصّةٌ + بدء ⇒ مسموحٌ الإرسال',
        () {
      final g = gate(profile: _egConformantForTest, master: 'on');
      expect(g.effective, isTrue);
      expect(g.canTransmit, isTrue);
      expect(g.reason, EInvoiceGateReason.ok);
    });

    test('🔴 إنتاجُ مصر الآن: فعّالةٌ للشروط ولا إرسال (الخدمةُ غيرُ مطابقة)', () {
      final g = gate(master: 'on'); // kEgyptProfile — علامةُ الإنتاج
      expect(g.effective, isTrue, reason: 'الشروطُ تعمل');
      expect(g.canTransmit, isFalse,
          reason: 'بلا توقيعٍ حقيقيٍّ ولا اتصال preprod لا إرسالَ من مصر');
      expect(g.reason, EInvoiceGateReason.serviceNotConformant);
    });

    test('بلا تاريخ بدء ⇒ لا إرسال (لئلّا يُرسَل التاريخُ كلُّه) — ف-9', () {
      final g = gate(profile: _egConformantForTest, master: 'on', start: null);
      expect(g.effective, isTrue);
      expect(g.canTransmit, isFalse);
      expect(g.reason, EInvoiceGateReason.startAtMissing);
      expect(
          gate(profile: _egConformantForTest, master: 'on', start: 'ليس تاريخاً')
              .canTransmit,
          isFalse);
    });

    test('بلا صفّ إعدادٍ مفعَّل ⇒ لا إرسال', () {
      final g =
          gate(profile: _egConformantForTest, master: 'on', config: false);
      expect(g.canTransmit, isFalse);
      expect(g.reason, EInvoiceGateReason.noProviderConfig);
    });

    test('🔴 دولةٌ محايدة ⇒ لا يُشغَّل أصلاً حتى لو on', () {
      final g = gate(profile: kNoneProfile, master: 'on');
      expect(g.effective, isFalse);
      expect(g.canTransmit, isFalse);
      expect(g.reason, EInvoiceGateReason.noProvider);
    });

    test('غيرُ مرخَّص ⇒ لا فعّالة', () {
      expect(gate(master: 'on', licensed: false).effective, isFalse);
    });

    test('الأردن: نوعُ المكلَّف إلزاميٌّ قبل أن تُفعَّل (ف-5)', () {
      final noKind = gate(profile: kJordanProfile, master: 'on');
      expect(noKind.effective, isFalse);
      expect(noKind.reason, EInvoiceGateReason.taxpayerKindMissing);
      expect(gate(profile: kJordanProfile, master: 'on', kind: 'junk').effective,
          isFalse);
      for (final k in TaxpayerKind.values) {
        expect(
            gate(profile: kJordanProfile, master: 'on', kind: k.storageValue)
                .effective,
            isTrue,
            reason: k.name);
      }
    });

    test('🔴 الأردن + on + نوعٌ ⇒ الشروطُ تعمل لكنّ الإرسالَ معطَّلٌ بقرار', () {
      final g = gate(
          profile: kJordanProfile, master: 'on', kind: 'general_sales');
      expect(g.effective, isTrue, reason: 'الشروطُ تعمل');
      expect(g.canTransmit, isFalse,
          reason: 'خدمةُ JoFotara لا تطابق الدليل: لا إرسالَ حتى إعادة الكتابة');
      expect(g.reason, EInvoiceGateReason.serviceNotConformant);
    });

    test('مفاتيحُ التحكّم مسجَّلةٌ كمفاتيحِ فوترة', () {
      for (final k in [
        kEInvoiceMasterSettingKey,
        kEInvoiceStartAtSettingKey,
        kEInvoiceTaxpayerKindSettingKey,
        kCountryCodeSettingKey,
      ]) {
        expect(isEInvoiceControlSettingKey(k), isTrue, reason: k);
      }
      expect(isEInvoiceControlSettingKey('company_name'), isFalse);
      expect(kEInvoiceMasterSettingKey, 'einvoice_master');
      expect(kEInvoiceStartAtSettingKey, 'einvoice_start_at');
    });
  });

  test('TaxpayerKind.parse', () {
    expect(TaxpayerKind.parse('income'), TaxpayerKind.income);
    expect(TaxpayerKind.parse(' special_sales '), TaxpayerKind.specialSales);
    expect(TaxpayerKind.parse(null), isNull);
    expect(TaxpayerKind.parse(''), isNull);
    expect(TaxpayerKind.parse('x'), isNull);
  });
}
