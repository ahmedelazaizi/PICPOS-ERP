// LAN-1 from the device's side: a real main over HTTP, devices installed by the
// production setup, the production interceptor, outbox worker and delta pull.
@Timeout(Duration(minutes: 6))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/voucher_allocation_reply.dart';
import 'package:shelf/shelf.dart' show Response;

import '../helpers/fleet_harness.dart';

const _tables = [
  'accounts',
  'parties',
  'users',
  'sales_invoices',
  'purchase_invoices',
  'payments',
  'journal_entries',
  'safe_transactions',
  'payment_allocations',
];

/// An invoice made on the device: its row there and its shared identity.
typedef _Invoice = ({int localId, String gid});

void main() {
  Fleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);

  late Fleet fleet;
  late int seq;
  late String partyGid;

  /// How many of the next sales the main answers with a passing error.
  late int brokenSales;
  late bool refuseSale;

  AppDatabase main() => fleet.main.db;

  setUp(() async {
    seq = 0;
    VoucherAllocationReply.lateNotice.value = null;
    brokenSales = 0;
    refuseSale = false;
    fleet = await Fleet.startMain(
        extraShim: (inner) => (req) async {
              if (refuseSale &&
                  req.method == 'POST' &&
                  req.url.path == 'api/sales') {
                refuseSale = false;
                return Response(422, body: '{"error":"refused","code":"refused"}');
              }
              if (req.method == 'POST' &&
                  req.url.path == 'api/sales' &&
                  brokenSales > 0) {
                brokenSales--;
                return Response(500, body: '{"error":"database is busy"}');
              }
              return inner(req);
            });
    const codes = [
      PermissionCodes.treasuryReceiptsCreate,
      PermissionCodes.posExpense,
      PermissionCodes.treasuryPaymentsCreate,
      PermissionCodes.posPaymentCredit,
      PermissionCodes.salesCreate,
      PermissionCodes.purchasesCreate,
    ];
    await Fleet.grantPermissions(main(), 'كاشير', codes);
    await Fleet.grantPermissions(main(), 'مدير فروع (fleet)', codes);
    // The fleet's VAT is not the subject: its one sale line is exempt.
    await main().customStatement(
        'UPDATE products SET tax_exempt = 1 WHERE id = ${fleet.saleProductId}');
    final party = await main().insertParty(PartiesCompanion.insert(
        name: 'عميل الشبكة',
        isCustomer: const Value(true),
        globalId: const Value('lan1-device-party')));
    partyGid = (await main().getPartyById(party))!.globalId!;
    expect((await fleet.installClient(fleet.cashier, 'cashier', kCashPw)).ok,
        isTrue,
        reason: '${fleet.cashier.report}');
    expect(
        (await fleet.installMirror(fleet.mirror, 'manager', kManagerFleetPw))
            .ok,
        isTrue,
        reason: '${fleet.mirror.report}');
  });
  tearDown(() => fleet.dispose());

  Future<Party> partyOn(FleetDevice d) => (d.db.select(d.db.parties)
        ..where((p) => p.globalId.equals(partyGid)))
      .getSingle();

  /// A credit sale of [total] on [d]: its own row, then the POS submit (which
  /// waits in the outbox while the main is down).
  Future<_Invoice> sell(FleetDevice d, double total) async {
    await fleet.use(d);
    final n = ++seq;
    final id = 1000000000 + n;
    final party = await partyOn(d);
    await d.db.into(d.db.salesInvoices).insert(SalesInvoicesCompanion.insert(
        id: Value(id),
        invoiceNumber: 'DEV-$n',
        customerId: Value(party.id),
        warehouseId: (await d.db.select(d.db.warehouses).get()).first.id,
        userId: SyncInterceptor.currentUserId!,
        invoiceDate: DateTime.now(),
        subtotal: Value(total),
        total: Value(total),
        paid: const Value(0),
        status: const Value('pending'),
        globalId: Value('lan1-dev-$n')));
    await ClientWriteInterceptor.submitSale({
      'customerId': party.id,
      'customerGlobalId': partyGid,
      'invoiceNumber': 'DEV-$n',
      'globalId': 'lan1-dev-$n',
      'subtotal': total,
      'total': total,
      'paid': 0,
      'paymentMethod': 'credit',
      'warehouseId': (await d.db.select(d.db.warehouses).get()).first.id,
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
    return (localId: id, gid: 'lan1-dev-$n');
  }

  Future<({int? serverId, bool queued, VoucherAllocationReply? allocation})?>
      receive(FleetDevice d, String gid, double amount,
              List<(_Invoice, double)> on, {bool dialog = false}) async {
    await fleet.use(d);
    return ClientVoucherInterceptor.submit(
      isReceipt: true,
      transfer: false,
      dialog: dialog,
      globalId: gid,
      amount: amount,
      category: 'customer_payment',
      description: 'lan1',
      partyId: (await partyOn(d)).id,
      safeId: (await d.db.getDefaultSafeByType('cash'))!.id,
      method: 'cash',
      allocations: [
        for (final (i, value) in on)
          (invoiceType: 'sales', invoiceId: i.localId, amount: value),
      ],
    );
  }

  Future<double> openOnMain(_Invoice i) async {
    final row = await (main().select(main().salesInvoices)
          ..where((s) => s.globalId.equals(i.gid)))
        .getSingle();
    return main().getInvoiceOpenRemaining(row.id, supplier: false);
  }

  Future<double> openOn(FleetDevice d, _Invoice i) =>
      d.db.getInvoiceOpenRemaining(i.localId, supplier: false);

  Future<double> balance(AppDatabase db) async => (await (db.select(db.parties)
            ..where((p) => p.globalId.equals(partyGid)))
          .getSingle())
      .balance;

  Future<void> settle(FleetDevice d) async {
    await fleet.settle();
    await fleet.deltaPull(d, _tables);
  }

  /// The main stops answering; the operator signs in offline, as he would
  /// (the outbox opens its session with that sign-in once the main is back).
  Future<void> goOffline(FleetDevice d) async {
    await fleet.mainDown();
    await fleet.login(d, 'cashier', kCashPw);
  }

  Future<List<SyncOutboxItem>> waiting(FleetDevice d) =>
      d.db.getPendingSyncItems(limit: 50);

  for (final mirror in [false, true]) {
    test('${mirror ? 'mirror' : 'client'}: the main settles the invoice the '
        'device made, both entry points', () async {
      final d = mirror ? fleet.mirror : fleet.cashier;
      expect(
          await fleet.login(d, mirror ? 'manager' : 'cashier',
              mirror ? kManagerFleetPw : kCashPw),
          isNotNull);
      final i = await sell(d, 1000);
      expect(
          (await receive(d, 'lan1-r-1', 400, [(i, 400)]))!.allocation!.applied,
          400);
      final over =
          await receive(d, 'lan1-r-2', 700, [(i, 600)], dialog: true);
      expect(over!.allocation!.complete, isTrue);
      expect(over.allocation!.onAccount, 100);
      await settle(d);
      expect((await openOnMain(i), await openOn(d, i)), (0, 0));
      expect((await balance(main()), await balance(d.db)), (-100, -100));
      expect(await waiting(d), isEmpty);
    });
  }

  test('two devices, one invoice: together they settle what it owes, no more',
      () async {
    // The host counts requests per address; here every device is 127.0.0.1.
    Future<void> signIn(FleetDevice d) async {
      ApiRateLimiter.reset();
      await fleet.login(d, d.isMirror ? 'manager' : 'cashier',
          d.isMirror ? kManagerFleetPw : kCashPw);
    }

    await signIn(fleet.cashier);
    final made = await sell(fleet.cashier, 1000);
    await settle(fleet.cashier);
    await signIn(fleet.mirror);
    await settle(fleet.mirror);
    final seen = await (fleet.mirror.db.select(fleet.mirror.db.salesInvoices)
          ..where((s) => s.globalId.equals(made.gid)))
        .getSingle();
    final _Invoice onMirror = (localId: seen.id, gid: made.gid);
    expect(onMirror.localId, isNot(made.localId));
    expect(await openOn(fleet.mirror, onMirror), 1000);

    final first =
        await receive(fleet.mirror, 'lan1-two-a', 700, [(onMirror, 700)]);
    expect(first!.allocation!.applied, 700);
    await signIn(fleet.cashier);
    // What the cashier's screen offered before the mirror's voucher.
    final second = await receive(fleet.cashier, 'lan1-two-b', 700, [(made, 700)],
        dialog: true);
    final a = second!.allocation!;
    expect((a.requested, a.applied, a.onAccount), (700, 300, 400));

    final shares = await main().select(main().paymentAllocations).get();
    expect(shares.fold(0.0, (s, r) => s + r.allocatedAmount), 1000);
    expect((await openOnMain(made), await balance(main())), (0, -400));
    await settle(fleet.cashier);
    expect((await openOn(fleet.cashier, made), await balance(fleet.cashier.db)),
        (0, -400));
    await signIn(fleet.mirror);
    await settle(fleet.mirror);
    expect((await openOn(fleet.mirror, onMirror), await balance(fleet.mirror.db)),
        (0, -400));
  });

  test('a purchase made on the device is settled by its payment voucher',
      () async {
    await fleet.login(fleet.cashier, 'cashier', kCashPw);
    final d = fleet.cashier;
    await fleet.use(d);
    const supplierId = 1000000001;
    await d.db.insertParty(PartiesCompanion.insert(
        id: const Value(supplierId),
        name: 'مورد الجهاز',
        isCustomer: const Value(false),
        isSupplier: const Value(true),
        globalId: const Value('lan1-dev-supplier')));
    final warehouse = (await d.db.select(d.db.warehouses).get()).first.id;
    await d.db.into(d.db.purchaseInvoices).insert(
        PurchaseInvoicesCompanion.insert(
            id: const Value(1000000001),
            invoiceNumber: 'DEV-P',
            supplierId: supplierId,
            warehouseId: warehouse,
            invoiceDate: DateTime.now(),
            subtotal: const Value(500),
            total: const Value(500),
            globalId: const Value('lan1-dev-purchase')));
    await ClientWriteInterceptor.submitPurchase(
      supplierId: supplierId,
      warehouseId: warehouse,
      paid: 0,
      paymentMethod: 'credit',
      globalId: 'lan1-dev-purchase',
      branchId: fleet.branch1,
      items: [
        {
          'productId': fleet.saleProductId,
          'productGlobalId': fleet.saleProductGid,
          'quantity': 5.0,
          'unitCost': 100.0,
          'total': 500.0,
        }
      ],
    );
    final sent = await ClientVoucherInterceptor.submit(
      isReceipt: false,
      transfer: false,
      dialog: true,
      globalId: 'lan1-pay-1',
      amount: 200,
      category: 'supplier_payment',
      partyId: supplierId,
      safeId: (await d.db.getDefaultSafeByType('cash'))!.id,
      method: 'cash',
      allocations: [
        (invoiceType: 'purchase', invoiceId: 1000000001, amount: 200.0)
      ],
    );
    expect(sent!.allocation!.applied, 200);
    await settle(d);
    expect(
        await d.db.getInvoiceOpenRemaining(1000000001, supplier: true), 300);
    final linked = await d.db.select(d.db.paymentAllocations).getSingle();
    expect(linked.invoiceId, 1000000001,
        reason: 'the device finds the settlement of its own invoice');
  });

  test('offline: the invoice and its voucher arrive in order, once', () async {
    await fleet.login(fleet.cashier, 'cashier', kCashPw);
    final d = fleet.cashier;
    await goOffline(d);
    final i = await sell(d, 300);
    final sent = await receive(d, 'lan1-off-1', 200, [(i, 200)], dialog: true);
    expect((sent!.queued, sent.allocation), (true, null));
    expect(await d.db.select(d.db.payments).get(), isEmpty,
        reason: 'the device allocates nothing itself');

    await fleet.mainUp();
    await fleet.startWorker(d);
    await fleet.drain(d);
    await settle(d);
    expect((await openOnMain(i), await openOn(d, i)), (100, 100));
    expect(VoucherAllocationReply.lateNotice.value, isNull);

    // The answer was lost and the worker sends the same row again.
    await d.db.customStatement(
        "UPDATE sync_outbox SET status = 'pending' WHERE table_name = 'vouchers'");
    await fleet.drain(d);
    await settle(d);
    expect((await openOnMain(i), await balance(main())), (100, 100));
    expect(await main().select(main().payments).get(), hasLength(1));
    expect(await main().select(main().paymentAllocations).get(), hasLength(1));
  });

  test('an invoice still waiting in the outbox: its voucher waits behind it',
      () async {
    await fleet.login(fleet.cashier, 'cashier', kCashPw);
    final d = fleet.cashier;
    await goOffline(d);
    final i = await sell(d, 300);
    await fleet.mainUp();
    final sent = await receive(d, 'lan1-behind', 300, [(i, 300)]);
    expect(sent!.queued, isTrue);
    expect([for (final w in await waiting(d)) w.targetTable],
        ['sales', 'vouchers']);
    await fleet.startWorker(d);
    await fleet.drain(d);
    expect(await openOnMain(i), 0);
  });

  for (final givesUp in [false, true]) {
    test('the sale ${givesUp ? 'is refused' : 'fails once'}: '
        'its voucher does not overtake it', () async {
      final d = fleet.cashier;
      await fleet.login(d, 'cashier', kCashPw);
      await goOffline(d);
      final i = await sell(d, 1000);
      await receive(d, 'lan2-after-$givesUp', 1000, [(i, 1000)]);
      await fleet.mainUp();
      // Signed in: nothing but the sale itself stops the voucher.
      await ServerProxy.instance.ensureSession();
      refuseSale = givesUp;
      if (!givesUp) brokenSales = 3; // One send is three tries of ServerProxy.
      await fleet.startWorker(d);
      if (givesUp) {
        // The sale is now for the operator to look at; its money waits with it.
        for (var n = 0; n < 300 && await d.db.getDeadLetterCount() == 0; n++) {
          await OfflineSyncWorker.instance.drainOutbox(force: true);
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(await d.db.getDeadLetterCount(), 1);
        final held = (await waiting(d)).single;
        expect((held.targetTable, held.attempts), ('vouchers', 0));
        expect(held.lastError, contains('ينتظر'));
        expect(await main().select(main().payments).get(), isEmpty);
        await d.db.retryAllDeadLetterItems();
      }
      await fleet.drain(d);
      await settle(d);
      expect((await openOnMain(i), await balance(main())), (0, 0));
      expect((await openOn(d, i), await balance(d.db)), (0, 0));
      expect(await waiting(d), isEmpty);
    });
  }

  test('settled elsewhere while the device was offline: the money is kept, '
      'and the operator is told', () async {
    await fleet.login(fleet.cashier, 'cashier', kCashPw);
    final d = fleet.cashier;
    final i = await sell(d, 1000);
    await settle(d);
    await goOffline(d);
    await receive(d, 'lan1-late', 1000, [(i, 1000)]);

    // Meanwhile the main itself collects 900: not through this device.
    final device = SyncInterceptor.instance;
    SyncInterceptor.instance = null;
    final row = await (main().select(main().salesInvoices)
          ..where((s) => s.globalId.equals(i.gid)))
        .getSingle();
    // The main's own collection names no safe, so it needs a default one. A
    // full gate once found none here; print the safes if that happens again.
    expect(await main().getDefaultSafe(), isNotNull,
        reason: '${await main().select(main().safes).get()}');
    await main().addSalesPayment(
        invoiceId: row.id, amount: 900, userId: fleet.userIds['accountant']!);
    SyncInterceptor.instance = device;
    await fleet.mainUp();
    await fleet.startWorker(d);
    await fleet.drain(d);
    await settle(d);
    expect((await openOnMain(i), await openOn(d, i)), (0, 0));
    expect((await balance(main()), await balance(d.db)), (-900, -900));
    expect(await waiting(d), isEmpty);
    expect(VoucherAllocationReply.lateNotice.value,
        allOf(contains('100.000'), contains('900.000'), contains(row.invoiceNumber)));
    final voucher = await (d.db.select(d.db.safeTransactions)
          ..where((t) => t.globalId.equals('lan1-late')))
        .getSingle();
    expect(voucher.description, contains('900.000'),
        reason: 'the pulled voucher says what stayed on account');
  });

  test('refused by the main: nothing is written or queued', () async {
    final d = fleet.cashier;
    await fleet.login(d, 'cashier', kCashPw);
    final i = await sell(d, 100);
    await settle(d);
    final role = (await main().getAllRoles()).firstWhere((r) => r.name == 'كاشير');
    final held = await main().getPermissionsForRole(role.id);
    await main().setRolePermissions(role.id, [
      for (final p in held)
        if (!const [
          PermissionCodes.treasuryReceiptsCreate,
          PermissionCodes.posCustomerReceipt
        ].contains(p.code))
          p.id
    ]);
    for (final dialog in [false, true]) {
      await expectLater(
          receive(d, 'lan1-denied-$dialog', 100, [(i, 100)], dialog: dialog),
          throwsA(isA<ServerRejectedException>()));
    }
    expect(await waiting(d), isEmpty);
    expect(await openOnMain(i), 100);
  });

  test('a mirror without a connection queues nothing', () async {
    final d = fleet.mirror;
    await fleet.login(d, 'manager', kManagerFleetPw);
    final i = await sell(d, 100);
    await settle(d);
    await fleet.mainDown();
    await expectLater(receive(d, 'lan1-mirror-off', 100, [(i, 100)]),
        throwsA(isA<Exception>()));
    expect(await waiting(d), isEmpty);
    await fleet.mainUp();
    expect(await openOnMain(i), 100);
  });

  test('an older main ignores the list: the device says so', () {
    final reply = VoucherAllocationReply.read(
        jsonDecode('{"success":true,"serverId":7}') as Map<String, dynamic>,
        400)!;
    expect((reply.applied, reply.onAccount, reply.hostTooOld), (0, 400, true));
    expect(reply.notice, isNotNull);
  });
}
