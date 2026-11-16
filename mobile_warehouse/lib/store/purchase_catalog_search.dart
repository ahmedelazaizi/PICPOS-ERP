import 'package:picpos_api_client/picpos_api_client.dart';

/// Catalogue hits are identities, never authoritative tax/expiry/cost metadata.
List<WhPurchaseItem> purchaseCatalogMatches(
  Iterable<WhItem> catalog,
  Map<int, WhPurchaseItem> loaded,
  String query,
) => ProductSearchIndex<WhPurchaseItem>({
  for (final p in catalog) p.id: WhPurchaseItem(id: p.id, code: p.code,
    name: p.name, barcode: p.barcode),
  ...loaded,
}.values, name: (p) => p.name, code: (p) => p.code,
  barcodes: (p) => [if (p.barcode != null) p.barcode!],
).search(query);

Future<WhPurchaseItem> purchaseCatalogDetails(
  WarehouseLanClient client,
  WhPurchaseItem identity,
) async {
  final barcode = identity.barcode?.trim();
  final hasBarcode = barcode != null && barcode.isNotEmpty;
  final products = await client.purchaseItems(
    barcode: hasBarcode ? barcode : null,
    q: hasBarcode ? null : identity.code.length >= 2 ? identity.code : identity.name,
  );
  for (final product in products) {
    if (product.id == identity.id) return product;
  }
  throw const ApiError(kind: ApiErrorKind.rejected, code: 'item_not_found');
}
