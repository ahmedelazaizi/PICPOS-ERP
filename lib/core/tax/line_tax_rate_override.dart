/// تعديلُ نسبة الضريبة على مستوى سطر الفاتورة — **استثناءٌ مسموحٌ** بقرار
/// المالك (القانونُ الأردنيّ)، فالأصلُ نسبةُ الصنف المسجَّلةُ عليه.
///
/// النموذجُ الحيّ (`PicPosInvoiceForm`) يُلحق بكلّ سطرٍ **خالفت نسبتُه نسبةَ
/// صنفه** المفتاحَ [kProductTaxRateKey] (نسبةُ الصنف وقتَ الحفظ) في خريطة
/// الحفظ. ومن يقرأ الخريطةَ (مسارُ حفظ المبيعات والمشتريات) يستعمل هذا الملفَّ
/// للتحقّق من النسبة ولتسجيل المخالفة في سجلّ التدقيق — دون أيّ جدولٍ جديد.
///
/// سطرٌ بلا هذا المفتاح = لا مخالفة (نسبةُ الصنف كما هي، أو صنفٌ جديدٌ أُنشئ
/// من الفاتورة نفسها، أو سطرٌ مفتوحٌ للتعديل لم تُمَسَّ نسبتُه).
library;

import 'tax_rate_policy.dart';

/// مفتاحُ نسبةِ الصنف في خريطة سطر الحفظ — يُكتب **فقط** عند المخالفة.
const String kProductTaxRateKey = 'productTaxRate';

/// مخالفةٌ واحدة: نسبةُ السطر ≠ نسبةِ صنفه.
class LineTaxRateOverride {
  const LineTaxRateOverride({
    required this.lineNo,
    required this.productId,
    required this.productName,
    required this.oldRate,
    required this.newRate,
  });

  /// رقمُ السطر في الفاتورة (يبدأ من 1).
  final int lineNo;
  final int productId;
  final String productName;

  /// نسبةُ الصنف وقتَ الحفظ.
  final double oldRate;

  /// النسبةُ المستعملةُ فعلاً على السطر (صفرٌ إن أُطفئت حبّةُ الضريبة).
  final double newRate;
}

/// النسبةُ التي تُطبَّق فعلاً على سطر الحفظ [item].
double effectiveLineRateOf(Map<String, dynamic> item) {
  if (item['taxEnabled'] == false) return 0.0;
  return (item['taxRate'] as num?)?.toDouble() ?? 0.0;
}

/// المخالفاتُ في [items] — الأسطرُ التي تحمل [kProductTaxRateKey] وتختلف
/// نسبتُها المستعملةُ عنه.
List<LineTaxRateOverride> detectLineTaxRateOverrides(
  List<Map<String, dynamic>> items,
) {
  final out = <LineTaxRateOverride>[];
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    final old = (item[kProductTaxRateKey] as num?)?.toDouble();
    if (old == null) continue;
    final now = effectiveLineRateOf(item);
    if ((now - old).abs() < 1e-9) continue;
    out.add(LineTaxRateOverride(
      lineNo: i + 1,
      productId: (item['productId'] as num?)?.toInt() ?? 0,
      productName: '${item['productName'] ?? ''}',
      oldRate: old,
      newRate: now,
    ));
  }
  return out;
}

/// يرمي [ArgumentError] إن حملت مخالفةٌ نسبةً خارج سلّم [TaxRatePolicy] —
/// لا نسبةَ حرّةً في أيّ مسار. (النسبةُ الافتراضيّةُ للصنف لا تُفحَص: لم
/// يخترها المستخدمُ على السطر.)
void assertLineTaxRatesAllowed(List<Map<String, dynamic>> items) {
  for (final o in detectLineTaxRateOverrides(items)) {
    TaxRatePolicy.assertAllowed(o.newRate);
  }
}
