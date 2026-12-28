// DEL-1: the product delete rule, run on SQLite and on PostgreSQL.
//
// One case per kind of document: with the document the delete is refused and
// names it; nothing is written. Without any, the item goes and its code and
// barcodes are free again.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/product_deletion.dart';
import 'package:picpos_erp/data/database/wh_mobile_docs_schema.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart' as shelf;

/// The rows documents hang on.
class DeletionWorld {
  DeletionWorld(this.db);

  final AppDatabase db;
  late int userId, warehouseId, partyId, branchId;
  final DateTime day = DateTime(2026, 12, 20, 10);
  int _seq = 0;

  static Future<DeletionWorld> create(AppDatabase db) async {
    final w = DeletionWorld(db);
    w.userId = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'del1', passwordHash: 'x', displayName: 'DEL-1'));
    w.branchId =
        await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع'));
    w.warehouseId = await db
        .into(db.warehouses)
        .insert(WarehousesCompanion.insert(name: 'مستودع الحذف'));
    w.partyId = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'مورد الحذف', isSupplier: const Value(true)));
    return w;
  }

  Future<int> product({String? code, String? barcode, String? globalId}) {
    final n = ++_seq;
    return db.insertProduct(ProductsCompanion.insert(
      code: code ?? 'DEL-$n',
      name: 'صنف الحذف $n',
      barcode: Value(barcode),
      globalId: Value(globalId ?? 'gid-del-$n'),
      salePrice: const Value(5),
      costPrice: const Value(2),
    ));
  }

  Future<Product> row(int id) =>
      (db.select(db.products)..where((p) => p.id.equals(id))).getSingle();

  Future<int> salesInvoice(String number) =>
      db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
          invoiceNumber: number,
          warehouseId: warehouseId,
          userId: userId,
          invoiceDate: day));

  Future<int> salesItem(int invoiceId, int productId) =>
      db.into(db.salesInvoiceItems).insert(SalesInvoiceItemsCompanion.insert(
          invoiceId: invoiceId,
          productId: productId,
          quantity: 1,
          unitPrice: 5,
          total: 5));

  Future<(int, int)> purchase(String number, int productId) async {
    final id = await db.into(db.purchaseInvoices).insert(
        PurchaseInvoicesCompanion.insert(
            invoiceNumber: number,
            supplierId: partyId,
            warehouseId: warehouseId,
            invoiceDate: day));
    final item = await db.into(db.purchaseInvoiceItems).insert(
        PurchaseInvoiceItemsCompanion.insert(
            invoiceId: id,
            productId: productId,
            quantity: 1,
            unitCost: 2,
            total: 2));
    return (id, item);
  }

  Future<int> recipe(String code, int finishedProductId) =>
      db.into(db.billOfMaterials).insert(BillOfMaterialsCompanion.insert(
          finishedProductId: finishedProductId, bomCode: code));

  Future<void> quotation(String number, int productId,
      {DateTime? cancelledAt}) async {
    final id = await db.into(db.quotations).insert(QuotationsCompanion.insert(
        quotationNumber: number,
        warehouseId: warehouseId,
        userId: userId,
        quotationDate: day,
        cancelledAt: Value(cancelledAt)));
    await db.into(db.quotationItems).insert(QuotationItemsCompanion.insert(
        quotationId: id,
        productId: productId,
        quantity: 1,
        unitPrice: 5,
        total: 5));
  }

  Future<void> movement(int productId, String type) =>
      db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
          productId: productId,
          warehouseId: warehouseId,
          movementType: type,
          quantity: 3,
          balanceAfter: 3));

  Future<void> comboComponent(String meal, int productId) async {
    final combo = await product();
    await (db.update(db.products)..where((p) => p.id.equals(combo)))
        .write(ProductsCompanion(name: Value(meal)));
    final group = await db.into(db.comboGroups).insert(
        ComboGroupsCompanion.insert(productId: combo, name: 'اختيار'));
    await db.into(db.comboItems).insert(ComboItemsCompanion.insert(
        groupId: group, componentProductId: productId));
  }

  Future<void> linkedModifier(String name, int productId) async {
    final group = await db.createModifierGroup(name: 'إضافات');
    await db.customStatement('INSERT INTO modifier_items '
        '(group_id, name, extra_price, linked_product_id, stock_quantity) '
        "VALUES ($group, '$name', 0.5, $productId, 0.03)");
  }
}

