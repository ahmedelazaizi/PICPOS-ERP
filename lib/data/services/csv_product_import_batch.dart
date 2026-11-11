import 'package:drift/drift.dart';

import '../../core/utils/arabic_utils.dart';
import '../../core/utils/uuid_v7.dart';
import '../database/database_barrel.dart';

typedef CsvProductImportRow = ({
  ProductsCompanion product,
  List<ProductUnitsCompanion> Function(int productId) units,
  void Function() accept,
  void Function(Object) reject,
});

/// Batch product/units writes without guessing sequence IDs (also on PostgreSQL).
Future<void> writeCsvProductChunk(
  AppDatabase db,
  List<CsvProductImportRow> rows,
) async {
  final prepared = [
    for (final row in rows)
      row.product.copyWith(
        globalId: Value(UuidV7.generate()),
        searchName: Value(ArabicUtils.normalize(row.product.name.value)),
      ),
  ];
  try {
    await db.transaction(() async {
      await db.batch((batch) => batch.insertAll(db.products, prepared));
      final gids = prepared.map((p) => p.globalId.value!).toList();
      final inserted = await (db.select(
        db.products,
      )..where((p) => p.globalId.isIn(gids))).get();
      final ids = {
        for (final product in inserted) product.globalId: product.id,
      };
      final units = <ProductUnitsCompanion>[];
      for (var i = 0; i < rows.length; i++) {
        units.addAll(
          rows[i]
              .units(ids[gids[i]]!)
              .map((unit) => unit.copyWith(globalId: Value(UuidV7.generate()))),
        );
      }
      await db.batch((batch) => batch.insertAll(db.productUnits, units));
    }, requireNew: true);
    for (final row in rows) {
      row.accept();
    }
  } catch (_) {
    // Preserve partial success while a failed SQL statement cannot poison PG's
    // outer transaction. Product and units have the same separate write boundary
    // as the legacy CSV path.
    for (final row in rows) {
      try {
        final id = await db.transaction(
          () => db.insertProduct(row.product),
          requireNew: true,
        );
        for (final unit in row.units(id)) {
          await db.transaction(
            () => db.insertProductUnit(unit),
            requireNew: true,
          );
        }
        row.accept();
      } catch (error) {
        row.reject(error);
      }
    }
  }
  db.invalidateProductCache();
}
