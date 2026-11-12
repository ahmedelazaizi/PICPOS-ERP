import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import '../../domain/entities/product_entity.dart';
import 'providers.dart';

final _barcodeRowsProvider = StreamProvider<List<ProductBarcode>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.select(db.productBarcodes).watch();
});

/// A live snapshot, independent of the bounded/filtered product grid. While
/// loading (or on web), callers retain their existing indexed DB/API fallback.
final productBarcodeIndexProvider =
    Provider<ProductBarcodeIndex<ProductEntity>?>((ref) {
      if (kIsWeb) return null;
      final products = ref.watch(allProductsProvider).asData?.value;
      final aliases = ref.watch(_barcodeRowsProvider).asData?.value;
      if (products == null || aliases == null) return null;
      final ordered = [...products]..sort((a, b) => a.id.compareTo(b.id));
      final byId = {for (final product in ordered) product.id: product};
      final keys = <int, List<String>>{};
      for (final product in ordered) {
        if (product.barcode?.isNotEmpty == true) {
          keys[product.id] = [product.barcode!];
        }
      }
      // A primary barcode takes precedence over any alternate sharing its key.
      final primary = {
        for (final product in ordered)
          normalizeScannedBarcode(product.barcode ?? ''),
      };
      for (final alias in aliases) {
        // Tombstoned alternates no longer hold the barcode (same rule as the
        // canonical resolver in data/database/barcode_resolver.dart).
        if (alias.deletedAt == null &&
            byId.containsKey(alias.productId) &&
            !primary.contains(normalizeScannedBarcode(alias.barcode))) {
          (keys[alias.productId] ??= []).add(alias.barcode);
        }
      }
      return ProductBarcodeIndex<ProductEntity>()
        ..refresh(ordered, (product) => keys[product.id] ?? const []);
    });
