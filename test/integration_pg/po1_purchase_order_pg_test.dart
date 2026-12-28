// PO-1 on a PostgreSQL main: client device -> main (create, approve, convert,
// stale-device guards — ../helpers/po1_client_cycle.dart), then a partial
// warehouse receipt invoiced in two halves with exact money.
@Tags(['pg'])
@Timeout(Duration(minutes: 8))
library;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/wh_mobile_docs_schema.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_doc_store.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_receipt_posting.dart';

import '../helpers/fleet_harness.dart';
import '../helpers/po1_client_cycle.dart';
import '../helpers/po1_document_identity.dart';
import '_support/pg_fixture.dart';

void main() {
  Fleet.bindEnvironment();
  late PgTestFixture fx;
  setUp(() async => fx = await bootPgTestSchema());
  tearDown(() => fx.tearDown());

  group('client device -> PostgreSQL main', () {
    po1ClientCycle(mainDb: () => fx.db);
  });

  group('a device names its documents by global id', () {
    po1DocumentIdentity(mainDb: () => fx.db);
  });

  test('a half-received order is invoiced in two receipts: 4 then 6 of 10', () async {
    final db = fx.db;
    await db.ensureWhMobileDocsSchema();
    await db.syncDefaultAccounts();
    final store = WhDocStore(db);
    final wh = (await db.select(db.warehouses).get()).first.id;
    final user = (await db.select(db.users).get()).first.id;
    final supplier = await db.into(db.parties).insert(
        PartiesCompanion.insert(name: 'PG Supplier', isSupplier: const Value(true)));
    final product = await db.insertProduct(ProductsCompanion.insert(
        code: 'PG-PO', name: 'Rice', salePrice: const Value(60.0), costPrice: const Value(100),
        taxRate: const Value(14), trackInventory: const Value(true)));
    final po = await db.createPurchaseOrder(
      supplierId: supplier,
      warehouseId: wh,
      orderDate: DateTime(2026, 9, 1),
      items: [
        PurchaseOrderItemsCompanion.insert(
            orderId: 0, productId: product, quantity: 10, unitCost: 100, total: 1140,
            taxRate: const Value(14), taxAmount: const Value(140)),
      ],
    );
    await db.updatePurchaseOrderStatus(po, 'confirmed');
    final item = (await db.getPurchaseOrderItems(po)).single;

    Future<void> receive(String gid, double qty, double receivedAfter) async {
      final doc = await store.create(
          kind: 'po_receipt', state: 'submitted', warehouseId: wh, createdBy: user,
          deviceId: 'phone', gid: gid, refType: 'purchase_order', refId: '$po');
      await store.addLine(doc, lineGid: '$gid-line', productId: product, qty: qty, poItemId: item.id);
      await (db.update(db.purchaseOrderItems)..where((i) => i.id.equals(item.id)))
          .write(PurchaseOrderItemsCompanion(receivedQuantity: Value(receivedAfter)));
      await WhReceiptPosting(db, store).convert((await store.byGid(gid))!, user);
    }

    await receive('po1-receipt-1', 4, 4);
    var order = (await db.getPurchaseOrderById(po))!;
    expect(order.convertedToInvoiceId, isNull, reason: 'open until fully received');
    await expectLater(db.convertPOToInvoice(po), throwsException);
    await receive('po1-receipt-2', 6, 10);

    final invoices = await db.select(db.purchaseInvoices).get()
      ..sort((a, b) => a.id.compareTo(b.id));
    expect(invoices, hasLength(2));
    expect(invoices[0].tax, closeTo(56, 0.001));
    expect(invoices[0].total, closeTo(456, 0.001));
    expect(invoices[1].tax, closeTo(84, 0.001));
    expect(invoices[1].total, closeTo(684, 0.001));
    final balance = (await (db.select(db.parties)..where((p) => p.id.equals(supplier))).getSingle()).balance;
    expect(balance, closeTo(1140, 0.001));
    final stock = await (db.select(db.inventoryBalances)..where((b) => b.productId.equals(product))).get();
    expect(stock.fold<double>(0, (s, b) => s + b.quantity), 10);
    order = (await db.getPurchaseOrderById(po))!;
    expect(order.convertedToInvoiceId, invoices[1].id);
    expect(order.status, 'received');
  });
}