typedef _Seed = Future<void> Function(DeletionWorld w, int productId);

/// (what the refusal must say, how the item gets used).
final List<(String, _Seed)> _blockers = [
  ('فاتورة بيع رقم SI-1', (w, p) async => w.salesItem(await w.salesInvoice('SI-1'), p)),
  ('فاتورة شراء رقم PI-1', (w, p) => w.purchase('PI-1', p)),
  ('عرض سعر رقم Q-1', (w, p) => w.quotation('Q-1', p)),
  ('عرض سعر رقم Q-X', (w, p) => w.quotation('Q-X', p, cancelledAt: w.day)),
  (
    'طلب بيع رقم SO-1',
    (w, p) async {
      final db = w.db;
      final id = await db.into(db.salesOrders).insert(
          SalesOrdersCompanion.insert(
              orderNumber: 'SO-1', warehouseId: w.warehouseId, orderDate: w.day));
      await db.into(db.salesOrderItems).insert(SalesOrderItemsCompanion.insert(
          orderId: id, productId: p, quantity: 1, unitPrice: 5, total: 5));
    }
  ),
  (
    'أمر شراء رقم PO-1',
    (w, p) async {
      final db = w.db;
      final id = await db.into(db.purchaseOrders).insert(
          PurchaseOrdersCompanion.insert(
              orderNumber: 'PO-1',
              supplierId: w.partyId,
              warehouseId: w.warehouseId,
              orderDate: w.day));
      await db.into(db.purchaseOrderItems).insert(
          PurchaseOrderItemsCompanion.insert(
              orderId: id, productId: p, quantity: 1, unitCost: 2, total: 2));
    }
  ),
  (
    'سند تسليم رقم DO-1',
    (w, p) async {
      final db = w.db;
      // The invoice was edited after the note: only the note still names the item.
      final invoice = await w.salesInvoice('SI-DN');
      final id = await db.into(db.deliveryNotes).insert(
          DeliveryNotesCompanion.insert(
              noteNumber: 'DO-1',
              noteDate: w.day,
              invoiceId: invoice,
              warehouseId: w.warehouseId,
              userId: w.userId));
      await db.into(db.deliveryNoteItems).insert(
          DeliveryNoteItemsCompanion.insert(
              noteId: id, invoiceItemId: 77, productId: p, orderedQty: 1, qty: 1));
    }
  ),
  (
    'فاتورة معلقة رقم HOLD-1',
    (w, p) async {
      final db = w.db;
      final id = await db
          .into(db.heldOrders)
          .insert(HeldOrdersCompanion.insert(holdNumber: 'HOLD-1'));
      await db.into(db.heldOrderItems).insert(HeldOrderItemsCompanion.insert(
          heldOrderId: id, productId: p, quantity: 1, unitPrice: 5));
    }
  ),
  (
    'طلب طاولة «طاولة 7»',
    (w, p) async {
      final db = w.db;
      final table = await db
          .into(db.restaurantTables)
          .insert(RestaurantTablesCompanion.insert(name: 'طاولة 7'));
      final id = await db.into(db.tableOrders).insert(
          TableOrdersCompanion.insert(
              tableId: table, status: const Value('cancelled')));
      await db.into(db.tableOrderItems).insert(TableOrderItemsCompanion.insert(
          tableOrderId: id, productId: p, quantity: 1, unitPrice: 5, total: 5));
    }
  ),
  (
    'أمر مطبخ رقم WO-1',
    (w, p) async {
      final db = w.db;
      final id = await db
          .into(db.workOrders)
          .insert(WorkOrdersCompanion.insert(orderNumber: 'WO-1'));
      await db.into(db.workOrderItems).insert(WorkOrderItemsCompanion.insert(
          workOrderId: id, productId: p, productName: 'x', quantity: 1));
    }
  ),
  ('وصفة تصنيع رقم BOM-1', (w, p) => w.recipe('BOM-1', p)),
  (
    'مكوّن في وصفة تصنيع رقم BOM-2',
    (w, p) async {
      final db = w.db;
      final bom = await w.recipe('BOM-2', await w.product());
      await db.into(db.bomComponents).insert(BomComponentsCompanion.insert(
          bomId: bom, rawMaterialId: p, quantity: 1));
    }
  ),
  (
    'أمر تصنيع رقم MO-1',
    (w, p) async {
      final db = w.db;
      final bom = await w.recipe('BOM-3', p);
      await db.into(db.manufacturingOrders).insert(
          ManufacturingOrdersCompanion.insert(
              orderNumber: 'MO-1',
              bomId: bom,
              orderedQty: 1,
              warehouseId: w.warehouseId,
              startDate: w.day));
      // The recipe was removed since; the order still counts.
      await (db.update(db.billOfMaterials)..where((b) => b.id.equals(bom)))
          .write(BillOfMaterialsCompanion(deletedAt: Value(w.day)));
    }
  ),
  (
    'استهلاك وصفة في فاتورة بيع رقم SI-BOM',
    (w, p) async {
      final db = w.db;
      final sold = await w.product();
      final invoice = await w.salesInvoice('SI-BOM');
      final item = await w.salesItem(invoice, sold);
      await db.into(db.saleBomConsumptions).insert(
          SaleBomConsumptionsCompanion.insert(
              saleInvoiceId: invoice,
              saleInvoiceItemId: item,
              bomId: await w.recipe('BOM-4', sold),
              rawMaterialId: p,
              consumedQty: 1,
              unitCostAtSale: 2,
              warehouseId: w.warehouseId,
              globalId: 'gid-sbc'));
    }
  ),
  (
    'أمر تقطيع رقم BU-1',
    (w, p) => w.db.customStatement(
        'INSERT INTO butchery_orders (id, order_number, carcass_product_id, '
        'warehouse_id, carcass_quantity, carcass_weight, carcass_total_cost) '
        "VALUES (9101, 'BU-1', $p, ${w.warehouseId}, 1, 1, 1)")
  ),
  (
    'أمر تقطيع رقم BU-2',
    (w, p) async {
      final carcass = await w.product();
      await w.db.customStatement(
          'INSERT INTO butchery_orders (id, order_number, carcass_product_id, '
          'warehouse_id, carcass_quantity, carcass_weight, carcass_total_cost) '
          "VALUES (9102, 'BU-2', $carcass, ${w.warehouseId}, 1, 1, 1)");
      await w.db.customStatement(
          'INSERT INTO butchery_order_lines (id, order_id, output_product_id, '
          'actual_weight) VALUES (9103, 9102, $p, 1)');
    }
  ),
  (
    'قالب تقطيع «قالب-1»',
    (w, p) => w.db.customStatement(
        'INSERT INTO butchery_templates (id, carcass_product_id, name) '
        "VALUES (9104, $p, 'قالب-1')")
  ),
  (
    'قالب تقطيع «قالب-2»',
    (w, p) async {
      final carcass = await w.product();
      await w.db.customStatement(
          'INSERT INTO butchery_templates (id, carcass_product_id, name) '
          "VALUES (9105, $carcass, 'قالب-2')");
      await w.db.customStatement(
          'INSERT INTO butchery_template_lines (id, template_id, '
          'output_product_id) VALUES (9106, 9105, $p)');
    }
  ),
  (
    'قائمة أسعار «جملة»',
    (w, p) async {
      final db = w.db;
      final id = await db
          .into(db.priceLists)
          .insert(PriceListsCompanion.insert(name: 'جملة', code: 'PL-1'));
      await db.into(db.priceListItems).insert(PriceListItemsCompanion.insert(
          priceListId: id, productId: p, price: 4));
    }
  ),
  (
    'عرض ترويجي «باقة الشتاء»',
    (w, p) async {
      final db = w.db;
      final id = await db
          .into(db.offers)
          .insert(OffersCompanion.insert(name: 'باقة الشتاء', offerPrice: 9));
      await db.into(db.offerItems).insert(
          OfferItemsCompanion.insert(offerId: id, productId: p, quantity: 1));
    }
  ),
  ('مكوّن في وجبة «وجبة 1»', (w, p) => w.comboComponent('وجبة 1', p)),
  ('إضافة مرتبطة بالمخزون «جبنة»', (w, p) => w.linkedModifier('جبنة', p)),
  (
    'جرد رقم',
    (w, p) async {
      final db = w.db;
      final id =
          await db.into(db.stockAudits).insert(StockAuditsCompanion.insert());
      await db.into(db.stockAuditItems).insert(StockAuditItemsCompanion.insert(
          auditId: id,
          productId: p,
          expectedQuantity: 0,
          actualQuantity: 0,
          difference: 0));
    }
  ),
  (
    'جرد دوري رقم',
    (w, p) async {
      final db = w.db;
      final plan = await db.into(db.cycleCountPlans).insert(
          CycleCountPlansCompanion.insert(
              name: 'خطة', warehouseId: w.warehouseId));
      final task = await db.into(db.cycleCountTasks).insert(
          CycleCountTasksCompanion.insert(planId: plan, taskDate: w.day));
      await db.into(db.cycleCountItems).insert(CycleCountItemsCompanion.insert(
          taskId: task, productId: p, expectedQty: 0));
    }
  ),
  (
    'سند مخزون رقم BOND-1',
    (w, p) async {
      final db = w.db;
      final id = await db.into(db.inventoryBonds).insert(
          InventoryBondsCompanion.insert(
              bondNumber: 'BOND-1', warehouseId: w.warehouseId));
      await db.into(db.inventoryBondItems).insert(
          InventoryBondItemsCompanion.insert(
              bondId: id, productId: p, quantity: 1));
    }
  ),
  (
    'طلب مخزون بين الفروع رقم REQ-1',
    (w, p) async {
      final db = w.db;
      final id = await db.into(db.stockRequisitions).insert(
          StockRequisitionsCompanion.insert(
              requisitionNumber: 'REQ-1',
              fromBranchId: w.branchId,
              toBranchId: w.branchId));
      await db.into(db.stockRequisitionItems).insert(
          StockRequisitionItemsCompanion.insert(
              requisitionId: id, productId: p, quantity: 1));
    }
  ),
  (
    'مستند مخزن من الهاتف رقم',
    (w, p) async {
      await w.db.ensureWhMobileDocsSchema();
      await w.db.customStatement(
          'INSERT INTO wh_mobile_docs (id, global_id, kind, state, '
          'warehouse_id, created_by, created_at, updated_at) VALUES '
          "(9201, 'gid-wh', 'voucher', 'cancelled', ${w.warehouseId}, "
          '${w.userId}, 1, 1)');
      await w.db.customStatement(
          'INSERT INTO wh_mobile_doc_lines (id, doc_id, line_global_id, '
          "product_id, qty_base, observed_at) VALUES (9202, 9201, 'gid-wl', "
          '$p, 1, 1)');
    }
  ),
  (
    'كشف تكلفة واردة رقم LC-1',
    (w, p) async {
      final db = w.db;
      final (invoice, item) = await w.purchase('PI-LC', await w.product());
      final id = await db.into(db.landedCostSheets).insert(
          LandedCostSheetsCompanion.insert(
              purchaseInvoiceId: invoice, sheetNumber: 'LC-1'));
      await db.into(db.landedCostAllocations).insert(
          LandedCostAllocationsCompanion.insert(
              sheetId: id,
              productId: p,
              purchaseItemId: item,
              originalCost: 1,
              allocatedAmount: 1,
              newUnitCost: 2,
              quantity: 1));
    }
  ),
  (
    'دفعة مخزون رقم LOT-1',
    (w, p) async {
      final db = w.db;
      await db.into(db.productBatches).insert(ProductBatchesCompanion.insert(
          productId: p,
          warehouseId: w.warehouseId,
          batchNumber: 'LOT-1',
          expiryDate: w.day));
    }
  ),
  ('رصيد افتتاحي', (w, p) => w.movement(p, 'opening_stock')),
  ('حركة مخزون', (w, p) => w.movement(p, 'adjustment')),
  (
    'رصيد مخزون',
    (w, p) => w.db.into(w.db.inventoryBalances).insert(
        InventoryBalancesCompanion.insert(
            productId: p,
            warehouseId: w.warehouseId,
            quantity: const Value(4)))
  ),
  (
    'رصيد مخزون',
    (w, p) async {
      await w.db.customStatement(
          'INSERT INTO warehouse_locations (id, warehouse_id, bin_code, '
          "barcode) VALUES (9301, ${w.warehouseId}, 'BIN-DEL', 'BIN-DEL')");
      await w.db.customStatement(
          'INSERT INTO location_stock (id, product_id, warehouse_id, '
          'location_id, quantity) VALUES (9302, $p, ${w.warehouseId}, 9301, 2)');
    }
  ),
  (
    'رصيد مخزون',
    (w, p) => (w.db.update(w.db.products)..where((x) => x.id.equals(p)))
        .write(const ProductsCompanion(currentStock: Value(6)))
  ),
  (
    'فاتورة معلقة من الهاتف رقم 9401',
    (w, p) async {
      await w.db.ensureM1PosHoldsSchema();
      await w.db.customStatement(
          'INSERT INTO m1_pos_holds (id, global_id, branch_id, owner_user_id, '
          'payload_json, status, created_at, expires_at, updated_at) VALUES '
          "(9401, 'gid-hold', ${w.branchId}, ${w.userId}, "
          "'${jsonEncode({
            'items': [
              {'productId': p, 'quantity': 1}
            ]
          })}', 'active', 1, 1, 1)");
    }
  ),
  (
    'مستند مندوب من السحابة رقم C-1',
    (w, p) async {
      await w.db.ensureCloudSyncSchema();
      await w.db.customStatement(
          'INSERT INTO cloud_sync_documents (id, global_id, kind, '
          'cloud_number, status, payload, created_at, updated_at) VALUES '
          "(9501, 'gid-cloud', 'sales_invoice', 'C-1', 'conflict', "
          "'${jsonEncode({
            'lines': [
              {'productGlobalId': (await w.row(p)).globalId, 'qty': 1}
            ]
          })}', 1, 1)");
    }
  ),
  (
    'مطالبة مورد رقم',
    (w, p) async {
      final db = w.db;
      await db.into(db.supplierClaims).insert(SupplierClaimsCompanion.insert(
          supplierId: w.partyId,
          claimDate: w.day,
          settlementKind: 'goods',
          linesJson: Value(jsonEncode([
            {'orderId': 1, 'productName': (await w.row(p)).name}
          ]))));
    }
  ),
  (
    'عملية لم تُرسل بعد إلى الجهاز الرئيسي',
    (w, p) => w.db.addToSyncOutbox(
          tableName: 'sales_exchanges',
          recordId: '1',
          operation: 'insert',
          payload: {
            'sale': {
              'items': [
                {'productId': p}
              ]
            }
          },
        )
  ),
];

