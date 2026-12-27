// بياناتُ B-W4 فوق عيّنة العدّة: تصنيفان بحالتيهما، وموقعان، وعرضٌ، وعرضُ سعر.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/warehouse_locations_repository.dart';
import 'package:picpos_erp/presentation/warehouses_picpos/providers/warehouse_locations_providers.dart';

import 'design_b_rig.dart';

Future<void> seedBw5(WidgetTester tester, DesignBRig rig) async {
  final db = rig.container.read(databaseProvider);
  final locations = rig.container.read(warehouseLocationsRepositoryProvider);
  await tester.runAsync(() async {
    await db.into(db.categories).insert(
          CategoriesCompanion.insert(
            name: 'مجمّدات',
            isLocked: const Value(true),
            showInPos: const Value(false),
          ),
        );
    await db.into(db.categories).insert(
          CategoriesCompanion.insert(
            name: 'منزلية',
            color: const Value('#8B5CF6'),
            isExcluded: const Value(true),
          ),
        );

    final warehouse = (await db.select(db.warehouses).get()).first;
    final aisle = await locations.saveLocation(
      LocationDraft(
        warehouseId: warehouse.id,
        code: 'A',
        name: 'الممر الأول',
        type: 'aisle',
      ),
    );
    await locations.saveLocation(
      LocationDraft(
        warehouseId: warehouse.id,
        code: 'A-01',
        name: 'رف المشروبات',
        type: 'rack',
        parentId: aisle,
      ),
    );

    final products = await db.select(db.products).get();
    final offer = await db.into(db.offers).insert(
          OffersCompanion.insert(name: 'باقة الإفطار', offerPrice: 4.5),
        );
    for (final p in products.take(3)) {
      await db.into(db.offerItems).insert(
            OfferItemsCompanion.insert(
              offerId: offer,
              productId: p.id,
              quantity: 1,
            ),
          );
    }

    final quotation = await db.into(db.quotations).insert(
          QuotationsCompanion.insert(
            quotationNumber: 'QT-3001',
            warehouseId: warehouse.id,
            userId: 1,
            quotationDate: DateTime(2026, 12, 20, 10),
            subtotal: const Value(42),
            total: const Value(42),
          ),
        );
    await db.into(db.quotationItems).insert(
          QuotationItemsCompanion.insert(
            quotationId: quotation,
            productId: products.first.id,
            quantity: 12,
            unitPrice: 3.5,
            total: 42,
          ),
        );
  });
}
