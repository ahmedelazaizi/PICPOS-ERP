// شروطُ بيانات المشتري (ض-1..ض-3) بحسب ملفّ الدولة والمفتاح الرئيسيّ.
//
// المقاس: (1) مفتاحٌ مطفأ ⇒ لا تحقّقَ أبداً · (2) دولةٌ غيرُ الأردن ⇒ لا شروطَ
// أردنيّة · (3) الأردن + المفتاحُ مفعَّل ⇒ الشروطُ تعمل · (4) سياساتُ الشركة
// الصريحةُ مستقلّةٌ عن الفوترة.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/country_billing_rules.dart';
import 'package:picpos_erp/core/config/country_profile.dart';
import 'package:picpos_erp/core/config/einvoice_gate.dart';

void main() {
  EInvoiceGate gateOf(CountryProfile p, {String? master, String? kind}) =>
      einvoiceEffective(
        profile: p,
        master: master,
        taxpayerKind: kind,
        startAt: '2026-12-01T00:00:00',
        providerConfigEnabled: true,
      );

  final joOn = gateOf(kJordanProfile, master: 'on', kind: 'general_sales');
  final joOff = gateOf(kJordanProfile); // المفتاحُ مطفأ
  final egOn = gateOf(kEgyptProfile, master: 'on');
  final noneOn = gateOf(kNoneProfile, master: 'on');

  /// فاتورةٌ بلا رقمٍ ولا اسم تخالف شروطَ الاسم والتسجيل والمنطقة التنمويّة.
  const worst = BuyerInvoiceFacts(
    buyerName: '',
    buyerTaxId: '',
    vatRegistration: VatRegistration.yes,
    hasSpecificCustomer: true,
    creditRemaining: 500,
    cashPortion: 0,
    grossTotal: 20000,
    isDevZoneInvoice: true,
  );

  /// رقمٌ ضريبيٌّ معيب: حروفٌ وطولٌ قصير.
  const badFormat = BuyerInvoiceFacts(buyerName: 'س', buyerTaxId: 'ABC-1');

  Set<BuyerRule> rulesOf(List<BuyerRuleViolation> v) =>
      v.map((e) => e.rule).toSet();

  group('🔴 المفتاحُ مطفأ ⇒ لا تحقّق إطلاقاً', () {
    test('الأردن بلا تفعيل: أسوأُ فاتورةٍ لا تُنتج مخالفةً', () {
      expect(evaluateBuyerRules(gate: joOff, facts: worst), isEmpty);
    });

    test('ولا حتى لتثبيتٍ بلا أيّ إعداد', () {
      expect(
          evaluateBuyerRules(gate: EInvoiceGate.off, facts: worst), isEmpty);
    });
  });

  group('🔴 دولةٌ غيرُ الأردن ⇒ لا شروط أردنيّة', () {
    test('مصر والمحايد، ولو فُعِّل المفتاح', () {
      expect(evaluateBuyerRules(gate: egOn, facts: worst), isEmpty);
      expect(evaluateBuyerRules(gate: noneOn, facts: worst), isEmpty);
    });

    test('إلّا سياسةُ شركةٍ صريحة (مستقلّةٌ عن الفوترة)', () {
      final v = evaluateBuyerRules(
        gate: EInvoiceGate.off,
        facts: worst,
        requireTinForRegistered: true,
        requireBuyerNameForCredit: true,
      );
      expect(rulesOf(v), {
        BuyerRule.registeredWithoutTin,
        BuyerRule.creditInvoiceNeedsBuyerName,
      });
      expect(v.every((e) => e.enforcement == RuleEnforcement.companyPolicy),
          isTrue,
          reason: 'سياسةُ شركةٍ لا منعُ فاتورةٍ إلكترونيّة (ض-2 مشروطٌ بالفعّالة)');
    });

    test('تجاوزٌ false لا يعطّل شرطَ بوّابةٍ أردنيّاً', () {
      final v = evaluateBuyerRules(
        gate: joOn,
        facts: const BuyerInvoiceFacts(creditRemaining: 100),
        requireBuyerNameForCredit: false,
      );
      expect(rulesOf(v), {BuyerRule.creditInvoiceNeedsBuyerName});
    });
  });

  group('الأردن + المفتاحُ مفعَّل ⇒ الشروطُ تعمل', () {
    test('صيغةُ الرقم: الحروفُ تُمنع والطولُ تنبيهٌ فقط', () {
      final v = evaluateBuyerRules(gate: joOn, facts: badFormat);
      expect(rulesOf(v),
          {BuyerRule.taxIdNotDigits, BuyerRule.taxIdLengthOutOfRange});
      expect(
          v
              .where((e) => e.rule == BuyerRule.taxIdLengthOutOfRange)
              .single
              .enforcement,
          RuleEnforcement.advisory,
          reason: 'الطولُ تنبيهٌ لا منع (ف-2)');
      expect(
          evaluateBuyerRules(
              gate: joOn,
              facts: const BuyerInvoiceFacts(buyerName: 'س', buyerTaxId: '123')),
          hasLength(1),
          reason: 'أرقامٌ قصيرةٌ: تنبيهُ طولٍ وحده');
      expect(evaluateBuyerRules(gate: joOff, facts: badFormat), isEmpty);
      expect(evaluateBuyerRules(gate: egOn, facts: badFormat), isEmpty);
    });

    test('فاتورةٌ بلا رقمٍ ولا اسم: التسجيلُ والذممُ والمنطقةُ التنمويّة', () {
      final v = evaluateBuyerRules(gate: joOn, facts: worst);
      expect(rulesOf(v), {
        BuyerRule.registeredWithoutTin,
        BuyerRule.creditInvoiceNeedsBuyerName,
        BuyerRule.devZoneNeedsBuyerTin,
      });
      expect(
          v
              .where((e) => e.rule == BuyerRule.registeredWithoutTin)
              .single
              .enforcement,
          RuleEnforcement.blockEInvoice,
          reason: 'ض-2: المنعُ يكون والفوترةُ فعّالة');
    });

    test('ض-1: مستهلكٌ نهائيّ بلا رقم لا يُوقَف (نقديٌّ دون الحدّ)', () {
      expect(
          evaluateBuyerRules(
              gate: joOn, facts: const BuyerInvoiceFacts(grossTotal: 50)),
          isEmpty);
    });

    test('ض-1: نقديٌّ بلغ 10,000 بالضبط ⇒ اسمُ المشتري (الحدُّ شاملٌ — ف-1)', () {
      expect(
          rulesOf(evaluateBuyerRules(
              gate: joOn, facts: const BuyerInvoiceFacts(grossTotal: 10000))),
          {BuyerRule.cashOverThresholdNeedsBuyerName});
      expect(
          evaluateBuyerRules(
              gate: joOn, facts: const BuyerInvoiceFacts(grossTotal: 9999.999)),
          isEmpty);
      expect(
          evaluateBuyerRules(
              gate: joOn,
              facts: const BuyerInvoiceFacts(
                  grossTotal: 20000, buyerName: 'شركة س')),
          isEmpty);
    });

    test('ف-6: دفعٌ مختلط يبقى منه آجلٌ = ذمم مهما كان الجزءُ النقديّ', () {
      final v = evaluateBuyerRules(
          gate: joOn,
          facts: const BuyerInvoiceFacts(
              creditRemaining: 1, cashPortion: 99999, grossTotal: 100000));
      expect(rulesOf(v), {BuyerRule.creditInvoiceNeedsBuyerName},
          reason: 'ذمم لا «نقديٌّ فوق الحدّ»');
    });

    test('ض-3: عميلٌ مسجَّل برقمٍ سليم، أو «غير محدَّد» ⇒ لا منع', () {
      expect(
          evaluateBuyerRules(
              gate: joOn,
              facts: const BuyerInvoiceFacts(
                  hasSpecificCustomer: true,
                  vatRegistration: VatRegistration.yes,
                  buyerTaxId: '1234567')),
          isEmpty);
      for (final r in [VatRegistration.unspecified, VatRegistration.no]) {
        expect(
            evaluateBuyerRules(
                gate: joOn,
                facts: BuyerInvoiceFacts(
                    hasSpecificCustomer: true, vatRegistration: r)),
            isEmpty,
            reason: r.name);
      }
    });

    test('المسجَّلُ بلا رقمٍ والمستهلكُ النهائيُّ (لا عميلَ محدَّد) لا يُحجَب', () {
      expect(
          evaluateBuyerRules(
              gate: joOn,
              facts: const BuyerInvoiceFacts(
                  hasSpecificCustomer: false,
                  vatRegistration: VatRegistration.yes)),
          isEmpty);
    });

    test('إيقافُ سياسة التسجيل صراحةً يعطّلها (سياسةٌ رقابيّةٌ لا شرطٌ حكوميّ)',
        () {
      expect(
          evaluateBuyerRules(
              gate: joOn,
              facts: const BuyerInvoiceFacts(
                  hasSpecificCustomer: true,
                  vatRegistration: VatRegistration.yes),
              requireTinForRegistered: false),
          isEmpty);
    });
  });
}
