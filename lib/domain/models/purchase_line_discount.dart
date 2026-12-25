// توزيعُ خصم فاتورة المشتريات على سطورها — **قاعدةٌ واحدةٌ بلا حالاتٍ خاصّة.**
//
// ═══ لماذا وُجدت ═══
//
// قرارُ المالك 2026-09-18 على تصميم فاتورة المشتريات: الخصمُ **لكلّ صنف**
// (يُثبَّت، لا مفتاح). وكان للفاتورة خصمٌ واحدٌ على المستند يوزّعه المحرّكُ
// **نسبةً إلى قيمة كلّ سطر** قبل أن يصل السطرَ المخزَّنَ وحركةَ المخزون
// ومتوسّطَ التكلفة.
//
// و`PurchaseInvoiceItems.discount` عمودٌ قائمٌ **بلا كاتب** — وله **قارئ**:
// `getPurchaseReturnItemDetails` يقسّطه بنسبة المرتجَع ويطبعه على مستند
// المرتجع. فهو يطبع صفراً دائماً منذ وُجد.
//
// ═══ القاعدة ═══
//
//   ‏١) خصمُ السطر الصريحُ يُطرَح أوّلاً.
//   ‏٢) وما بقي من خصم المستند يُوزَّع **نسبةً إلى ما بقي من قيمة السطور**.
//
// وهي قاعدةٌ واحدةٌ تغطّي الحالات الثلاث بلا فرعٍ خاصّ:
//   • بلا خصومِ سطورٍ ⇒ الباقي هو الخصمُ كلُّه والقاعدةُ تُنتج **عينَ**
//     التوزيع النسبيّ القديم حرفاً. وهذا شرطُ ألّا يتغيّر رقمٌ في فاتورةٍ
//     قديمةٍ أو في إعادةِ صندوقٍ صادرٍ أو مزامنة.
//   • بخصومٍ مجموعُها خصمُ المستند ⇒ الباقي صفرٌ وكلُّ سطرٍ يأخذ ما كُتب له.
//   • وبينهما ⇒ الصريحُ أوّلاً ثمّ الباقي على الجميع.
//
// ⚠️ 🔴 **والخصمُ يصل التكلفةَ مرّةً واحدةً بالضبط.** لو حُمل السطرُ خصمَه
// الصريحَ **و** ضُرب في معامل التوزيع لطُبِّق مرّتَين — وتكلفةٌ أقلُّ من
// الحقيقة تُضخّم الربحَ في كلّ بيعةٍ تاليةٍ من هذا الصنف، وتجعل مرتجعاً
// يردّ أقلَّ ممّا دُفع. ولهذا يُطرَح الصريحُ من الأساس **قبل** حساب المعامل.
//
// ⚠️ **والنتيجةُ قيمةُ السطر لا سعرُ الوحدة.** القسمةُ على الكمّيّة تقع عند
// المنادي، لأنّ كمّيّةَ صفرٍ حالةٌ يحرسها هو (سطرٌ فارغ) ولا معنى لقسمةٍ
// عليها هنا.

import 'dart:math' as math;
import '../../core/utils/financial_utils.dart';

export 'purchase_edit_change.dart';

