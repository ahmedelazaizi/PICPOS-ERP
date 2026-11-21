// أرقامُ سطور فاتورة المشتريات **بعد الخصم** كما سيحفظها المحرّك — يُرسَلها
// العميلُ إلى الخادم ويكتبها في نسخته المحلّيّة.
//
// قرارُ المالك 2026-11-20: خصمُ المستند قبل الضريبة. والخادمُ يرفض (422
// `totals_mismatch`) أيَّ `taxAmount`/`total` مُرسَلٍ يخالف قاعدتَه، فعميلٌ يرسل
// ضريبةَ السطر محسوبةً قبل خصم المستند (كما تبنيها الشاشةُ للعرض الأوّلي) كان
// سيُرفَض. فتُحسَب هنا بالدالّتَين نفسَيهما اللتين يحفظ بهما المحرّك.
import '../../core/utils/financial_utils.dart';
import '../../domain/models/purchase_line_discount.dart';
import '../../domain/repositories/purchases_repository.dart';

/// ضريبةُ كلّ سطرٍ وإجماليُّه (صافٍ + ضريبة) بنفس ترتيب [items].
({List<double> taxes, List<double> totals}) canonicalPurchaseLineFigures(
  List<PurchaseItemParams> items,
  double documentDiscount,
) {
  final gross = [for (final i in items) i.quantity * i.unitCost];
  final explicit = [for (final i in items) i.appliedDiscount];
  final explicitSum = FinancialUtils.round(
    explicit.fold<double>(0, (a, v) => a + v),
  );
  final requested = documentDiscount > 0
      ? FinancialUtils.round(documentDiscount)
      : 0.0;
  final nets = resolvePurchaseLineNets(
    grossPerLine: gross,
    explicitDiscountPerLine: explicit,
    documentDiscount: requested > explicitSum ? requested : explicitSum,
  );
  final taxes = resolvePurchaseLineTaxes(
    lineNets: nets,
    taxRates: [for (final i in items) i.taxRate],
    suppliedTaxAmounts: [for (final i in items) i.taxAmount],
  );
  return (
    taxes: taxes,
    totals: [
      for (var k = 0; k < items.length; k++)
        FinancialUtils.round(nets[k] + taxes[k]),
    ],
  );
}
