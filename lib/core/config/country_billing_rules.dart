// شروطُ بيانات المشتري بحسب ملفّ الدولة — ض-1..ض-3 (ردّ المحاسب 6-12).
//
// ═══ دالّةٌ خالصة، وغيرُ موصولةٍ بمسار البيع بعد ═══
//
// هذه الدفعةُ تضع القاعدةَ في مكانها الصحيح (ملفُّ الدولة + المفتاحُ الرئيسيّ)
// وتُثبت بالاختبار أنّها **لا تعمل إلّا** حين `gate.effective`. وتوصيلُها بنماذج
// البيع (المنعُ وحفظُ المسودّة وحالةُ `blocked` في الكنسة) من دفعة «اكتمال
// الضريبة» (ب-4)، **خلف** هذا الحكم نفسه، فلا يُكتب منعٌ في مسار البيع العامّ
// بلا حارس (دراسة الفوترة §2-ج).
//
// ما تُقرّره الدالّة:
//   * شروطُ **البوّابة** (`blockEInvoice`): تعمل حين الفوترةُ فعّالةٌ وملفُّ
//     الدولة يعرّفها (الأردن). تمنع **إصدارَ الفاتورة الإلكترونيّة** لا البيعَ.
//   * سياساتُ **الشركة** (`companyPolicy`): رقابةٌ داخليّةٌ تختارها الشركة
//     بمفتاحِ إعدادٍ صريح، ولو بلا فوترةٍ إلكترونيّة (ض-1: سياسةٌ لا شرطٌ حكوميّ).
//   * **تنبيهات** (`advisory`): لا منعَ بسببها (طولُ الرقم، ف-2).
//
// المستهلكُ النهائيّ بلا رقمٍ لا يُوقَف أبداً (ض-1)؛ الحارسُ على «عميلٍ محدَّد».
library;

import 'einvoice_gate.dart';

/// «مسجَّل في ضريبة المبيعات»: نعم / لا / غير محدَّد (ض-3). `غير محدَّد` = لا منع.
enum VatRegistration { yes, no, unspecified }

enum BuyerRule {
  registeredWithoutTin,
  creditInvoiceNeedsBuyerName,
  cashOverThresholdNeedsBuyerName,
  devZoneNeedsBuyerTin,
  taxIdNotDigits,
  taxIdLengthOutOfRange,
}

enum RuleEnforcement { blockEInvoice, companyPolicy, advisory }

class BuyerRuleViolation {
  const BuyerRuleViolation(this.rule, this.enforcement, this.messageAr);
  final BuyerRule rule;
  final RuleEnforcement enforcement;
  final String messageAr;

  @override
  String toString() => '${rule.name}/${enforcement.name}';
}

/// وقائعُ الفاتورة اللازمة للحكم.
class BuyerInvoiceFacts {
  const BuyerInvoiceFacts({
    this.buyerName,
    this.buyerTaxId,
    this.vatRegistration = VatRegistration.unspecified,
    this.hasSpecificCustomer = false,
    this.creditRemaining = 0,
    this.cashPortion = 0,
    this.grossTotal = 0,
    this.isDevZoneInvoice = false,
  });

  final String? buyerName;
  final String? buyerTaxId;
  final VatRegistration vatRegistration;

  /// عميلٌ محدَّدٌ لا «مستهلكٌ نهائيّ».
  final bool hasSpecificCustomer;

  /// المتبقّي آجلاً (ف-6).
  final double creditRemaining;
  final double cashPortion;

  /// إجماليُّ الفاتورة **شاملَ الضريبة** بما يعادله بالدينار.
  final double grossTotal;
  final bool isDevZoneInvoice;
}

bool _blank(String? s) => s == null || s.trim().isEmpty;