/// قيمُ السطور **بعد** الخصم — بنفس ترتيب [grossPerLine].
///
/// [explicitDiscountPerLine] بنفس الطول؛ صفرٌ يعني «لا خصمَ صريحٌ لهذا
/// السطر» فيأخذ حصّتَه من الباقي وحدَها.
List<double> resolvePurchaseLineNets({
  required List<double> grossPerLine,
  required List<double> explicitDiscountPerLine,
  required double documentDiscount,
}) {
  assert(grossPerLine.length == explicitDiscountPerLine.length);
  if (grossPerLine.isEmpty) return const [];

  final afterExplicit = <double>[
    for (var i = 0; i < grossPerLine.length; i++)
      math.max(0.0, grossPerLine[i] - math.max(0.0, explicitDiscountPerLine[i])),
  ];
  final explicitSum = explicitDiscountPerLine.fold<double>(
      0, (a, d) => a + math.max(0.0, d));

  final residual = math.max(0.0, documentDiscount - explicitSum);
  final base = afterExplicit.fold<double>(0, (a, v) => a + v);
  if (residual <= 0 || base <= 0) {
    final rounded = [for (final value in afterExplicit) FinancialUtils.round(value)];
    final target = FinancialUtils.round(base);
    final remainder = FinancialUtils.round(
      target - rounded.fold<double>(0, (sum, value) => sum + value),
    );
    if (remainder != 0) {
      var largestIndex = 0;
      for (var i = 1; i < rounded.length; i++) {
        if (afterExplicit[i] > afterExplicit[largestIndex]) largestIndex = i;
      }
      rounded[largestIndex] =
          FinancialUtils.round(rounded[largestIndex] + remainder);
    }
    return rounded;
  }

  // المعاملُ لا ينزل تحت الصفر: خصمٌ أكبرُ من الباقي يُصفِّر السطورَ ولا
  // يقلبها سالبةً — والحارسُ على «الخصم > الإجمالي» يقع عند المنادي.
  final factor = math.max(0.0, (base - residual) / base);
  final rounded = [
    for (final v in afterExplicit) FinancialUtils.round(v * factor),
  ];
  final target = FinancialUtils.round(base - residual);
  final remainder = FinancialUtils.round(
    target - rounded.fold<double>(0, (sum, value) => sum + value),
  );
  if (remainder == 0) return rounded;
  var largestIndex = 0;
  for (var i = 1; i < rounded.length; i++) {
    if (afterExplicit[i] > afterExplicit[largestIndex]) largestIndex = i;
  }
  rounded[largestIndex] =
      FinancialUtils.round(rounded[largestIndex] + remainder);
  return rounded;
}

/// عكسُ [resolvePurchaseLineNets] — الإجماليُّ من الصافي المخزَّن.
///
/// ═══ لماذا وُجدت ═══
///
/// المحرّكُ يخزّن تكلفةَ السطر **صافيةً** بعد توزيع الخصم، ويستقبل من
/// النموذج تكلفةً **إجماليّةً** وخصمَ مستندٍ يوزّعه بنفسه. فشاشةُ التحرير
/// التي تملأ حقولَها من المخزَّن حرفاً تعطيه صافياً وتقول له «وزّع» —
/// **فيوزّع مرّةً ثانية**.
///
/// 🔴 **وكلُّ حفظٍ يخفّض التكلفة ثانيةً** ولو لم يُغيَّر حرف: ١٠٠ ← ٩٠ ←
/// ٨١ ← … ولا يظهر على الشاشة، إنّما في **متوسّط تكلفة الصنف** — فيُضخَّم
/// الربحُ في كلّ بيعةٍ تالية، ويردّ المرتجعُ أقلَّ ممّا دُفع.
///
/// ═══ والاشتقاق ═══
///
/// في الاتّجاه الأمام: `net_i = afterExplicit_i × (base − R) / base` حيث
/// `base = Σ afterExplicit` و`R` الباقي من خصم المستند. ومنه:
///
///     Σnet = base − R           ⇒  base = Σnet + R
///     afterExplicit_i = net_i × base / (base − R) = net_i × (Σnet + R) / Σnet
///     gross_i         = afterExplicit_i + explicit_i
///
/// فالعكسُ **دقيقٌ** لا تقريبيّ: الدورةُ تُعيد نفسَ الأرقام حرفاً.
///
/// ⚠️ **وصافٍ مجموعُه صفرٌ لا يُعكَس**: خصمٌ استوعب القيمةَ كلَّها يمحو
/// النِّسَبَ التي تُبنى عليها القسمة. فتُعاد الأصفارُ مضافاً إليها الصريحُ —
/// وهو أقربُ ما يمكن بناؤه بلا اختراع.
List<double> resolvePurchaseLineGross({
  required List<double> netPerLine,
  required List<double> explicitDiscountPerLine,
  required double documentDiscount,
}) {
  assert(netPerLine.length == explicitDiscountPerLine.length);
  if (netPerLine.isEmpty) return const [];

  final explicitSum = explicitDiscountPerLine.fold<double>(
      0, (a, d) => a + math.max(0.0, d));
  final residual = math.max(0.0, documentDiscount - explicitSum);
  final netSum = netPerLine.fold<double>(0, (a, v) => a + v);

  if (residual <= 0 || netSum <= 0) {
    return [
      for (var i = 0; i < netPerLine.length; i++)
        FinancialUtils.round(
          netPerLine[i] + math.max(0.0, explicitDiscountPerLine[i]),
        ),
    ];
  }

  final expand = (netSum + residual) / netSum;
  final gross = [
    for (var i = 0; i < netPerLine.length; i++)
      _roundInverseGross(
        netPerLine[i] * expand + math.max(0.0, explicitDiscountPerLine[i]),
      ),
  ];

  // Forward allocation rounds each net independently and assigns its
  // remainder to the largest line. Correct the inverse by that same rounded
  // forward result so a save/reload cycle reproduces the stored nets exactly.
  for (var pass = 0; pass < 2; pass++) {
    final reproduced = resolvePurchaseLineNets(
      grossPerLine: gross,
      explicitDiscountPerLine: explicitDiscountPerLine,
      documentDiscount: documentDiscount,
    );
    var changed = false;
    for (var i = 0; i < gross.length; i++) {
      final netDifference = FinancialUtils.round(netPerLine[i] - reproduced[i]);
      if (netDifference == 0) continue;
      gross[i] = FinancialUtils.round(gross[i] + netDifference /
          math.max(0.000001, 1 / expand));
      changed = true;
    }
    if (!changed) break;
  }
  return gross;
}

