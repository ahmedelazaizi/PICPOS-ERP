// PO-1: a device's write names a document by its global id, not by the number
// the row has on the device. Every case plants the dangerous shape: the
// device's document carries, locally, the number ANOTHER document has on the
// main. Real HTTP (fleet harness); the main is SQLite, or [mainDb].
import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/drift_quotations_repository.dart';
import 'package:picpos_erp/presentation/screens/widgets/sales_invoices/quotation_save_lines.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/id_namespace_service.dart';
import 'package:picpos_erp/services/network_service.dart';

import 'fleet_harness.dart';

void po1DocumentIdentity({AppDatabase? Function()? mainDb}) {
  setUpAll(() => HttpOverrides.global = null);

  late Fleet fleet;
  late AppDatabase main;
  late AppDatabase device;
  late int productId, supplierId, whId, userId;

  setUp(() async {
    fleet = await Fleet.startMain(mainDb: mainDb?.call());
    await fleet.useMain();
    main = fleet.main.db;
    device = fleet.accountant.db;
    await Fleet.grantPermissions(main, 'محاسب', [
      'purchases_edit', 'purchases_delete', 'purchases_return_create',
      'purchases_return_edit', 'sales_edit', 'sales_delete',
      'sales_orders_approve', 'quotes_manage', 'pos_expense_delete',
      'commercial_papers_manage',
    ]);
    whId = (await main.select(main.warehouses).get()).first.id;
    userId = fleet.userIds['accountant']!;
    supplierId = await main.into(main.parties).insert(PartiesCompanion.insert(
        name: 'Identity party', isSupplier: const Value(true)));
    productId = await main.insertProduct(ProductsCompanion.insert(
        code: 'ID-RICE', name: 'Rice', salePrice: const Value(60),
        costPrice: const Value(40)));
    expect((await fleet.installClient(fleet.accountant, 'accountant', kAcctPw)).ok,
        isTrue, reason: '${fleet.accountant.report}');
    await fleet.login(fleet.accountant, 'accountant', kAcctPw);
  });
  tearDown(() => fleet.dispose());

  /// Runs [body] as the main itself: no interceptor, server mode.
  Future<T> onMain<T>(Future<T> Function() body) async {
    final interceptor = SyncInterceptor.instance;
    final user = SyncInterceptor.currentUserId;
    final mode = NetworkService.instance.mode;
    SyncInterceptor.instance = null;
    SyncInterceptor.currentUserId = null;
    NetworkService.instance.debugSetModeForTests(NetworkMode.server);
    try {
      return await body();
    } finally {
      SyncInterceptor.instance = interceptor;
      SyncInterceptor.currentUserId = user;
      NetworkService.instance.debugSetModeForTests(mode);
    }
  }

  /// Copies a row of the main into the device under the number [localId].
  Future<void> plant<T extends Table, D>(
      TableInfo<T, D> table, Insertable<D> row) async {
    await device.customStatement('PRAGMA foreign_keys = OFF');
    await device.into(table).insert(row, mode: InsertMode.insertOrReplace);
    await device.customStatement('PRAGMA foreign_keys = ON');
  }

  Future<PurchaseOrderData> po(int id) async =>
      (await main.getPurchaseOrderById(id))!;

  Future<int> newPo() => main.createPurchaseOrder(
        supplierId: supplierId,
        warehouseId: whId,
        orderDate: DateTime(2026, 9, 1),
        items: [
          PurchaseOrderItemsCompanion.insert(
              orderId: 0, productId: productId, quantity: 2, unitCost: 40, total: 80),
        ],
      );

  /// (another order of the main, the device's order); the device holds only
  /// its own, under [localId] (default: the OTHER order's number).
  Future<(int, int)> twoOrders({int? localId}) => onMain(() async {
        final other = await newPo();
        final mine = await newPo();
        await plant(device.purchaseOrders,
            (await po(mine)).toCompanion(true).copyWith(id: Value(localId ?? other)));
        return (other, mine);
      });

  Future<List<SyncOutboxItem>> outbox() => device.select(device.syncOutbox).get();

  Matcher notFound() => throwsA(isA<ServerRejectedException>()
      .having((e) => e.statusCode, 'statusCode', 404)
      .having((e) => e.message, 'message', contains('غير موجود')));

  group('purchase order', () {
    test('status reaches the device\'s order, not the one wearing its number',
        () async {
      final (other, mine) = await twoOrders();
      await device.updatePurchaseOrderStatus(other, 'sent');
      await fleet.settle();
      expect((await po(other)).status, 'draft', reason: 'another order was changed');
      expect((await po(mine)).status, 'sent');
    });

    test('delete removes the device\'s order only', () async {
      final (other, mine) = await twoOrders();
      await device.deletePurchaseOrder(other);
      await fleet.settle();
      expect(await main.getPurchaseOrderById(other), isNotNull,
          reason: 'another order was deleted');
      expect(await main.getPurchaseOrderItems(other), hasLength(1));
      expect(await main.getPurchaseOrderById(mine), isNull);
    });

    test('an order born offline (its own number range) is updated on the main',
        () async {
      const local = IdNamespaceService.clientIdFloor + 7;
      final (_, mine) = await twoOrders(localId: local);
      await device.updatePurchaseOrderStatus(local, 'sent');
      await fleet.settle();
      expect((await po(mine)).status, 'sent');
    });

    test('an order the main does not have: refused, said, nothing changed',
        () async {
      final (other, mine) = await twoOrders();
      await (device.update(device.purchaseOrders)
            ..where((o) => o.id.equals(other)))
          .write(const PurchaseOrdersCompanion(globalId: Value('gid-nowhere')));
      await expectLater(device.updatePurchaseOrderStatus(other, 'sent'), notFound());
      await expectLater(device.deletePurchaseOrder(other), notFound());
      expect((await device.getPurchaseOrderById(other))!.status, 'draft');
      expect(await outbox(), isEmpty);
      expect((await po(other)).status, 'draft');
      expect((await po(mine)).status, 'draft');
    });

    // [legacy]: the row as a version before this one queued it, number only.
    Future<void> replay({required int? localId, required bool legacy}) async {
      final (other, mine) = await twoOrders(localId: localId);
      await fleet.mainDown();
      await device.updatePurchaseOrderStatus(localId ?? other, 'sent');
      final queued = (await outbox()).single;
      if (legacy) {
        await (device.update(device.syncOutbox)
              ..where((o) => o.id.equals(queued.id)))
            .write(SyncOutboxCompanion(
                payload: Value(jsonEncode({'id': localId, 'status': 'sent'}))));
      } else {
        expect(jsonDecode(queued.payload),
            containsPair('globalId', (await po(mine)).globalId));
      }
      await fleet.mainUp();
      await fleet.login(fleet.accountant, 'accountant', kAcctPw);
      await fleet.startWorker(fleet.accountant);
      await fleet.drain(fleet.accountant);
      await fleet.settle();
      expect((await po(other)).status, 'draft', reason: 'another order was changed');
      expect((await po(mine)).status, 'sent');
    }

    test('queued offline: the drain names the device\'s order',
        () => replay(localId: null, legacy: false));

    test('queued offline by an older version: the drain adds the global id',
        () => replay(localId: IdNamespaceService.clientIdFloor + 7, legacy: true));

    test('a device not updated yet sends the number: a number of the main still '
        'works, a number of its own range or nobody\'s is 404', () async {
      final known = await onMain(newPo);
      final peer = await fleet.peer(fleet.accountant);
      expect((await peer.login('accountant', kAcctPw)).status, 200);
      Future<int> del(int id) async => (await peer.transport(
              'DELETE', '/api/purchase-orders/$id', peer.headers(), null))
          .status;
      final ok = await peer
          .put('/api/purchase-orders/$known/status', {'status': 'sent'});
      expect(ok.status, 200, reason: '$ok');
      expect((await po(known)).status, 'sent');
      for (final id in [IdNamespaceService.clientIdFloor + known, known + 500]) {
        final r = await peer
            .put('/api/purchase-orders/$id/status', {'status': 'cancelled'});
        expect(r.status, 404, reason: '$id: $r');
        expect(await del(id), 404, reason: '$id');
      }
      expect((await po(known)).status, 'sent');
    });
  });

  test('sales order: approve and delete reach the device\'s order only', () async {
    Future<int> newSo() => main.createSalesOrder(
          warehouseId: whId,
          orderDate: DateTime(2026, 9, 1),
          items: [
            SalesOrderItemsCompanion.insert(
                orderId: 0, productId: productId, quantity: 1, unitPrice: 60, total: 60),
          ],
        );
    Future<(int, int)> two() => onMain(() async {
          final other = await newSo();
          final mine = await newSo();
          await plant(
              device.salesOrders,
              (await main.getSalesOrderById(mine))!
                  .toCompanion(true)
                  .copyWith(id: Value(other)));
          return (other, mine);
        });

    final (a, mineA) = await two();
    await device.updateSalesOrderStatus(a, 'confirmed');
    await fleet.settle();
    expect((await main.getSalesOrderById(a))!.status, 'draft');
    expect((await main.getSalesOrderById(mineA))!.status, 'confirmed');

    final (b, mineB) = await two();
    await device.deleteSalesOrder(b);
    await fleet.settle();
    expect(await main.getSalesOrderById(b), isNotNull);
    expect(await main.getSalesOrderById(mineB), isNull);
  });

  group('quotation', () {
    Future<int> newQuote(String number) => main.insertQuotation(
        QuotationsCompanion.insert(
            quotationNumber: number,
            warehouseId: whId,
            userId: userId,
            quotationDate: DateTime(2026, 9, 1),
            subtotal: const Value(60),
            total: const Value(60),
            notes: Value(number)),
        [
          QuotationItemsCompanion.insert(
              quotationId: 0, productId: productId, quantity: 1, unitPrice: 60, total: 60),
        ]);
    Future<(int, int)> two(String tag) => onMain(() async {
          final other = await newQuote('$tag-other');
          final mine = await newQuote('$tag-mine');
          await plant(
              device.quotations,
              (await main.getQuotationById(mine))!
                  .toCompanion(true)
                  .copyWith(id: Value(other)));
          return (other, mine);
        });
    Future<QuotationData> quote(int id) async => (await main.getQuotationById(id))!;

    test('approve, edit and delete reach the device\'s quotation only', () async {
      final (a, mineA) = await two('A');
      await device.updateQuotationStatus(a, 'approved');
      await fleet.settle();
      expect((await quote(a)).status, 'draft');
      expect((await quote(mineA)).status, 'approved');

      final (b, mineB) = await two('B');
      // Saved as the edit form saves it, from the device's own settings (the
      // shop's 16%, included in the price).
      final lines = await quotationSaveLines(
          device,
          [
            {
              'productId': productId, 'productName': 'Rice', 'quantity': 1.0,
              'unitPrice': 60.0, 'taxRate': 0.0, 'taxEnabled': true,
            },
          ],
          discount: 0);
      await DriftQuotationsRepository(device).updateFullQuotation(
          id: b, items: lines.items, lineTotals: lines.lineTotals,
          customerId: null, userId: userId, subtotal: 51.724, discount: 0,
          tax: 8.276, total: 60, notes: 'edited', status: 'draft');
      await fleet.settle();
      expect((await quote(b)).notes, 'B-other', reason: 'another quotation was rewritten');
      expect((await quote(mineB)).notes, 'edited');
      final edited = (await main.getQuotationItems(mineB)).single;
      expect(edited.taxRate, 16);
      expect(edited.taxAmount, closeTo(8.276, 0.005));
      expect(edited.total, closeTo(60, 0.005));

      final (c, mineC) = await two('C');
      await device.deleteQuotationAndItems(c);
      await fleet.settle();
      expect(await main.getQuotationById(c), isNotNull);
      expect(await main.getQuotationById(mineC), isNull);
    });

    test('converted: linked to the device\'s invoice, and waits for one that is '
        'not on the main yet', () async {
      Future<int> invoice(AppDatabase db, String gid, {int? id}) =>
          db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
              id: id == null ? const Value.absent() : Value(id),
              invoiceNumber: 'INV-$gid',
              warehouseId: whId,
              userId: userId,
              total: const Value(60),
              invoiceDate: DateTime(2026, 9, 1),
              globalId: Value(gid)));
      final (a, mine) = await two('V');
      final (foreign, own) = await onMain(() async =>
          (await invoice(main, 'gid-foreign'), await invoice(main, 'gid-own')));
      await device.customStatement('PRAGMA foreign_keys = OFF');
      await invoice(device, 'gid-own', id: foreign);

      await device.updateQuotationStatus(a, 'converted', convertedInvoiceId: foreign);
      await fleet.settle();
      expect((await quote(mine)).convertedToInvoiceId, own,
          reason: 'linked to another customer\'s invoice');

      final (b, mineB) = await two('W');
      await device.customStatement('PRAGMA foreign_keys = OFF');
      final unsent = await invoice(device, 'gid-unsent');
      await device.updateQuotationStatus(b, 'converted', convertedInvoiceId: unsent);
      expect((await quote(mineB)).status, 'draft');
      expect((await outbox()).map((o) => o.targetTable), contains('quotations'),
          reason: 'kept for the next cycle, not dropped');
    });
  });

  test('expense voucher: the delete reaches the device\'s voucher only', () async {
    final (other, mine) = await onMain(() async {
      // The setup makes no cash safe for the branch: give the accountant his
      // own drawer, as the main's manager does.
      final safeId = await main.createUserCashDrawer(
          userId: userId,
          actorUserId: fleet.userIds['admin'],
          branchId: fleet.branch1);
      await main.openShift(userId, 0, branchId: fleet.branch1);
      Future<int> expense(double amount) => main.createPaymentVoucher(
          amount: amount, category: 'expense', safeId: safeId, userId: userId);
      final other = await expense(7);
      final mine = await expense(3);
      final row = await (main.select(main.safeTransactions)
            ..where((t) => t.id.equals(mine)))
          .getSingle();
      await plant(device.safeTransactions,
          row.toCompanion(true).copyWith(id: Value(other)));
      return (other, mine);
    });
    await ClientWriteInterceptor.deleteExpense(other, reason: 'typed twice');
    await fleet.settle();
    final rows = {
      for (final t in await main.select(main.safeTransactions).get()) t.id: t,
    };
    expect(rows[other]!.deletedAt, isNull, reason: 'another expense was cancelled');
    expect(rows[mine]!.deletedAt, isNotNull);
  });

  test('cheque: a renewal reaches the device\'s cheque only', () async {
    final (other, mine) = await onMain(() async {
      Future<int> cheque(String number) => main.createCommercialPaper(
          paperNumber: number,
          type: 'cheque',
          direction: 'received',
          partyId: supplierId,
          amount: 50,
          issueDate: DateTime(2026, 9, 1),
          dueDate: DateTime(2026, 10, 1));
      final other = await cheque('CH-1');
      final mine = await cheque('CH-2');
      await plant(
          device.commercialPapers,
          (await main.getCommercialPaper(mine))!
              .toCompanion(true)
              .copyWith(id: Value(other)));
      return (other, mine);
    });
    await ClientWriteInterceptor.renewCommercialPaper(
        other, DateTime(2027, 1, 15), changedBy: userId);
    await fleet.settle();
    expect((await main.getCommercialPaper(other))!.dueDate, DateTime(2026, 10, 1),
        reason: 'another cheque was renewed');
    expect((await main.getCommercialPaper(mine))!.dueDate, DateTime(2027, 1, 15));
  });

  test('purchase and sales invoices: an unknown global id is 404, never the '
      'invoice wearing the device\'s number', () async {
    final (purchase, sale) = await onMain(() async => (
          await main.createPurchaseInvoice(
              supplierId: supplierId,
              warehouseId: whId,
              paid: 0,
              paymentMethod: 'credit',
              items: [
                PurchaseInvoiceItemsCompanion.insert(
                    invoiceId: 0, productId: productId, quantity: 1, unitCost: 40, total: 40),
              ]),
          await main.into(main.salesInvoices).insert(SalesInvoicesCompanion.insert(
              invoiceNumber: 'S-1',
              warehouseId: whId,
              userId: userId,
              total: const Value(60),
              invoiceDate: DateTime(2026, 9, 1))),
        ));
    final peer = await fleet.peer(fleet.accountant);
    expect((await peer.login('accountant', kAcctPw)).status, 200);
    final line = {'productId': productId, 'returnQuantity': 1, 'unitCost': 40};
    final named = {
      'purchaseId': purchase,
      'purchaseGlobalId': 'gid-nowhere',
      'salesId': sale,
      'salesGlobalId': 'gid-nowhere',
      'amount': 10,
      'items': [line],
    };
    for (final path in [
      '/api/purchases/void', '/api/purchases/payment', '/api/purchases/return',
      '/api/purchases/return/edit', '/api/sales/void', '/api/sales/payment',
    ]) {
      final r = await peer.post(path, {...named, 'globalId': 'op-$path'});
      expect(r.status, 404, reason: '$path $r');
    }
    final p = await (main.select(main.purchaseInvoices)
          ..where((i) => i.id.equals(purchase)))
        .getSingle();
    expect(p.isDeleted, isFalse);
    expect(p.paid, 0);
    final s = await (main.select(main.salesInvoices)..where((i) => i.id.equals(sale)))
        .getSingle();
    expect(s.isDeleted, isFalse);
    expect(s.paid, 0);
  });
}