/// يحكم على فاتورةٍ بحسب [gate] (ملفُّ الدولة + المفتاح الرئيسيّ).
///
/// [requireTinForRegistered] و[requireBuyerNameForCredit]: تجاوزاتُ الشركة
/// الصريحة (`null` = لا تجاوز ⇒ افتراضُ ملفّ الدولة **حين تكون الفوترةُ فعّالة**).
List<BuyerRuleViolation> evaluateBuyerRules({
  required EInvoiceGate gate,
  required BuyerInvoiceFacts facts,
  bool? requireTinForRegistered,
  bool? requireBuyerNameForCredit,
}) {
  final p = gate.profile;
  final gateRules = gate.effective;
  final out = <BuyerRuleViolation>[];

  final isCredit = facts.creditRemaining > 0.0005 &&
      (p.mixedPaymentWithCreditIsCredit || facts.cashPortion <= 0.0005);
  final nameMissing = _blank(facts.buyerName);
  final tinMissing = _blank(facts.buyerTaxId);

  // ── ض-1: ذمم/آجل ⇒ اسمٌ حقيقيّ (شرطُ بوّابةٍ في الأردن، وسياسةٌ في غيره).
  if (isCredit && nameMissing) {
    if (gateRules && p.creditInvoiceBuyerNameRequired) {
      out.add(const BuyerRuleViolation(
          BuyerRule.creditInvoiceNeedsBuyerName,
          RuleEnforcement.blockEInvoice,
          'فاتورة الذمم تتطلب اسم المشتري الحقيقي'));
    } else if (requireBuyerNameForCredit == true) {
      out.add(const BuyerRuleViolation(
          BuyerRule.creditInvoiceNeedsBuyerName,
          RuleEnforcement.companyPolicy,
          'سياسة الشركة: فاتورة الذمم تتطلب اسم المشتري الحقيقي'));
    }
  }

  // ── ض-1: نقديٌّ بلغ الحدَّ ⇒ اسمُ المشتري (شرطُ بوّابة، لا يعمل إلّا فعّالاً).
  final threshold = p.cashBuyerNameThreshold;
  if (gateRules && threshold != null && !isCredit && nameMissing) {
    final reached = p.cashBuyerNameThresholdInclusive
        ? facts.grossTotal >= threshold
        : facts.grossTotal > threshold;
    if (reached) {
      out.add(const BuyerRuleViolation(
          BuyerRule.cashOverThresholdNeedsBuyerName,
          RuleEnforcement.blockEInvoice,
          'الفاتورة النقدية بهذه القيمة تتطلب اسم المشتري'));
    }
  }

  // ── ض-1/ض-2: العميلُ «المسجَّلُ» يلزمه رقمُه — سياسةٌ رقابيّةٌ لا شرطٌ حكوميّ.
  // الافتراضُ من الملفّ لا يسري إلّا والفوترةُ فعّالة؛ والتجاوزُ الصريحُ يسري
  // دائماً. و«المنع» (ض-2) لا يكون إلّا حين تكون الفوترةُ فعّالة.
  if (facts.hasSpecificCustomer &&
      facts.vatRegistration == VatRegistration.yes &&
      tinMissing) {
    final policyOn = requireTinForRegistered ??
        (gateRules && p.requireTinForRegisteredDefault);
    if (policyOn) {
      out.add(BuyerRuleViolation(
          BuyerRule.registeredWithoutTin,
          gateRules
              ? RuleEnforcement.blockEInvoice
              : RuleEnforcement.companyPolicy,
          'العميل مسجَّل في ضريبة المبيعات ولا رقم ضريبياً محفوظاً له: '
          'استكمل الرقم أو احفظ الفاتورة كمسودة'));
    }
  }

  // ── ض-1/ف-3: المناطقُ التنمويّة ⇒ رقمُ المشتري إجباريّ.
  if (gateRules && p.devZoneBuyerTinRequired && facts.isDevZoneInvoice &&
      tinMissing) {
    out.add(const BuyerRuleViolation(
        BuyerRule.devZoneNeedsBuyerTin,
        RuleEnforcement.blockEInvoice,
        'فواتير المناطق التنموية تتطلب الرقم الضريبي للمشتري'));
  }

  // ── ض-3/ف-2: صيغةُ الرقم الضريبيّ — أرقامٌ فقط؛ والطولُ تنبيهٌ لا منع.
  final tin = facts.buyerTaxId?.trim() ?? '';
  if (gateRules && tin.isNotEmpty) {
    if (p.taxIdDigitsOnly && !RegExp(r'^[0-9]+$').hasMatch(tin)) {
      out.add(const BuyerRuleViolation(
          BuyerRule.taxIdNotDigits,
          RuleEnforcement.blockEInvoice,
          'الرقم الضريبي يقبل الأرقام فقط'));
    }
    final min = p.taxIdWarnMinLength;
    final max = p.taxIdWarnMaxLength;
    if ((min != null && tin.length < min) ||
        (max != null && tin.length > max)) {
      out.add(const BuyerRuleViolation(
          BuyerRule.taxIdLengthOutOfRange,
          RuleEnforcement.advisory,
          'طول الرقم الضريبي خارج المعتاد؛ تأكد منه (تنبيه لا منع)'));
    }
  }

  return out;
}