/// Forward allocation stores nets at currency precision, so inversion can
/// leave a sub-milliunit tail. Keep the configured currency precision; a
/// legitimate third decimal must not be snapped away.
double _roundInverseGross(double value) => FinancialUtils.round(value);

// ═══ ضريبةُ السطور بعد الخصم — قرارُ المالك 2026-11-20 ═══
//
// الضريبةُ على صافي السطر بعد خصمِه الصريح وحصّتِه من خصم المستند، لا على
// قيمته الإجماليّة: 100، خصم 10، ضريبة 16% ⇒ ضريبةٌ 14.400 والإجماليّ 104.400
// (كان 106). والسطرُ المعفى/المُطفأ يصل بـ`taxAmount = 0` فيبقى صفراً، وأيُّ مبلغٍ
// موجبٍ يُعاد حسابُه من النسبة على الصافي فلا يتجاوز منادٍ القاعدةَ بإرسال
// ضريبةٍ محسوبةٍ على الإجماليّ.

/// ضريبةُ كلّ سطرٍ على صافيه — بنفس ترتيب [lineNets].
///
/// [suppliedTaxAmounts]: `null` ⇒ لم يُمرَّر مبلغٌ (يُحسَب من النسبة إن وُجدت).
/// وإن كانت النسبةُ صفراً والمبلغُ موجباً (مبلغٌ بلا نسبة) بقي المبلغُ كما وصل.
List<double> resolvePurchaseLineTaxes({
  required List<double> lineNets,
  required List<double> taxRates,
  required List<double?> suppliedTaxAmounts,
}) {
  assert(lineNets.length == taxRates.length &&
      lineNets.length == suppliedTaxAmounts.length);
  return [
    for (var i = 0; i < lineNets.length; i++)
      _lineTax(
        net: lineNets[i],
        rate: taxRates[i],
        supplied: suppliedTaxAmounts[i],
      ),
  ];
}

double _lineTax({
  required double net,
  required double rate,
  required double? supplied,
}) {
  if (supplied != null && supplied <= 0) return 0.0;
  if (rate > 0) return FinancialUtils.calculateTaxAmount(net, rate);
  // مبلغٌ بلا نسبةٍ: لا نسبةَ يُعاد منها الحسابُ، فيبقى المبلغُ كما وصل
  // (الخادمُ يفرض نسبتَه قبل أن يصل هنا، فلا يمرّ منه مبلغٌ بلا نسبة).
  return supplied == null ? 0.0 : FinancialUtils.round(supplied);
}
