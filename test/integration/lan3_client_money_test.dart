// LAN-3 from the device's side: which row holds a voucher back, what a shift
// close does with money that has not reached the main, and the two receipts that
// have no outbox. A real main over HTTP, the production interceptor and worker.
@Timeout(Duration(minutes: 6))
library;

import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/sync_repository_impl.dart';
import 'package:picpos_erp/services/cheque_receipt_service.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:shelf/shelf.dart' show Response;

import '../helpers/fleet_harness.dart';
import '../helpers/shift_drawer_fixture.dart';

const _tables = [
  'accounts',
  'parties',
  'sales_invoices',
  'purchase_invoices',
  'payments',
  'safe_transactions',
  'payment_allocations',
];

typedef _Invoice = ({int localId, String gid});

Matcher _says(List<String> parts) => throwsA(predicate(
    (e) => parts.every('$e'.contains), 'an error that says $parts'));

void main() {
  Fleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);

  late Fleet fleet;
  late FleetDevice d;
  late int seq;
  late String partyGid;

  /// How many of the next requests to a path the main answers with 500.
  /// One send is three tries of ServerProxy.
  late Map<String, int> broken;

  /// Paths whose next POST the main refuses: a 5xx never kills a row.
  late Set<String> refused;

  AppDatabase main() => fleet.main.db;

  setUp(() async {
    seq = 0;
    broken = {};
    refused = {};
    fleet = await Fleet.startMain(
        extraShim: (inner) => (req) async {
              if (req.method == 'POST' && refused.remove(req.url.path)) {
                return Response(422, body: '{"error":"refused","code":"refused"}');
              }
              final left = broken[req.url.path] ?? 0;
              if (req.method == 'POST' && left > 0) {
                broken[req.url.path] = left - 1;
                return Response(500, body: '{"error":"database is busy"}');
              }
              return inner(req);
            });
    await Fleet.grantPermissions(main(), 'كاشير', const [
      PermissionCodes.treasuryReceiptsCreate,
      PermissionCodes.treasuryPaymentsCreate,
      PermissionCodes.posCustomerReceipt,
      PermissionCodes.posExpense,
      PermissionCodes.posPaymentCredit,
      PermissionCodes.posShiftOpen,
      PermissionCodes.posShiftClose,
      PermissionCodes.salesCreate,
      PermissionCodes.purchasesCreate,
      PermissionCodes.commercialPapersManage,
    ]);
    await main().customStatement(
        'UPDATE products SET tax_exempt = 1 WHERE id = ${fleet.saleProductId}');
    final party = await main().insertParty(PartiesCompanion.insert(
        name: 'عميل الشبكة',
        isCustomer: const Value(true),
        globalId: const Value('lan3-party')));
    partyGid = (await main().getPartyById(party))!.globalId!;
    d = fleet.cashier;
    expect((await fleet.installClient(d, 'cashier', kCashPw)).ok, isTrue,
        reason: '${d.report}');
    await fleet.login(d, 'cashier', kCashPw);
  });
  tearDown(() => fleet.dispose());

  Future<Party> party() => (d.db.select(d.db.parties)
        ..where((p) => p.globalId.equals(partyGid)))
      .getSingle();
  Future<int> warehouse() async =>
      (await d.db.select(d.db.warehouses).get()).first.id;
  Future<int> drawer() async => (await d.db.getDefaultSafeByType('cash'))!.id;

  /// A credit sale of [total]: the device's own row, then the POS submit.
  Future<_Invoice> sell(double total) async {
    final n = ++seq;
    final id = 1000000000 + n;
    final customer = await party();
    await d.db.into(d.db.salesInvoices).insert(SalesInvoicesCompanion.insert(
        id: Value(id),
        invoiceNumber: 'DEV-$n',
        customerId: Value(customer.id),
        warehouseId: await warehouse(),
        userId: SyncInterceptor.currentUserId!,
        invoiceDate: DateTime.now(),
        subtotal: Value(total),
        total: Value(total),
        paid: const Value(0),
        status: const Value('pending'),
        globalId: Value('lan3-sale-$n')));
    await ClientWriteInterceptor.submitSale({
      'customerId': customer.id,
      'customerGlobalId': partyGid,
      'invoiceNumber': 'DEV-$n',
      'globalId': 'lan3-sale-$n',
      'subtotal': total,
      'total': total,
      'paid': 0,
      'paymentMethod': 'credit',
      'warehouseId': await warehouse(),
      'branchId': fleet.branch1,
      'userId': SyncInterceptor.currentUserId,
      'items': [
        {
          'productId': fleet.saleProductId,
          'productGlobalId': fleet.saleProductGid,
          'quantity': total,
          'unitPrice': 1.0,
          'total': total,
        }
      ],
    });
    return (localId: id, gid: 'lan3-sale-$n');
  }

  Future<bool> receive(String gid, double amount, {_Invoice? on}) async =>
      (await ClientVoucherInterceptor.submit(
        isReceipt: true,
        transfer: false,
        globalId: gid,
        amount: amount,
        category: 'customer_payment',
        partyId: (await party()).id,
        safeId: await drawer(),
        userId: SyncInterceptor.currentUserId,
        method: 'cash',
        allocations: [
          if (on != null)
            (invoiceType: 'sales', invoiceId: on.localId, amount: amount),
        ],
      ))!
          .queued;

  Future<List<SyncOutboxItem>> outbox() async => [
        for (final o in await d.db.getAllSyncItems())
          if (o.status != 'synced') o,
      ];

  Future<double> openOnMain(_Invoice i) async {
    final row = await (main().select(main().salesInvoices)
          ..where((s) => s.globalId.equals(i.gid)))
        .getSingle();
    return main().getInvoiceOpenRemaining(row.id, supplier: false);
  }

  Future<double> owedOnMain() async => (await (main().select(main().parties)
            ..where((p) => p.globalId.equals(partyGid)))
          .getSingle())
      .balance;

  Future<void> settle() async {
    await fleet.settle();
    await fleet.deltaPull(d, _tables);
  }

  Future<void> goOffline() async {
    await fleet.mainDown();
    await fleet.login(d, 'cashier', kCashPw);
  }

  Future<void> goOnline() async {
    await fleet.mainUp();
    await ServerProxy.instance.ensureSession();
  }

  /// The worker runs until a row of [table] is out of its tries or refused.
  Future<void> drainUntilRefused(String table) async {
    await fleet.startWorker(d);
    for (var n = 0; n < 200; n++) {
      if ((await outbox())
          .any((o) => o.targetTable == table && o.status == 'dead_letter')) {
        return;
      }
      await OfflineSyncWorker.instance.drainOutbox(force: true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    fail('no $table row was refused: ${await outbox()}');
  }

  /// Opens a shift on both sides, as the POS does.
  Future<int> openShift(double opening) async {
    final gid = 'lan3-shift-${++seq}';
    final user = SyncInterceptor.currentUserId!;
    await giveTill(main(), user);
    await giveTill(d.db, user);
    final local = await d.db.openShift(user, opening,
        branchId: fleet.branch1, globalId: gid);
    await ClientWriteInterceptor.openShift(user, opening,
        localShiftId: local, branchId: fleet.branch1, globalId: gid);
    return local;
  }

  /// What the closing screen sends; the local close follows it.
  Future<void> closeOnMain(double counted) => ClientWriteInterceptor.closeShift(
      userId: SyncInterceptor.currentUserId!, actualCash: counted);

  Future<Shift> shiftOnMain() async =>
      (await main().select(main().shifts).get()).last;

  Future<Iterable<SafeTransactionData>> variances() async =>
      (await main().select(main().safeTransactions).get())
          .where((t) => t.category == 'shift_variance');

  /// A sale the main never took, and the cash received for it.
  Future<_Invoice> rejectedSaleAndItsCash(double amount) async {
    await goOffline();
    final i = await sell(amount);
    expect(await receive('lan3-held', amount, on: i), isTrue);
    await goOnline();
    refused.add('api/sales');
    await drainUntilRefused('sales');
    return i;
  }

  for (final action in ['payment', 'void']) {
    test('a refused $action of an invoice the main has: its voucher goes',
        () async {
      final i = await sell(1000);
      await settle();
      await goOffline();
      if (action == 'payment') {
        await ClientWriteInterceptor.submitSalesPayment(
            salesId: i.localId,
            salesGlobalId: i.gid,
            amount: 400,
            globalId: 'lan3-collection',
            userId: SyncInterceptor.currentUserId);
      } else {
        await ClientWriteInterceptor.submitVoidSalesInvoice(
            salesId: i.localId,
            salesGlobalId: i.gid,
            globalId: 'lan3-void',
            userId: SyncInterceptor.currentUserId);
      }
      await goOnline();
      // The cashier may not do this: the main answers 403.
      await drainUntilRefused('sales');
      expect((await outbox()).single.operation, action);

      expect(await receive('lan3-after-$action', 600, on: i), isFalse,
          reason: 'sent, not queued');
      expect((await openOnMain(i), await owedOnMain()), (400, 400));
    });
  }

  test('an exchange names two sales: only the one it creates is waited for',
      () async {
    await d.db.addToSyncOutbox(
        tableName: 'sales_exchanges',
        recordId: 'x',
        operation: 'insert',
        payload: {
          'globalId': 'exchange',
          'originalInvoiceGlobalId': 'original',
          'sale': {'globalId': 'made-by-it'},
        });
    Future<bool> waits(String gid) => ClientAllocationWire.awaitsInvoice(d.db, [
          {'invoiceGlobalId': gid}
        ]);
    expect((await waits('original'), await waits('made-by-it')), (false, true));
  });

  test('a receipt held behind its refused sale stops the close, and is '
      'counted once when it goes', () async {
    final first = await openShift(100);
    final i = await rejectedSaleAndItsCash(1000);

    await expectLater(
        closeOnMain(1100),
        _says([
          'سند قبض 1000.000',
          'عميل الشبكة',
          'ينتظر وصول فاتورته إلى الجهاز الرئيسي',
        ]));
    expect((await shiftOnMain()).status, 'open');
    expect([for (final o in await outbox()) o.targetTable],
        ['sales', 'vouchers']);

    await d.db.retryAllDeadLetterItems();
    await fleet.drain(d);
    await settle();
    await closeOnMain(1100);
    await d.db.closeShiftWithAudit(first, 1100);
    final closed = await shiftOnMain();
    expect((closed.status, closed.expectedCash, closed.variance),
        ('closed', 1100, 0));
    expect((await openOnMain(i), await owedOnMain()), (0, 0));

    // The next day the same money is not looked for again.
    await openShift(50);
    await closeOnMain(50);
    expect((await shiftOnMain()).variance, 0);
    expect(await variances(), isEmpty);
  });

  test('a payment held behind its purchase stops the close too, offline',
      () async {
    const supplier = 1000000001;
    await d.db.insertParty(PartiesCompanion.insert(
        id: const Value(supplier),
        name: 'مورد الجهاز',
        isCustomer: const Value(false),
        isSupplier: const Value(true),
        globalId: const Value('lan3-supplier')));
    await d.db.into(d.db.purchaseInvoices).insert(
        PurchaseInvoicesCompanion.insert(
            id: const Value(1000000001),
            invoiceNumber: 'DEV-P',
            supplierId: supplier,
            warehouseId: await warehouse(),
            invoiceDate: DateTime.now(),
            subtotal: const Value(500),
            total: const Value(500),
            globalId: const Value('lan3-purchase')));
    await main().adjustSafeBalance(
        (await main().getDefaultSafeByType('cash'))!.id, 500);
    await openShift(500);
    await goOffline();
    await ClientWriteInterceptor.submitPurchase(
      supplierId: supplier,
      warehouseId: await warehouse(),
      paid: 0,
      paymentMethod: 'credit',
      globalId: 'lan3-purchase',
      branchId: fleet.branch1,
      items: [
        {
          'productId': fleet.saleProductId,
          'productGlobalId': fleet.saleProductGid,
          'quantity': 5.0,
          'unitCost': 100.0,
          'taxRate': 0.0,
          'taxAmount': 0.0,
          'total': 500.0,
        }
      ],
    );
    await ClientVoucherInterceptor.submit(
      isReceipt: false,
      transfer: false,
      globalId: 'lan3-paid',
      amount: 200,
      category: 'supplier_payment',
      partyId: supplier,
      safeId: await drawer(),
      userId: SyncInterceptor.currentUserId,
      method: 'cash',
      allocations: [
        (invoiceType: 'purchase', invoiceId: 1000000001, amount: 200.0)
      ],
    );
    await expectLater(
        closeOnMain(300), _says(['سند صرف 200.000', 'مورد الجهاز']));

    await goOnline();
    await fleet.startWorker(d);
    await fleet.drain(d);
    await closeOnMain(300);
    final closed = await shiftOnMain();
    expect((closed.expectedCash, closed.variance), (300, 0));
  });

  test('a voucher only waiting for its turn: the close goes after it, even '
      'when the voucher needs a second try', () async {
    await openShift(100);
    await goOffline();
    expect(await receive('lan3-plain', 250), isTrue);
    await goOnline();
    await closeOnMain(350);
    expect([for (final o in await outbox()) o.targetTable],
        ['vouchers', 'shifts']);
    broken['api/vouchers/receipt'] = 3;
    await fleet.startWorker(d);
    await fleet.drain(d);
    final closed = await shiftOnMain();
    expect((closed.status, closed.expectedCash, closed.variance),
        ('closed', 350, 0));
    expect(await variances(), isEmpty);
  });

  test('a voucher of a bank account does not stop the close', () async {
    await openShift(100);
    await rejectedSaleAndItsCash(1000);
    final bank = (await d.db.getDefaultSafeByType('bank'))!.id;
    final row = (await outbox()).singleWhere((o) => o.targetTable == 'vouchers');
    await (d.db.update(d.db.syncOutbox)..where((o) => o.id.equals(row.id)))
        .write(SyncOutboxCompanion(
            payload: Value(row.payload
                .replaceFirst('"safeId":${await drawer()}', '"safeId":$bank'))));
    await closeOnMain(100);
    expect((await shiftOnMain()).variance, 0);
  });

  test('a voucher the main refused: it stops the close until its row is '
      'deleted, and its cached receipt goes with it', () async {
    await openShift(100);
    await goOffline();
    await receive('lan3-refused', 500);
    // Meanwhile the cashier lost the right to take money.
    final role =
        (await main().getAllRoles()).firstWhere((r) => r.name == 'كاشير');
    await main().setRolePermissions(role.id, [
      for (final p in await main().getPermissionsForRole(role.id))
        if (p.code != PermissionCodes.treasuryReceiptsCreate) p.id,
    ]);
    await goOnline();
    await drainUntilRefused('vouchers');
    await expectLater(closeOnMain(600), _says(['رفضه الجهاز الرئيسي']));

    Future<int> cached() async =>
        (await d.db.select(d.db.safeTransactions).get())
            .where((t) => t.globalId == 'lan3-refused')
            .length;
    expect(await cached(), 1);
    await SyncRepositoryImpl(d.db).deleteItem((await outbox()).single.id);
    expect((await cached(), (await outbox()).length), (0, 0));
    await closeOnMain(100);
    expect((await shiftOnMain()).variance, 0);
  });

  test('deleting the row of a voucher the main has keeps the voucher',
      () async {
    await receive('lan3-there', 70);
    await settle();
    final id = await d.db.addToSyncOutbox(
        tableName: 'vouchers',
        recordId: 'lan3-there',
        operation: 'insert',
        payload: {'globalId': 'lan3-there'});
    await SyncRepositoryImpl(d.db).deleteItem(id);
    expect(
        (await d.db.select(d.db.safeTransactions).get())
            .where((t) => t.globalId == 'lan3-there'),
        hasLength(1));
  });

  test('a cheque receipt and a quick-sale receipt do not overtake the sale',
      () async {
    await openShift(0);
    await goOffline();
    final cheque = await sell(1000);
    final quick = await sell(300);
    await goOnline();

    Future<void> byCheque() async => ClientChequeReceiptInterceptor.submit(
          ChequeReceiptRequest(
            globalId: 'lan3-cheque',
            safeId: await drawer(),
            category: 'customer_payment',
            partyId: (await party()).id,
            userId: SyncInterceptor.currentUserId,
            lines: [
              ChequeReceiptLine(
                number: 'LAN3-1',
                amount: 1000,
                issueDate: DateTime.now(),
                dueDate: DateTime.now().add(const Duration(days: 30)),
                partyId: (await party()).id,
                globalId: 'lan3-paper',
              ),
            ],
            allocations: [
              (invoiceType: 'sales', invoiceId: cheque.localId, amount: 1000.0)
            ],
          ),
        );
    Future<void> byQuickSale() async => ClientPosReceiptInterceptor.submit(
          amount: 300,
          partyId: (await party()).id,
          safeId: await drawer(),
          userId: SyncInterceptor.currentUserId!,
          description: 'lan3',
          globalId: 'lan3-quick',
          allocations: [
            (invoiceType: 'sales', invoiceId: quick.localId, amount: 300.0)
          ],
          method: 'cash',
        );

    const early = ['لم تصل إلى الجهاز الرئيسي بعد'];
    await expectLater(byCheque(), _says(early));
    await expectLater(byQuickSale(), _says(early));
    expect(await main().select(main().commercialPapers).get(), isEmpty);
    expect(await main().select(main().payments).get(), isEmpty);
    expect([for (final o in await outbox()) o.targetTable], ['sales', 'sales']);

    await fleet.startWorker(d);
    await fleet.drain(d);
    await byCheque();
    await byQuickSale();
    expect((await openOnMain(cheque), await openOnMain(quick)), (0, 0));
    expect(await owedOnMain(), 0);
  });
}
