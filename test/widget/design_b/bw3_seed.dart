// بياناتُ B-W3 فوق عيّنة العدّة: فاتورتا شراءٍ ومسوّدتا مرتجع (بيعٌ وشراء)،
// كي لا تُلتقط قوائمُ المشتريات والمرتجعات فارغة.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/return_records_providers.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';

import 'design_b_rig.dart';

Future<void> seedBw3(WidgetTester tester, DesignBRig rig) async {
  final db = rig.container.read(databaseProvider);
  final drafts = rig.container.read(returnDraftsRepositoryProvider);
  await tester.runAsync(() async {
    final supplier = await (db.select(db.parties)
          ..where((p) => p.name.equals('شركة الأفق للتوريدات')))
        .getSingle();
    final warehouse = (await db.select(db.warehouses).get()).first;
    final purchases = <int>[];
    for (var i = 0; i < 2; i++) {
      purchases.add(
        await db.into(db.purchaseInvoices).insert(
              PurchaseInvoicesCompanion.insert(
                invoiceNumber: 'PINV-${2001 + i}',
                supplierId: supplier.id,
                warehouseId: warehouse.id,
                invoiceDate: DateTime.now(),
                total: Value(120.5 * (i + 1)),
                paid: Value(i == 0 ? 120.5 : 0),
              ),
            ),
      );
    }
    final sale = (await db.select(db.salesInvoices).get()).first;
    await drafts.saveDraft(
      ReturnDraftInput(
        kind: ReturnDraftKind.sales,
        originalInvoiceId: sale.id,
        quantities: const {},
        reason: 'تالف',
        total: 12.5,
        userId: 1,
      ),
    );
    await drafts.saveDraft(
      ReturnDraftInput(
        kind: ReturnDraftKind.purchase,
        originalInvoiceId: purchases.first,
        partyId: supplier.id,
        quantities: const {},
        reason: 'تالف',
        total: 20,
        userId: 1,
      ),
    );
  });
}
