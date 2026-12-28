// PO-1: the purchase order cycle from a CLIENT device to the main, through the
// real HTTP surface (fleet harness). The main is in-memory SQLite, or the
// PostgreSQL database passed in [mainDb].
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/repositories/purchase_orders_repository_impl.dart';
import 'package:picpos_erp/data/repositories/purchases_repository_impl.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/id_namespace_service.dart';

import 'fleet_harness.dart';

/// Submitting to the main posts nothing on the device: any call here is a bug.
class _NoAccounting extends Fake implements AccountingService {}

void po1ClientCycle({AppDatabase? Function()? mainDb}) {
  setUpAll(() => HttpOverrides.global = null);

  late Fleet fleet;
  late int productId;
  late int supplierId;
  late int whId;
  late int costCenterId;

  setUp(() async {
    fleet = await Fleet.startMain(mainDb: mainDb?.call());
    await fleet.useMain();
    final db = fleet.main.db;
    await Fleet.grantPermissions(
        db, 'محاسب', ['purchases_create', 'purchases_edit', 'purchases_delete']);
    whId = (await db.select(db.warehouses).get()).first.id;
    // Fillers so the supplier's id matches no warehouse id (as in a real shop).
    for (var i = 0; i < 6; i++) {
      await db.into(db.parties).insert(
          PartiesCompanion.insert(name: 'Filler $i', isSupplier: const Value(true)));
    }
    supplierId = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'PO Supplier', isSupplier: const Value(true)));
    costCenterId = await db.into(db.costCenters).insert(
        CostCentersCompanion.insert(code: 'PO-CC', name: 'Stores'));
    productId = await db.insertProduct(ProductsCompanion.insert(
        code: 'PO-RICE',
        name: 'Rice',
        salePrice: const Value(60.0),
        costPrice: const Value(40),
        taxRate: const Value(16),
        trackInventory: const Value(true)));
    expect(
        (await fleet.installClient(fleet.accountant, 'accountant', kAcctPw)).ok,
        isTrue,
        reason: '${fleet.accountant.report}');
  });
  tearDown(() => fleet.dispose());

  // 10 x 40 = 400 + 16% = 464, built exactly as the order form builds it.
  PurchaseOrderItemsCompanion line() => PurchaseOrderItemsCompanion.insert(
      orderId: 0,
      productId: productId,
      quantity: 10,
      unitCost: 40,
      total: 464,
      taxRate: const Value(16),
      taxAmount: const Value(64));

  Future<void> waitFor(Future<bool> Function() done) async {
    for (var i = 0; i < 100 && !await done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<List<PurchaseOrderData>> hostOrders() =>
      fleet.main.db.select(fleet.main.db.purchaseOrders).get();

  test('client creates a taxed order, approves it and converts it: the main '
      'holds the right supplier, tax, cost centre, stock and payable', () async {
    await fleet.login(fleet.accountant, 'accountant', kAcctPw);
    await fleet.use(fleet.accountant);
    final repo = PurchaseOrdersRepositoryImpl(fleet.accountant.db);
    await repo.createPurchaseOrder(
      supplierId: supplierId,
      warehouseId: whId,
      orderDate: DateTime(2026, 9, 1),
      costCenterId: costCenterId,
      items: [line()],
    );
    final db = fleet.main.db;
    final orders = await hostOrders();
    expect(orders, hasLength(1), reason: 'the main refused the client order');
    final order = orders.single;
    expect(order.supplierId, supplierId);
    expect(order.total, closeTo(464, 0.001));
    final stored = (await db.getPurchaseOrderItems(order.id)).single;
    expect(stored.taxRate, 16);
    expect(stored.taxAmount, closeTo(64, 0.001));

    // The delta pull a logged-in client runs: the order arrives with its
    // global id, which conversion and linking both send to the main.
    await fleet.deltaPull(fleet.accountant,
        ['parties', 'products', 'purchase_orders', 'purchase_order_items']);
    final local = fleet.accountant.db;
    final mirrored = await local.getPurchaseOrderByGlobalId(order.globalId!);
    expect(mirrored, isNotNull);

    // Each write starts a background pull. While the in-process main answers
    // it, the process-wide mode is the main's (`hostIsolation`), so a write
    // issued then would not be sent at all: wait for the pull to end.
    await fleet.settle();
    await repo.updatePurchaseOrderStatus(mirrored!.id, 'sent');
    await fleet.settle();
    await repo.updatePurchaseOrderStatus(mirrored.id, 'confirmed');
    await fleet.settle();
    // A status the main did not take is queued: show what the outbox holds.
    final queued = await local.select(local.syncOutbox).get();
    expect((await hostOrders()).single.status, 'confirmed',
        reason: 'local order ${mirrored.id}, host order ${order.id}, '
            'outbox: $queued');

    await repo.convertPOToInvoice(mirrored.id);
    await waitFor(
        () async => (await db.select(db.purchaseInvoices).get()).isNotEmpty);
    final invoice = (await db.select(db.purchaseInvoices).get()).single;
    expect(invoice.tax, closeTo(64, 0.001));
    expect(invoice.total, closeTo(464, 0.001));
    expect(invoice.costCenterId, costCenterId);
    final item = (await db.select(db.purchaseInvoiceItems).get()).single;
    expect(item.quantity, 10);
    expect(item.unitCost, 40);
    final supplier = await (db.select(db.parties)
          ..where((p) => p.id.equals(supplierId)))
        .getSingle();
    expect(supplier.balance, closeTo(464, 0.001));
    final consumed = (await db.getPurchaseOrderById(order.id))!;
    expect(consumed.status, 'received');
    expect(consumed.convertedToInvoiceId, invoice.id);
    final balance = await (db.select(db.inventoryBalances)
          ..where((b) => b.productId.equals(productId)))
        .get();
    expect(balance.fold<double>(0, (s, b) => s + b.quantity), 10);
  });

  test('a stale device can neither re-status nor delete an order the main has '
      'already invoiced', () async {
    await fleet.useMain();
    final db = fleet.main.db;
    final po = await db.createPurchaseOrder(
        supplierId: supplierId,
        warehouseId: whId,
        orderDate: DateTime(2026, 9, 1),
        items: [line()]);
    await db.updatePurchaseOrderStatus(po, 'confirmed');
    await db.convertPOToInvoice(po);

    final peer = await fleet.peer(fleet.accountant);
    expect((await peer.login('accountant', kAcctPw)).status, 200);
    final status = await peer
        .put('/api/purchase-orders/$po/status', {'status': 'cancelled'});
    expect(status.status, 409, reason: '$status');
    final removed = await peer.transport(
        'DELETE', '/api/purchase-orders/$po', peer.headers(), null);
    expect(removed.status, 409, reason: '$removed');
    expect((await db.getPurchaseOrderById(po))!.status, 'received');
    expect(await db.getPurchaseOrderItems(po), hasLength(1));
  });

  test('an order linked inside the client\'s purchase invoice keeps its cost '
      'centre on the main', () async {
    await fleet.useMain();
    final db = fleet.main.db;
    final po = await db.createPurchaseOrder(
        supplierId: supplierId,
        warehouseId: whId,
        orderDate: DateTime(2026, 9, 1),
        costCenterId: costCenterId,
        items: [line()]);
    await db.updatePurchaseOrderStatus(po, 'confirmed');
    final gid = (await db.getPurchaseOrderById(po))!.globalId!;

    await fleet.login(fleet.accountant, 'accountant', kAcctPw);
    await fleet.use(fleet.accountant);
    await fleet.deltaPull(fleet.accountant,
        ['parties', 'products', 'purchase_orders', 'purchase_order_items']);
    await fleet.settle();
    final local = fleet.accountant.db;
    final mirrored = (await local.getPurchaseOrderByGlobalId(gid))!;
    await PurchasesRepositoryImpl(local, _NoAccounting())
        .createInvoice(CreatePurchaseInvoiceParams(
      supplierId: mirrored.supplierId,
      warehouseId: mirrored.warehouseId,
      costCenterId: mirrored.costCenterId,
      sourceOrderId: mirrored.id,
      paid: 0,
      paymentMethod: 'credit',
      items: [
        PurchaseItemParams(
            productId: productId,
            quantity: 10,
            unitCost: 40,
            salePrice: 0,
            taxRate: 16,
            taxAmount: 64),
      ],
    ));
    await waitFor(
        () async => (await db.select(db.purchaseInvoices).get()).isNotEmpty);
    final invoice = (await db.select(db.purchaseInvoices).get()).single;
    expect(invoice.total, closeTo(464, 0.001));
    expect(invoice.costCenterId, costCenterId);
    expect((await db.getPurchaseOrderById(po))!.convertedToInvoiceId, invoice.id);
  });

  test('a purchase naming a cost centre the main does not have is saved '
      'without it, not refused', () async {
    await fleet.useMain();
    final db = fleet.main.db;
    final peer = await fleet.peer(fleet.accountant);
    expect((await peer.login('accountant', kAcctPw)).status, 200);
    for (final cc in [
      costCenterId,
      IdNamespaceService.clientIdFloor + costCenterId,
      costCenterId + 500,
    ]) {
      final r = await peer.post('/api/purchases', {
        'globalId': 'gid-cc-$cc',
        'supplierId': supplierId,
        'warehouseId': whId,
        'paid': 0,
        'paymentMethod': 'credit',
        'costCenterId': cc,
        'items': [
          {'productId': productId, 'quantity': 1, 'unitCost': 40},
        ],
      });
      expect(r.status, 200, reason: '$cc: $r');
      final saved = await (db.select(db.purchaseInvoices)
            ..where((i) => i.globalId.equals('gid-cc-$cc')))
          .getSingle();
      expect(saved.costCenterId, cc == costCenterId ? costCenterId : null);
    }
  });
}
