import 'barcode_normalizer.dart';

/// First match wins, matching catalog order. Refresh replaces the entire
/// snapshot so removed or edited barcodes cannot linger in the index.
class ProductBarcodeIndex<T> {
  final Map<String, T> _products = {};

  T? lookup(String barcode) => _products[normalizeScannedBarcode(barcode)];

  void refresh(Iterable<T> products, Iterable<String> Function(T) barcodes) {
    _products.clear();
    for (final product in products) {
      for (final barcode in barcodes(product)) {
        final key = normalizeScannedBarcode(barcode);
        if (key.isNotEmpty) _products.putIfAbsent(key, () => product);
      }
    }
  }
}
