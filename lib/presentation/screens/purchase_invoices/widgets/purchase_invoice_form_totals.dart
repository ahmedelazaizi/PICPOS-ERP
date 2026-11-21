// أرقامُ نموذج فاتورة المشتريات القديم — بالدالّة المشتركة نفسِها التي يحفظ بها
// المحرّكُ (`canonicalPurchaseLineFigures`) لا بنسخةٍ منها.
//
// قرارُ المالك 2026-11-20: خصمُ المستند قبل الضريبة، يُوزَّع نسبيّاً والباقي
// للسطر الأكبر، والضريبةُ على صافي السطر بعد حصّته من الخصم، وJOD ثلاثُ خانات.
// كان النموذجُ يعرض `مجموع + ضريبةُ الإجماليّ − الخصم` فيُظهر 106 لفاتورةٍ يحفظها
// المحرّكُ 104.4 (100 بخصم 10 وضريبة 16%).
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/repositories/purchase_canonical_figures.dart';
import 'package:picpos_erp/domain/models/purchase_line_discount.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';

/// بنودُ النموذج (خرائطُه) كما يمرّرها للحفظ.
List<PurchaseItemParams> legacyPurchaseItemParams(
  List<Map<String, dynamic>> items,
) =>
    [
      for (final item in items)
        PurchaseItemParams(
          productId: (item['productId'] as num?)?.toInt() ?? 0,
          quantity: (item['quantity'] as num?)?.toDouble() ?? 0,
          unitCost: (item['unitCost'] as num?)?.toDouble() ?? 0,
          salePrice: 0,
          taxRate: (item['taxRate'] as num?)?.toDouble() ?? 0,
          // حبّةٌ مُطفأةٌ ⇒ معفىً: يصل المبلغُ صفراً فيبقى صفراً.
          taxAmount: item['taxEnabled'] == false
              ? 0
              : (item['taxAmount'] as num?)?.toDouble() ?? 0,
          discount: (item['discount'] as num?)?.toDouble() ?? 0,
        ),
    ];

/// ما يعرضه النموذجُ: الإجماليُّ الخام، والضريبةُ، والخصمُ الفعليُّ، والصافي.
class LegacyPurchaseTotals {
  const LegacyPurchaseTotals({
    required this.subtotal,
    required this.tax,
    required this.discount,
    required this.net,
  });

  /// مجموعُ كمّيّة × تكلفةٍ قبل أيّ خصمٍ وقبل الضريبة.
  final double subtotal;

  /// مجموعُ ضرائب السطور على صافيها بعد الخصم.
  final double tax;

  /// الخصمُ الفعليُّ: خصمُ المستند لا يقلّ عن مجموع خصوم السطور.
  final double discount;

  /// الصافي = الفرعيّ − الخصم + الضريبة.
  final double net;
}

/// [documentDiscount] هو **مجموعُ** الخصم (الترويسة + خصومُ السطور) كما يستقبله
/// المحرّكُ — لا حقلُ الترويسة وحدَه.
LegacyPurchaseTotals legacyPurchaseTotals(
  List<Map<String, dynamic>> items,
  double documentDiscount,
) {
  final params = legacyPurchaseItemParams(items);
  final figures = canonicalPurchaseLineFigures(params, documentDiscount);
  final gross = FinancialUtils.round(
    params.fold<double>(0, (a, p) => a + p.quantity * p.unitCost),
  );
  final tax = FinancialUtils.round(
    figures.taxes.fold<double>(0, (a, v) => a + v),
  );
  final net = FinancialUtils.round(
    figures.totals.fold<double>(0, (a, v) => a + v),
  );
  return LegacyPurchaseTotals(
    subtotal: gross,
    tax: tax,
    discount: FinancialUtils.round(gross + tax - net),
    net: net,
  );
}

/// بنودُ النموذج وحقلُ خصم الترويسة من فاتورةٍ **مخزَّنة** (تحريرٌ).
///
/// المخزَّنُ ليس ما يقبله المحرّك: التكلفةُ صافيةٌ بعد توزيع الخصم، و`discount`
/// مجموعُ الخصم. فتُعكَس بـ`resolvePurchaseLineGross` (وإلا وُزِّع الخصمُ مرّةً
/// ثانيةً وانخفضت التكلفةُ مع كلّ حفظ)، ويُطرَح مجموعُ خصوم السطور من الخصم.
({List<Map<String, dynamic>> items, double headerDiscount})
    legacyPurchaseEditState({
  required double invoiceDiscount,
  required List<
          ({
            int productId,
            double quantity,
            double unitCost,
            double lineNet,
            double taxRate,
            double taxAmount,
            double discount,
            Map<String, dynamic> extra
          })>
      rows,
}) {
  final gross = resolvePurchaseLineGross(
    // صافي السطر المخزَّن (total − tax) هو المرجع المقرَّب، لا كمّية × تكلفة الوحدة.
    netPerLine: [for (final r in rows) r.lineNet],
    explicitDiscountPerLine: [for (final r in rows) r.discount],
    documentDiscount: invoiceDiscount,
  );
  final explicitSum = FinancialUtils.round(
    rows.fold<double>(0, (a, r) => a + (r.discount > 0 ? r.discount : 0)),
  );
  final header = FinancialUtils.round(invoiceDiscount - explicitSum);
  final items = <Map<String, dynamic>>[];
  for (var i = 0; i < rows.length; i++) {
    final r = rows[i];
    final unit = r.quantity > 0 ? gross[i] / r.quantity : 0.0;
    final line = FinancialUtils.calculateLineSubtotal(r.quantity, unit);
    final enabled = r.taxAmount > 0;
    items.add({
      ...r.extra,
      'productId': r.productId,
      'quantity': r.quantity,
      'unitCost': unit,
      'taxRate': r.taxRate,
      'taxEnabled': enabled,
      'taxAmount':
          enabled ? FinancialUtils.calculateTaxAmount(line, r.taxRate) : 0.0,
      'lineTotal': line,
      'discount': r.discount,
    });
  }
  return (items: items, headerDiscount: header > 0 ? header : 0.0);
}
