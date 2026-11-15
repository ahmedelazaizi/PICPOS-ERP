@Tags(['needs_postgres'])
library;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/repositories/drift_quotations_repository.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'pg_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PgWorld w;
  late AppDatabase b;
  setUpAll(() async {
    w = await PgWorld.seed(await freshPg());
    b = extraPg();
    addTearDown(b.close);
    await b.customSelect('SELECT 1').get();
  });

  for (final kind in [
    'journal_entries',
    'sales_orders',
    'purchase_orders',
    'quotations',
    'inventory_bonds',
  ]) {
    test(
      '$kind: 16 real concurrent document writers persist contiguous unique numbers',
      () async {
        Future<int> create(AppDatabase db, int index) async {
          switch (kind) {
            case 'journal_entries':
              final debit = (await db.getAccountByCode('1111'))!.id;
              final credit = (await db.getAccountByCode('313'))!.id;
              return db.createJournalEntry(
                description: 'PG concurrent journal $index',
                date: DateTime.now(),
                lines: [
                  JournalLine(accountId: debit, debit: 1),
                  JournalLine(accountId: credit, credit: 1),
                ],
              );
            case 'sales_orders':
              return db.createSalesOrder(
                customerId: w.customer,
                warehouseId: w.warehouse,
                orderDate: DateTime.now(),
                userId: w.user,
                items: [
                  SalesOrderItemsCompanion.insert(
                    orderId: 0,
                    productId: w.product,
                    quantity: 1,
                    unitPrice: 100,
                    total: 100,
                  ),
                ],
              );
            case 'purchase_orders':
              return db.createPurchaseOrder(
                supplierId: w.supplier,
                warehouseId: w.warehouse,
                orderDate: DateTime.now(),
                items: [
                  PurchaseOrderItemsCompanion.insert(
                    orderId: 0,
                    productId: w.product,
                    quantity: 1,
                    unitCost: 60,
                    total: 60,
                  ),
                ],
              );
            case 'quotations':
              return DriftQuotationsRepository(db).saveQuotation(
                items: [w.line()],
                customerId: w.customer,
                warehouseId: w.warehouse,
                userId: w.user,
                subtotal: 100,
                discount: 0,
                tax: 0,
                total: 100,
              );
            case 'inventory_bonds':
              final services = PgWorld.services(db);
              try {
                return await services
                    .read(inventoryServiceProvider)
                    .createAddingBond(
                      warehouseId: w.warehouse,
                      userId: w.user,
                      items: [
                        InventoryBondItemsCompanion.insert(
                          bondId: 0,
                          productId: w.product,
                          quantity: 1,
                          unitCost: const Value(60),
                        ),
                      ],
                    );
              } finally {
                services.dispose();
              }
            default:
              throw StateError(kind);
          }
        }

        final results = await Future.wait(
          List.generate(16, (i) => create(i.isEven ? w.db : b, i)),
        );
        expect(results.toSet(), hasLength(16));
        final column = switch (kind) {
          'journal_entries' => 'entry_number',
          'quotations' => 'quotation_number',
          'inventory_bonds' => 'bond_number',
          _ => 'order_number',
        };
        final rows = await w.db
            .customSelect(
              'SELECT $column AS n FROM $kind '
              'WHERE id IN (${results.join(',')})',
            )
            .get();
        final numbers = rows.map((r) => r.data['n'] as String).toList();
        expect(numbers.toSet(), hasLength(16));
        final tails = numbers.map((n) => int.parse(n.split('-').last)).toList()
          ..sort();
        expect(
          tails,
          List.generate(16, (i) => tails.first + i),
          reason: '$kind numbers=$numbers',
        );
        await w.balanced();
      },
    );
  }
}
