// BLK-1: what the main refuses never reads "synced" on the device (NET-07,
// NET-08), and a shift is not closed before its cash sales reached the main
// (NET-06). A real main over HTTP, the production interceptor and worker.
@Timeout(Duration(minutes: 6))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/sale_server_verdict.dart';
import 'package:picpos_erp/data/repositories/sync_repository_impl.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:shelf/shelf.dart' show Response;

import '../helpers/fleet_harness.dart';
import '../helpers/shift_drawer_fixture.dart';

Matcher _says(List<String> parts) => throwsA(predicate(
    (e) => parts.every('$e'.contains), 'an error that says $parts'));

void main() {
  Fleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);

  late Fleet fleet;
  late FleetDevice d;
  late int goods;
  late String goodsGid;
  late int store;
  late int second;
  late int seq;

  /// POST paths the main answers with this 409 body instead of serving.
  late Map<String, Map<String, dynamic>> refuses;

  /// The same, for a main that takes longer than the till waits (3 seconds).
  late Map<String, Map<String, dynamic>> refusesLate;

  AppDatabase main() => fleet.main.db;

  setUp(() async {
    seq = 0;
    refuses = {};
    refusesLate = {};
    fleet = await Fleet.startMain(
        outerShim: (inner) => (req) async {
              final body = refusesLate[req.url.path];
              if (req.method != 'POST' || body == null) return inner(req);
              await Future<void>.delayed(const Duration(milliseconds: 3600));
              return Response(409,
                  body: jsonEncode(body),
                  headers: {'content-type': 'application/json'});
            },
        extraShim: (inner) => (req) async {
              final body = refuses[req.url.path];
              if (req.method == 'POST' && body != null) {
                return Response(409,
                    body: jsonEncode(body),
                    headers: {'content-type': 'application/json'});
              }
              return inner(req);
            });
    await Fleet.grantPermissions(main(), 'كاشير', const [
      PermissionCodes.inventoryTransfer,
      PermissionCodes.posShiftOpen,
      PermissionCodes.posShiftClose,
      PermissionCodes.salesCreate,
    ]);
    await main().setSetting('enable_negative_sales', 'false');
    goods = await main().insertProduct(ProductsCompanion.insert(
        code: 'BLK1',
        name: 'صنف ج',
        salePrice: const Value(2.320),
        costPrice: const Value(1)));
    await main().customStatement(
        'UPDATE products SET tax_exempt = 1 WHERE id = $goods');
    goodsGid = (await main().getProductById(goods))!.globalId!;
    store = (await main().select(main().warehouses).get())
        .firstWhere((w) => w.branchId == fleet.branch1)
        .id;
    second = await main().insertWarehouse(WarehousesCompanion.insert(
        name: 'مستودع ثانٍ', branchId: Value(fleet.branch1)));
    await main()
        .setUserWarehouseAccess(fleet.userIds['cashier']!, [store, second]);
    d = fleet.cashier;
    expect((await fleet.installClient(d, 'cashier', kCashPw)).ok, isTrue,
        reason: '${d.report}');
    await fleet.login(d, 'cashier', kCashPw);
  });
  tearDown(() => fleet.dispose());

  /// Goods received on the main itself, as its own process would write them.
  Future<void> stock(double quantity) async {
    final (interceptor, mode) =
        (SyncInterceptor.instance, NetworkService.instance.mode);
    SyncInterceptor.instance = null;
    NetworkService.instance.debugSetModeForTests(NetworkMode.server);
    try {
      await main().adjustStock(
          productId: goods,
          warehouseId: store,
          quantity: quantity,
          type: 'opening_stock',
          unitCost: 1);
    } finally {
      SyncInterceptor.instance = interceptor;
      NetworkService.instance.debugSetModeForTests(mode);
    }
  }

  Future<List<double>> onMain() async => [
        for (final b in await (main().select(main().inventoryBalances)
              ..where((b) => b.productId.equals(goods)))
            .get())
          if (b.quantity != 0) b.quantity,
      ];

  Future<void> goOffline() async {
    await fleet.mainDown();
    await fleet.login(d, 'cashier', kCashPw);
  }

  Future<void> goOnline() async {
    await fleet.mainUp();
    await ServerProxy.instance.ensureSession();
  }

  Future<void> drain() async {
    await fleet.startWorker(d);
    await fleet.drain(d).timeout(const Duration(seconds: 40));
  }

  /// Without the shift the device opened online: the main has it, and its row
  /// stays only to be sent again after a restore (`sent_ledger.dart`).
  Future<List<SyncOutboxItem>> rows(String table) async => [
        for (final o in await d.db.getAllSyncItems())
          if (o.targetTable == table &&
              !(o.operation == 'open' && o.status == 'synced'))
            o,
      ];

  /// A cash sale of [quantity] goods at 2.320, as the POS submits it.
  Future<int?> sell(double quantity, {String method = 'cash'}) {
    final n = ++seq;
    final total = quantity * 2.320;
    return ClientWriteInterceptor.submitSale({
      'invoiceNumber': 'DEV-$n',
      'globalId': 'blk1-sale-$n',
      'subtotal': total,
      'total': total,
      'paid': total,
      'paymentMethod': method,
      'cashAmount': method == 'cash' ? total : 0.0,
      'bankAmount': method == 'cash' ? 0.0 : total,
      'warehouseId': store,
      'branchId': fleet.branch1,
      'userId': SyncInterceptor.currentUserId,
      'items': [
        {
          'productId': goods,
          'productGlobalId': goodsGid,
          'quantity': quantity,
          'unitPrice': 2.320,
          'total': total,
        }
      ],
    });
  }

  Future<int> openShift(double opening) async {
    final gid = 'blk1-shift-${++seq}';
    final user = SyncInterceptor.currentUserId!;
    await giveTill(main(), user);
    await giveTill(d.db, user);
    final local = await d.db
        .openShift(user, opening, branchId: fleet.branch1, globalId: gid);
    await ClientWriteInterceptor.openShift(user, opening,
        localShiftId: local, branchId: fleet.branch1, globalId: gid);
    return local;
  }

  Future<void> closeOnMain(double counted) => ClientWriteInterceptor.closeShift(
      userId: SyncInterceptor.currentUserId!, actualCash: counted);

  Future<Shift> shiftOnMain() async =>
      (await main().select(main().shifts).get()).last;

  group('م-4', () {
    test('NET-07: a transfer above what the main holds is refused in sight, and '
        'the stock stays', () async {
      await stock(3);
      await goOffline();
      await ClientWriteInterceptor.submitStockTransfer(
          fromWarehouseId: store, // synced rows keep the main's ids
          toWarehouseId: second,
          globalId: 'blk1-transfer',
          userId: SyncInterceptor.currentUserId,
          items: [
            {'productId': goods, 'productGlobalId': goodsGid, 'quantity': 5.0}
          ]);
      await goOnline();
      await drain();

      final row = (await rows('stock_transfers')).single;
      expect(row.status, 'dead_letter', reason: '${row.lastError}');
      expect(row.lastError, contains('insufficient_stock'));
      expect(await onMain(), [3.0]);

      final shown = await SyncRepositoryImpl(d.db).watchPendingItems().first;
      expect(shown.map((o) => o.id), contains(row.id));

      await stock(2);
      await d.db.retryAllDeadLetterItems();
      await drain();
      expect((await rows('stock_transfers')).single.status, 'synced');
      expect(await onMain(), [5.0], reason: 'all five moved, once');
    });

    test('NET-08: a refused close of a shift with a negative expected stays in '
        'sight, and the shift stays open on the main', () async {
      await openShift(10);
      final safe = (await main().getDefaultSafeByType('cash'))!;
      await main().into(main().safeTransactions).insert(
          SafeTransactionsCompanion.insert(
              voucherNumber: 'BLK1-PAID',
              safeId: safe.id,
              transactionType: 'payment',
              category: 'expense',
              amount: 15,
              balanceAfter: 0,
              userId: Value(fleet.userIds['cashier'])));
      await goOffline();
      await closeOnMain(0);
      await goOnline();
      await drain();

      final row = (await rows('shifts')).single;
      expect(row.status, 'dead_letter', reason: '${row.lastError}');
      expect(row.lastError, contains(kShiftExpectedNegativeCode));
      expect((await shiftOnMain()).status, 'open');
    });

    test('a refusal nobody listed is a refusal: any table, any reason',
        () async {
      refuses['api/inventory/bond'] = {
        'error': 'period_closed',
        'message': 'الفترة مقفلة'
      };
      refuses['api/parties'] = {'error': 'party_blocked'};
      await d.db.addToSyncOutbox(
          tableName: 'inventory_bonds',
          recordId: 'b',
          operation: 'insert',
          payload: {'globalId': 'b', 'type': 'in', 'items': <Object>[]});
      await d.db.addToSyncOutbox(
          tableName: 'parties',
          recordId: 'p',
          operation: 'insert',
          payload: {'globalId': 'p', 'name': 'طرف', 'isCustomer': true});
      await drain();
      expect((await rows('inventory_bonds')).single.status, 'dead_letter');
      expect((await rows('parties')).single.status, 'dead_letter',
          reason: 'a money table neither loops nor waits in silence');
    });

    test('"not here yet, try again" is neither synced nor refused', () async {
      refuses['api/inventory/bond'] = {
        'error': 'المستند لم يصل بعد',
        'retry': true
      };
      await d.db.addToSyncOutbox(
          tableName: 'inventory_bonds',
          recordId: 'b',
          operation: 'insert',
          payload: {'globalId': 'b', 'type': 'in', 'items': <Object>[]});
      await fleet.startWorker(d);
      await OfflineSyncWorker.instance.drainOutbox(force: true);
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final row = (await rows('inventory_bonds')).single;
      expect((row.status, row.attempts), ('pending', 0));
      expect(row.lastError, contains('المستند لم يصل بعد'));
    });
  });

  group('م-5', () {
    /// NET-06: 90.000 reached the main; 6.960 was sold offline and refused.
    Future<int> ninetyAndARefusedSale() async {
      final shift = await openShift(90);
      await goOffline();
      await sell(3);
      await goOnline();
      await drain();
      expect((await rows('sales')).single.status, 'dead_letter');
      return shift;
    }

    test('NET-06: a refused cash sale stops the close and is listed; after it '
        'goes, the difference is 0', () async {
      await ninetyAndARefusedSale();
      await expectLater(
          closeOnMain(96.960),
          _says([
            'بيع نقدي 6.960',
            'DEV-2',
            'رفضه الجهاز الرئيسي',
            'شاشة المزامنة',
          ]));
      expect((await shiftOnMain()).status, 'open');
      expect(await rows('shifts'), isEmpty, reason: 'nothing queued either');

      await stock(10);
      await d.db.retryAllDeadLetterItems();
      await drain();
      await closeOnMain(96.960);
      final closed = await shiftOnMain();
      expect(closed.status, 'closed');
      expect(closed.variance, closeTo(0, 0.0005));
    });

    test('deleting the refused sale is the other way out', () async {
      await ninetyAndARefusedSale();
      await SyncRepositoryImpl(d.db).deleteItem((await rows('sales')).single.id);
      await closeOnMain(90);
      expect((await shiftOnMain()).variance, 0);
    });

    test('a refused card sale does not stop it: no cash in the drawer',
        () async {
      await openShift(90);
      await goOffline();
      await sell(3, method: 'card');
      await goOnline();
      await drain();
      expect((await rows('sales')).single.status, 'dead_letter');
      await closeOnMain(90);
      expect((await shiftOnMain()).variance, 0);
    });

    test('a cash sale still on its way: the close goes after it', () async {
      await stock(10);
      await openShift(90);
      await goOffline();
      await sell(3);
      await closeOnMain(96.960);
      await goOnline();
      await drain();
      final closed = await shiftOnMain();
      expect(closed.status, 'closed');
      expect(closed.variance, closeTo(0, 0.0005));
    });

    test('...and if the main then refuses it, the close waits too, and says '
        'why', () async {
      await openShift(90);
      await goOffline();
      await sell(3);
      await closeOnMain(96.960);
      await goOnline();
      await fleet.startWorker(d);
      for (var i = 0; i < 40; i++) {
        await OfflineSyncWorker.instance.drainOutbox(force: true);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect((await rows('sales')).single.status, 'dead_letter');
      final close = (await rows('shifts')).single;
      expect(close.status, 'pending');
      expect(close.lastError, contains('ينتظر'));
      expect((await shiftOnMain()).status, 'open');

      await stock(10);
      await d.db.retryAllDeadLetterItems();
      await drain();
      expect((await shiftOnMain()).variance, closeTo(0, 0.0005));
    });
  });

  group('a refusal later than the till waits', () {
    const said = 'الفترة المحاسبية مقفلة';
    const refusal = {'error': 'period_closed', 'message': said};

    /// The row of [table], once the main's late answer has come.
    Future<SyncOutboxItem> refused(String table) async {
      for (var i = 0; i < 50 && (await rows(table)).isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(await rows(table), hasLength(1),
          reason: 'saved on the device, refused by the main, and shown nowhere');
      return (await rows(table)).single;
    }

    test('the sale shows in the sync screen with its reason, stops the close, '
        'and is sent once when the reason is gone', () async {
      await stock(10);
      await openShift(90);
      refusesLate['api/sales'] = refusal;
      expect(await submitSaleAwaitingVerdict(() => sell(3), invoice: 'DEV-2'),
          isNull,
          reason: 'the till did not wait: the sale is saved on the device');

      final row = await refused('sales');
      expect((row.status, row.operation), ('dead_letter', 'insert'));
      expect(outboxReasonText(row.lastError!), said);
      final shown = await SyncRepositoryImpl(d.db).watchPendingItems().first;
      expect(shown.map((o) => o.id), contains(row.id));
      expect(OfflineSyncWorker.instance.lastDeadLetterEvent.value?.table,
          'sales');
      await expectLater(closeOnMain(96.960),
          _says(['بيع نقدي 6.960', 'رفضه الجهاز الرئيسي', said]));

      refusesLate.clear();
      await d.db.retryAllDeadLetterItems();
      await drain();
      expect((await rows('sales')).single.status, 'synced');
      expect(
          (await main().select(main().salesInvoices).get())
              .where((s) => s.globalId == 'blk1-sale-2'),
          hasLength(1));
      await closeOnMain(96.960);
      expect((await shiftOnMain()).variance, closeTo(0, 0.0005));
    });

    test('so does a collection: its amount is already marked paid here',
        () async {
      refusesLate['api/sales/payment'] = refusal;
      await ClientWriteInterceptor.dispatchWrite(
          () => ClientWriteInterceptor.submitSalesPayment(
              salesId: 1,
              salesGlobalId: 'blk1-sale',
              amount: 5,
              globalId: 'blk1-collection'),
          tag: 'T',
          surfaceRejection: true);
      final row = await refused('sales');
      expect((row.status, row.operation), ('dead_letter', 'payment'));
      expect(outboxReasonText(row.lastError!), said);
    });

    // BUGS-1 (م-7): both are already saved on the device.
    test('so does a return: the invoice is already marked returned here',
        () async {
      refusesLate['api/sales/return'] = refusal;
      await ClientWriteInterceptor.dispatchWrite(
          () => ClientWriteInterceptor.submitSalesReturn(
              {'globalId': 'blk1-return', 'paid': 2.320, 'items': <Object>[]}),
          tag: 'T',
          surfaceRejection: true);
      final row = await refused('sales_returns');
      expect((row.status, row.operation), ('dead_letter', 'insert'));
      expect(outboxReasonText(row.lastError!), said);
    });

    test('an exchange refused at once or late is never lost: the screen that '
        'made it has gone on', () async {
      for (final (n, paths) in [refuses, refusesLate].indexed) {
        paths['api/sales/exchange'] = refusal;
        await ClientWriteInterceptor.dispatchWrite(
            () => ClientWriteInterceptor.submitExchange({
                  'globalId': 'blk1-exchange-$n',
                  'returnLegs': <Object>[],
                  'sale': {'paid': 2.320, 'paymentMethod': 'cash'},
                }),
            tag: 'T',
            alreadySaved: true);
        for (var i = 0; i < 60; i++) {
          if ((await rows('sales_exchanges')).length > n) break;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        final all = await rows('sales_exchanges');
        expect(all, hasLength(n + 1));
        expect(all.map((r) => r.status).toSet(), {'dead_letter'});
        expect(outboxReasonText(all.last.lastError!), said);
        paths.clear();
      }
    });

    test('a refusal the till did wait for is told to the cashier and leaves '
        'no row', () async {
      refuses['api/sales'] = refusal;
      expect(await submitSaleAwaitingVerdict(() => sell(3), invoice: 'DEV-1'),
          said);
      expect(await rows('sales'), isEmpty);
    });
  });
}
