import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/barcode_index_provider.dart';
import 'package:picpos_erp/data/providers/providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'live index refreshes after product and alternate barcode edits',
    () async {
      final db = AppDatabase.forTesting();
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      final id = await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              code: 'P1',
              name: 'Indexed',
              barcode: const Value('001234'),
              salePrice: const Value(10),
            ),
          );
      await db.insertProductBarcode(id, 'ALT-OLD');
      Future<void> indexed(String barcode) async {
        final ready = Completer<void>();
        final subscription = container.listen(productBarcodeIndexProvider, (
          _,
          snapshot,
        ) {
          if (!ready.isCompleted && snapshot?.lookup(barcode) != null)
            ready.complete();
        }, fireImmediately: true);
        try {
          await ready.future.timeout(const Duration(seconds: 5));
        } finally {
          subscription.close();
        }
      }

      await indexed('001234');
      expect(
        container.read(productBarcodeIndexProvider)!.lookup('ALT-OLD')?.id,
        id,
      );
      expect(
        container.read(productBarcodeIndexProvider)!.lookup('1234'),
        isNull,
      );
      await (db.update(db.products)..where((p) => p.id.equals(id))).write(
        const ProductsCompanion(barcode: Value('009999'), salePrice: Value(20)),
      );
      await indexed('009999');
      final refreshed = container.read(productBarcodeIndexProvider)!;
      expect(refreshed.lookup('001234'), isNull);
      expect(refreshed.lookup('009999')?.salePrice, 20);
      await (db.update(db.productBarcodes)
            ..where((b) => b.productId.equals(id)))
          .write(const ProductBarcodesCompanion(barcode: Value('ALT-NEW')));
      await indexed('ALT-NEW');
      expect(
        container.read(productBarcodeIndexProvider)!.lookup('ALT-OLD'),
        isNull,
      );
    },
  );
}
