// The tax rate the host publishes to the phone cashier in the POS catalog
// (`GET /api/m1/pos/bootstrap`).
//
// The phone states `taxRate` per line exactly as it came in the catalog and
// never computes the company default itself. The sale guard
// (`server_sale_tax_guard.dart`) accepts only the ONE effective rate, so the
// catalog must carry that very rate: exempt -> 0, else the product rate when
// > 0, else the company default (`pos_default_tax_rate`).
import '../../core/tax/effective_item_tax_rate.dart';
import '../../data/database/database.dart';
import 'server_totals_guard.dart' show serverDefaultTaxPercent;

/// Effective percent rate per product id for [products].
///
/// [exemptProductIds] are the products flagged «معفى من الضريبة».
Future<Map<int, double>> m1PosCatalogTaxRates(
  AppDatabase db,
  Iterable<Product> products,
  Set<int> exemptProductIds,
) async {
  final companyDefault = await serverDefaultTaxPercent(db);
  return {
    for (final p in products)
      p.id: effectiveItemTaxRate(
        rate: p.taxRate,
        exempt: exemptProductIds.contains(p.id),
        companyDefault: companyDefault,
      ),
  };
}