void productDeletionTests(Future<AppDatabase> Function() open) {
  late AppDatabase db;
  late DeletionWorld w;

  setUp(() async {
    db = await open();
    w = await DeletionWorld.create(db);
  });

  test('every kind of use refuses the delete, names itself and writes nothing',
      () async {
    for (final (i, (text, seed)) in _blockers.indexed) {
      final id = await w.product();
      expect(await db.findProductUsages(id), isEmpty, reason: 'control $i');
      await seed(w, id);
      // Read before the delete starts, so its refusal is never left unhandled.
      final name = (await w.row(id)).name;

      await expectLater(
        db.deleteProduct(id),
        throwsA(isA<ProductInUseException>().having((e) => e.message, 'message',
            allOf(contains(name), contains(text)))),
        reason: '#$i $text',
      );
      final row = await w.row(id);
      expect((row.isActive, row.deletedAt), (true, null), reason: '#$i $text');
    }
  });

  test('every table that blocks has a case above', () async {
    final id = await w.product();
    for (final (_, seed) in _blockers) {
      await seed(w, id);
    }
    for (final table in {...kProductUsageTables, ...kProductUsageJsonTables}) {
      final n = await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle();
      expect(n.data['n'], greaterThan(0), reason: table);
    }
  });

  test('several documents: three numbers are shown, then «وغيرها»', () async {
    final id = await w.product();
    for (var i = 1; i <= 5; i++) {
      await w.quotation('QM-$i', id);
    }
    final usage = (await db.findProductUsages(id)).single;
    expect(usage.refs, hasLength(3));
    expect(usage.describe(), endsWith('وغيرها'));
  });

  test('ids that only look alike in a JSON body do not block', () async {
    final id = await w.product();
    await db.addToSyncOutbox(
      tableName: 'sales',
      recordId: '1',
      operation: 'insert',
      payload: {
        'customerId': id,
        'items': [
          {'productId': id * 10 + 1, 'quantity': id}
        ]
      },
    );
    await db.deleteProduct(id);
    expect((await w.row(id)).deletedAt, isNotNull);
  });

  test('a removed recipe or price-list line no longer blocks', () async {
    final id = await w.product();
    final list = await db
        .into(db.priceLists)
        .insert(PriceListsCompanion.insert(name: 'خاص', code: 'PL-R'));
    await db.into(db.priceListItems).insert(PriceListItemsCompanion.insert(
        priceListId: list, productId: id, price: 4, deletedAt: Value(w.day)));
    final bom = await w.recipe('BOM-R', id);
    await (db.update(db.billOfMaterials)..where((b) => b.id.equals(bom)))
        .write(BillOfMaterialsCompanion(deletedAt: Value(w.day)));
    // A component of a meal that was itself deleted, and a removed add-on.
    await w.comboComponent('وجبة محذوفة', id);
    await (db.update(db.products)..where((p) => p.name.equals('وجبة محذوفة')))
        .write(ProductsCompanion(deletedAt: Value(w.day)));
    await w.linkedModifier('إضافة محذوفة', id);
    await db.customStatement('UPDATE modifier_items SET deleted_at = 1 '
        'WHERE linked_product_id = $id');

    await db.deleteProduct(id);
    expect((await w.row(id)).deletedAt, isNotNull);
  });

  test('an unused item goes with its units, barcodes and prices, and its '
      'code and barcodes can be used again', () async {
    final id = await w.product(code: 'AGAIN', barcode: '6250000000011');
    await (db.update(db.products)..where((p) => p.id.equals(id)))
        .write(const ProductsCompanion(scalePluNumber: Value(4321)));
    await db.insertProductBarcode(id, 'ALT-DEL');
    await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
        productId: id, unitName: 'كرتون', barcode: const Value('BOX-DEL')));
    await db.into(db.warehousePrices).insert(WarehousePricesCompanion.insert(
        productId: id, warehouseId: w.warehouseId));
    // A zero balance is not a transaction.
    await db.into(db.inventoryBalances).insert(
        InventoryBalancesCompanion.insert(
            productId: id, warehouseId: w.warehouseId));

    await db.deleteProduct(id);

    final repo = DriftProductRepository(db);
    bool lists(Iterable<int> ids) => ids.contains(id);
    expect(lists((await repo.getProducts(limit: 5000)).map((p) => p.id)), isFalse);
    expect(lists((await repo.getAllProducts()).map((p) => p.id)), isFalse);
    expect(lists((await db.getAllProducts(limit: 5000)).map((p) => p.id)), isFalse);
    for (final code in ['6250000000011', 'ALT-DEL', 'BOX-DEL']) {
      expect(await db.getProductByBarcode(code), isNull, reason: code);
      expect(await db.getProductByUnitBarcode(code), isNull, reason: code);
      // The scan diagnostic still knows it: "inactive", never sold.
      expect((await db.getProductAnyStatusByBarcode(code))?.id, id,
          reason: code);
      expect(await db.barcodeExists(code), isFalse, reason: code);
    }
    expect(await db.getUnitByBarcode('BOX-DEL'), isNull);
    expect(await db.getProductByCode('AGAIN'), isNull);
    expect(await db.getProductByScalePlu(4321), isNull);
    expect(await db.productCodeExists('AGAIN'), isFalse);

    final again = await w.product(code: 'AGAIN', barcode: '6250000000011');
    expect((await db.getProductByCode('AGAIN'))!.id, again);
    expect((await db.getProductByBarcode('6250000000011'))!.id, again);

    // Deleting it once more changes nothing.
    final stamp = (await w.row(id)).deletedAt;
    await db.deleteProduct(id);
    expect((await w.row(id)).deletedAt, stamp);
  });

  group('host API', () {
    Future<(int, Map<String, dynamic>)> call(
      String method,
      String path,
      int userId, [
      Map<String, dynamic>? body,
    ]) async {
      final response = await ApiHandler(db).buildRouter().call(shelf.Request(
            method,
            Uri.parse('http://localhost$path'),
            context: {ApiUserCtx.userIdKey: userId},
            headers: {'content-type': 'application/json'},
            body: body == null ? null : jsonEncode(body),
          ));
      return (
        response.statusCode,
        jsonDecode(await response.readAsString()) as Map<String, dynamic>
      );
    }

    Future<int> userWith(List<String> codes) async {
      final role = await db.into(db.roles).insert(RolesCompanion.insert(
          name: 'role-${codes.join('-')}', isSystemRole: const Value(false)));
      for (final code in codes) {
        final permission = await (db.select(db.permissions)
              ..where((p) => p.code.equals(code))
              ..limit(1))
            .getSingle();
        await db.addPermissionToRole(role, permission.id);
      }
      return db.into(db.users).insert(UsersCompanion.insert(
          username: 'u-$role',
          passwordHash: 'x',
          displayName: 'u-$role',
          roleId: Value(role)));
    }

    test('403 without products_delete, 409 with the reason, 200 when unused',
        () async {
      final editor = await userWith([PermissionCodes.productsEdit]);
      final deleter = await userWith([PermissionCodes.productsDelete]);
      final free = await w.product();
      final used = await w.product();
      await w.quotation('Q-API', used);

      expect((await call('DELETE', '/api/products/$free', editor)).$1, 403);
      expect((await w.row(free)).deletedAt, isNull);

      final (status, body) =
          await call('DELETE', '/api/products/$used', deleter);
      expect(status, 409);
      expect(body['code'], ProductInUseException.code);
      expect(body['error'], contains('عرض سعر رقم Q-API'));
      expect((await w.row(used)).deletedAt, isNull);

      expect((await call('DELETE', '/api/products/$free', deleter)).$1, 200);
      expect((await w.row(free)).deletedAt, isNotNull);
      expect((await call('DELETE', '/api/products/$free', deleter)).$1, 200,
          reason: 'a repeated request is not an error');
    });

    test('a late edit is refused; the code and barcode create a new item',
        () async {
      final user = await userWith(
          [PermissionCodes.productsEdit, PermissionCodes.productsAdd]);
      final id = await w.product(code: 'API-AGAIN', barcode: 'API-BC');
      await db.deleteProduct(id);

      final (status, body) = await call(
          'PUT', '/api/products/$id', user, {'name': 'عاد', 'isActive': true});
      expect((status, body['code']), (409, 'PRODUCT_DELETED'));
      expect((await w.row(id)).isActive, isFalse);

      final (created, answer) = await call('POST', '/api/products', user, {
        'globalId': 'gid-api-again',
        'code': 'API-AGAIN',
        'barcode': 'API-BC',
        'name': 'صنف جديد',
      });
      expect(created, 200, reason: '$answer');
      expect(answer['serverId'], isNot(id));
    });
  });
}
