// Paying a table: the five defects that lose money or lock a table, each on a
// main with SQLite and with PostgreSQL. The tag that opens a test's name is the
// defect's (`build/verify.ps1` turns each fix off and expects its tag to fail):
//   M2  the main's own invoice and its payment are one transaction
//   M1  a table invoice never answers for another table's
//   H3  a refused table sale is never «synced» on an old device
//   H2  a payment left behind is resolved, by its device or by a person
//   M3  a split does not lock the table while the guest is paying
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 12))
library;

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/split_plan.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/server_rejected_exception.dart';
import 'package:picpos_erp/services/split_settlement_runner.dart';
import 'package:picpos_erp/services/table_checkout_coordinator.dart';
import 'package:picpos_erp/services/table_kitchen_dispatch.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/held_table_payments.dart';
import 'package:picpos_erp/services/tables_net/table_replica_sync.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/fleet_harness.dart';
import '../support/fleet_harness.dart';
import '../support/table_fleet_money.dart';

/// The production services of one branch device; [start] makes it the running
/// one, with its copy of the tables up to date.
class _Device {
  _Device(this.t, this.device, this.user, this.password)
      : providers = ProviderContainer(
            overrides: [databaseProvider.overrideWithValue(device.db)]);
  final TableFleet t;
  final FleetDevice device;
  final String user;
  final String password;
  final ProviderContainer providers;

  AppDatabase get db => device.db;
  int get userId => t.fleet.userIds[user]!;
  TableSessionService get session =>
      providers.read(tableSessionServiceProvider);
  TableCheckoutCoordinator get checkout =>
      providers.read(tableCheckoutCoordinatorProvider);
  HeldTablePayments get held => providers.read(heldTablePaymentsProvider);

  Future<void> start() async {
    await fleetIdle(t);
    await t.fleet.use(device);
    if (!ServerProxy.instance.hasSessionToken(userId)) {
      await ServerProxy.instance
          .acquireSession(userId: userId, username: user, password: password);
    }
    SyncInterceptor.currentUserId = userId;
    await TableReplicaSync(db).refresh();
    await fleetIdle(t);
  }

  Future<int> orderOn(int table) async =>
      (await db.getActiveOrderForTable(t.seed.tableIds[table]))!.id;

  /// What the order screen does first when «collect» is pressed: it sends the
  /// cart it shows.
  Future<void> pressCollect(int order) async {
    await providers.read(tableKitchenDispatchProvider).syncOrderToCart(order, [
      for (final i in await db.getTableOrderItems(order))
        KitchenCartLine(
            productId: i.productId,
            productName: 'dish',
            quantity: i.quantity,
            unitPrice: i.unitPrice,
            taxRate: i.taxRate),
    ]);
    await fleetIdle(t);
  }

  Future<int?> sell(int order) async {
    await fleetIdle(t);
    final total = await session.effectiveTotal(order);
    final result = await providers
        .read(salesRepositoryProvider)
        .completeSalesTransaction(SaleRequest(
          items: [
            for (final i in await db.getTableOrderItems(order))
              CartItemEntity(
                productId: i.productId,
                productName: 'dish',
                productCode: 'dish',
                quantity: i.quantity,
                unitPrice: i.unitPrice,
              ),
          ],
          warehouseId: (await db.select(db.warehouses).get()).first.id,
          branchId: t.fleet.branch1,
          userId: userId,
          paymentMethod: 'cash',
          paidAmount: total,
          cashAmount: total,
          cashOutsideDrawer: true, // no shift is opened in this fleet
          taxEnabled: false,
          saleType: kTableSaleType,
          globalId: UuidV7.generate(),
          tablePaymentGids: session.takeHeldPaymentGids(kTableSaleType),
        ));
    await fleetIdle(t);
    return result.invoiceId;
  }

  Future<TableSettleOutcome> settle(int order) async {
    final outcome = await checkout.settleFull(
      orderId: order,
      amount: await session.effectiveTotal(order),
      userId: userId,
      userName: user,
      postInvoice: () => sell(order),
    );
    await fleetIdle(t);
    return outcome;
  }
}

/// An equal split as its dialog drives it, without its widgets.
class _SplitPort implements SplitSettlementPort {
  _SplitPort(this.device, this.order, this.whileChoosing);
  final _Device device;
  final int order;

  /// Runs while the payment sheet would be open.
  final Future<void> Function() whileChoosing;

  @override
  Future<SplitPlan> buildPlan() => device.checkout
      .buildSplitPlan(orderId: order, mode: SplitMode.equal, ways: 2);

  @override
  Future<List<SplitPart>> unsettledParts(SplitPlan plan) =>
      device.checkout.unsettledParts(orderId: order, plan: plan);

  @override
  Future<int?> settledInvoiceId() => device.checkout.settledInvoiceId(order);

  @override
  Future<int> reservePart(SplitPart part) =>
      device.checkout.reservePart(orderId: order, part: part);

  @override
  Future<List<int>> reserveParts(List<SplitPart> parts) async {
    final held =
        await device.checkout.reserveParts(orderId: order, parts: parts);
    await fleetIdle(device.t);
    return held;
  }

  @override
  Future<void> confirmPart(int reservationId, int invoiceId) async {
    await device.checkout
        .confirmPart(reservationId: reservationId, invoiceId: invoiceId);
    await fleetIdle(device.t);
  }

  @override
  Future<void> releaseReservations(List<int> reservationIds) =>
      device.checkout.releaseReservations(reservationIds);

  @override
  Future<double> fillCart(Map<int, double>? itemQuantities) =>
      device.session.effectiveTotal(order);

  @override
  Future<SplitCharge?> choosePayment(double chargeTotal) async {
    await whileChoosing();
    return () async => (await device.sell(order))!;
  }

  @override
  void onPartSettled(SplitPart part) {}
}

/// What the outbox worker of release 939b61a68 did with a refused row of
/// `sales` (`offline_sync_worker_drain.dart` there): any 409 it did not know was
/// «already on the main», and any other definitive answer went to the rejected.
String _oldWorkerVerdict(int status, String body) {
  final error = 'Exception: Server error ($status): $body';
  const onMain = [
    '409', 'Conflict', 'UNIQUE constraint', 'duplicate', 'already exists', //
  ];
  if (onMain.any(error.contains)) return 'synced';
  return isTerminalClientRejection(Exception('Server error ($status): $body'))
      ? 'rejected'
      : 'retried';
}

Matcher _refused(TableErrorCode code, [Matcher? message]) =>
    throwsA(isA<TableApiException>()
        .having((e) => e.code, 'code', code)
        .having((e) => e.message, 'message', message ?? isNotEmpty));

/// Runs [body] while [role] does not hold [code] on the main.
Future<void> _without(AppDatabase db, String role, String code,
    Future<void> Function() body) async {
  final row = (await db.getAllRoles()).firstWhere((r) => r.name == role);
  final held = await db.getPermissionsForRole(row.id);
  await db.setRolePermissions(
      row.id, [for (final p in held) if (p.code != code) p.id]);
  try {
    await body();
  } finally {
    await db.setRolePermissions(row.id, [for (final p in held) p.id]);
  }
}

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('table payments on ${engine.name}', () {
      late TableFleet t;
      late FleetMoney m;
      late _Device a;
      late _Device b;
      late Till wireA;
      late Till wireB;

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        m = await FleetMoney.seed(t);
        a = _Device(t, t.fleet.cashier, 'cashier', kCashPw);
        b = _Device(t, t.fleet.accountant, 'accountant', kAcctPw);
        wireA = m.till(t.branchA);
        wireB = m.till(t.branchB);
        debugKitchenTicketPrinter = (_) async {};
      });
      tearDownAll(() async {
        debugKitchenTicketPrinter = null;
        await fleetIdle(t);
        a.providers.dispose();
        b.providers.dispose();
        await t.dispose();
      });
      setUp(ApiRateLimiter.reset);
      // Whatever a test did, the books hold and no payment stays pending.
      tearDown(() async {
        await fleetIdle(t);
        expect(t.faults.armed, 0, reason: 'a fault never fired');
        final broken = await t.invariantViolations();
        await runAsMain(t);
        for (var i = 0; i < 6; i++) {
          await m.clear(i);
        }
        expect(broken, isEmpty);
      });

      Future<MainTill> onMain() async {
        await runAsMain(t);
        final main = MainTill(m);
        addTearDown(main.providers.dispose);
        return main;
      }

      Future<List<TableOrderPayment>> pending(int order) =>
          TableSessionService(t.host).pendingReservations(order);

      // ── M2 ────────────────────────────────────────────────────────────────

      test('M2 the power goes right after the main issued the invoice: its '
          'payment is already settled on it', () async {
        final main = await onMain();
        final id = (await m.order(await wireA.serve(0, {m.dish: 1}))).id;
        final before = await m.books();
        var settled = const <TableOrderPayment>[];
        var left = const <TableOrderPayment>[];

        final outcome = await main.collect(id, post: () async {
          final invoice = await main.sell(id);
          // What a restart would find here: nothing after the invoice has run.
          settled = await main.session.paymentsFor(id);
          left = await pending(id);
          return invoice;
        });

        expect(outcome.status, TableSettleStatus.success,
            reason: '${outcome.message} ${main.saleError}');
        expect(left, isEmpty);
        expect((settled.single.invoiceId, settled.single.amount),
            (outcome.invoiceId, 100.0));
        expect((await m.books()).since(before), Books.oneDish);
      });

      test('M2 the hold is gone when the main issues the invoice: neither is '
          'written, and the table is collected once', () async {
        final main = await onMain();
        final id = (await m.order(await wireA.serve(0, {m.dish: 1}))).id;
        final before = await m.books();

        final refused = await main.collect(id, post: () async {
          await TableSessionService(t.host).releaseReservation(
              reservationId: (await pending(id)).single.id, reason: 'other');
          return main.sell(id);
        });

        expect(refused.status, TableSettleStatus.aborted);
        expect(main.saleError,
            contains(TableErrorCode.paymentNotReserved.message));
        expect((await m.books()).since(before), Books.nothing);

        final paid = await main.collect(id);
        expect(paid.status, TableSettleStatus.success, reason: main.saleError);
        expect((await m.books()).since(before), Books.oneDish);
      });

      // ── M1 ────────────────────────────────────────────────────────────────

      test('M1 table 2 sends the id of table 1\'s identical invoice: refused, its '
          'payment stays, and it gets an invoice of its own', () async {
        await runAsMain(t);
        final first = await wireA.serve(0, {m.dish: 1});
        final second = await wireA.serve(1, {m.dish: 1});
        final before = await m.books();
        final p1 = newPaymentGid(), p2 = newPaymentGid();
        expect((await wireA.hold(first, {p1: 100})).status, 200);
        final sale1 = wireA.invoice({m.dish: 1}, [p1]);
        expect((await wireA.sell(sale1)).status, 200);
        expect((await wireA.hold(second, {p2: 100})).status, 200);

        final stolen = await wireA.sell(wireA.invoice({m.dish: 1}, [p2],
            globalId: sale1['globalId']! as String));

        expect((stolen.status, stolen.code),
            (409, TableErrorCode.paymentMismatch.wire),
            reason: '$stolen');
        expect((await wireA.payment(p2)).status, TablePaymentStatus.pending);
        expect((await m.books()).since(before), Books.oneDish);

        // A true resend still gets its own invoice back.
        final again = await wireA.sell(sale1);
        expect((again.status, again.json['duplicate']), (200, true),
            reason: '$again');

        final own = await wireA.sell(wireA.invoice({m.dish: 1}, [p2]));
        expect(own.status, 200, reason: '$own');
        final added = (await m.books()).since(before);
        expect((added['invoices'], added['sales'], added['settled']),
            (2, 200, 2));
      });

      // ── H3 ────────────────────────────────────────────────────────────────

      test('H3 a table sale an old device queued: refused with 422, which its '
          'worker shows among the rejected instead of marking it synced',
          () async {
        await runAsMain(t);
        final before = await m.books();

        final answer = await wireA.sell(wireA.invoice({m.plain(0): 1}, null));

        expect((answer.status, answer.code),
            (422, TableErrorCode.paymentRequired.wire),
            reason: '$answer');
        expect(answer.json['message'], TableErrorCode.paymentRequired.message);
        expect(_oldWorkerVerdict(answer.status, answer.body), 'rejected');
        expect((await m.books()).since(before), Books.nothing);
      });

      // ── H2: the device that held it ───────────────────────────────────────

      test('H2 the sale was lost and the main stayed silent: the next «collect» '
          'resolves the payment first, then collects once', () async {
        await wireA.serve(2, {m.plain(1): 1}, taxed: false);
        await a.start();
        final order = await a.orderOn(2);
        final before = await m.books();
        t.faults
          ..dropRequest('POST', '/api/sales', times: 3)
          ..dropRequest('GET', RegExp(r'^/api/tables/payments/'))
          ..dropRequest('POST', RegExp(r'^/api/tables/payments/.*release$'),
              times: 3);

        final unknown = await a.settle(order);
        expect(unknown.message, TableErrorCode.outcomeUnknown.message);
        expect(t.faults.armed, 0);

        await a.pressCollect(order);
        expect(await a.session.amountDue(order), 15);
        final paid = await a.settle(order);

        expect(paid.status, TableSettleStatus.success, reason: paid.message);
        final added = (await m.books()).since(before);
        expect((added['invoices'], added['sales'], added['settled']),
            (1, 15, 1));
      });

      test('H2 the invoice was issued and every reply lost: the next «collect» '
          'says so before anything is sent, and nothing is sold twice',
          () async {
        await wireA.serve(2, {m.plain(1): 1}, taxed: false);
        await a.start();
        final order = await a.orderOn(2);
        final before = await m.books();
        t.faults
          ..dropResponse('POST', '/api/sales', times: 3)
          ..dropRequest('GET', RegExp(r'^/api/tables/payments/'))
          ..dropRequest('POST', RegExp(r'^/api/tables/payments/.*release$'),
              times: 3);
        await a.settle(order);
        final carts = t.faults.log.where((r) => r.path.endsWith('/cart')).length;

        await expectLater(
            a.pressCollect(order),
            throwsA(isA<TableTransitionException>().having((e) => e.message,
                'message', contains('صدرت فاتورة الدفعة السابقة'))));
        await fleetIdle(t);

        expect(t.faults.log.where((r) => r.path.endsWith('/cart')).length,
            carts);
        expect((await a.settle(order)).status, TableSettleStatus.rejected);
        final added = (await m.books()).since(before);
        expect((added['invoices'], added['sales']), (1, 15));
      });

      test('H2 a split resumes over the payment its own last attempt left',
          () async {
        await wireA.serve(2, {m.plain(1): 2}, taxed: false);
        await a.start();
        final order = await a.orderOn(2);
        final plan = await a.checkout
            .buildSplitPlan(orderId: order, mode: SplitMode.equal, ways: 2);
        await a.checkout.reserveParts(orderId: order, parts: plan.parts);
        await fleetIdle(t);
        expect(await a.session.pendingReservations(order), hasLength(2));

        final open = await a.checkout.unsettledParts(orderId: order, plan: plan);
        await fleetIdle(t);

        expect(open, hasLength(2));
        expect(await a.session.amountDue(order), 30);
      });

      // ── H2: a person ──────────────────────────────────────────────────────

      test('H2 the device that held it is dead: others are told who and when, '
          'and whoever may cancel releases it, with a line in the log',
          () async {
        final gid = await wireA.serve(3, {m.plain(0): 2}, taxed: false);
        final onHost = (await m.order(gid)).id;
        final before = await m.books();
        final payment = newPaymentGid();
        expect((await wireA.hold(gid, {payment: 20})).status, 200);

        // Collecting is not enough to undo somebody else's payment.
        await runAsMain(t);
        await _without(t.host, 'محاسب', PermissionCodes.tablesCancel, () async {
          final denied = await wireB.run(
              TableOp.resolvePayment, {'paymentGid': payment},
              body: {'reason': 'x'});
          expect(denied.status, 403, reason: '$denied');
        });
        expect(await pending(onHost), hasLength(1));

        await b.start();
        final order = await b.orderOn(3);
        await expectLater(
            b.pressCollect(order),
            _refused(TableErrorCode.paymentInProgress,
                allOf(contains('الكاشير'), contains('20.000'))));
        await fleetIdle(t);
        final held = (await b.held.on(order)).single;
        await fleetIdle(t);
        expect((held.heldBy, held.amount), ('الكاشير', 20.0));
        expect(DateTime.now().difference(held.heldAt!).inMinutes.abs(),
            lessThan(5));
        expect(held.unlinkedInvoiceGid, isNull);

        await b.held.release(
            orderId: order,
            reason: 'انطفأ الجهاز',
            userId: b.userId,
            userName: b.user);
        await fleetIdle(t);

        expect(await pending(onHost), isEmpty);
        expect(await b.session.amountDue(order), 20);
        expect(await b.held.on(order), isEmpty);
        await fleetIdle(t);
        final line = await (t.host.select(t.host.activityLogs)
              ..where((l) => l.action.equals('table_payment_released'))
              ..orderBy([(l) => OrderingTerm.desc(l.id)])
              ..limit(1))
            .getSingle();
        expect((line.userId, line.amount), (b.userId, 20.0));
        expect(line.description,
            allOf(contains('انطفأ الجهاز'), contains('الكاشير')));

        // The dead device's invoice arrives after all: it can no longer land.
        final late = await wireA
            .sell(wireA.invoice({m.plain(0): 2}, [payment], taxed: false));
        expect((late.status, late.code),
            (409, TableErrorCode.paymentNotReserved.wire));
        final paid = await b.settle(order);
        expect(paid.status, TableSettleStatus.success, reason: paid.message);
        final added = (await m.books()).since(before);
        expect((added['invoices'], added['sales'], added['settled']),
            (1, 20, 1));
      });

      test('H2 the main restarted over its own hold: only whoever may cancel '
          'releases it there', () async {
        final id = (await m.order(await wireA.serve(4, {m.dish: 1}))).id;
        final before = await m.books();
        final dead = await onMain();
        await dead.session.reservePayment(
            orderId: id, amount: 100, userId: 1, userName: 'سامي');

        final main = await onMain(); // nothing of the dead process' memory
        expect((await main.collect(id)).status, TableSettleStatus.rejected);
        final desk = main.providers.read(heldTablePaymentsProvider);
        expect((await desk.on(id)).single.heldBy, 'سامي');
        await expectLater(
            desk.release(
                orderId: id,
                reason: 'x',
                userId: t.fleet.userIds['b2emp']!,
                userName: 'b2emp'),
            _refused(TableErrorCode.permissionDenied));
        expect(await pending(id), hasLength(1));

        await desk.release(
            orderId: id,
            reason: 'أُعيد التشغيل',
            userId: t.fleet.userIds['admin']!,
            userName: 'admin');
        final paid = await main.collect(id);
        expect(paid.status, TableSettleStatus.success, reason: main.saleError);
        expect((await m.books()).since(before), Books.oneDish);
      });

      test('H2 a hold whose invoice an earlier release issued without linking '
          'them: releasing is refused by its number, linking ends it', () async {
        final id = (await m.order(await wireA.serve(5, {m.dish: 1}))).id;
        final before = await m.books();
        final main = await onMain();
        // The hold is in no device's memory, so the invoice does not settle it:
        // two transactions, as the earlier release had them.
        await TableSessionService(t.host).reservePayment(
            orderId: id, amount: 100, userId: 1, userName: 'سامي');
        final invoice = (await main.sell(id))!;
        final issued = (await t.host.getSalesInvoiceById(invoice))!;
        final desk = main.providers.read(heldTablePaymentsProvider);
        final admin = t.fleet.userIds['admin']!;

        final held = (await desk.on(id)).single;
        expect((held.unlinkedInvoiceGid, held.unlinkedInvoiceNumber),
            (issued.globalId, issued.invoiceNumber));
        await expectLater(
            desk.release(
                orderId: id, reason: 'x', userId: admin, userName: 'admin'),
            _refused(TableErrorCode.transitionRejected,
                contains(issued.invoiceNumber)));

        await desk.link(
            orderId: id,
            invoiceGlobalId: held.unlinkedInvoiceGid!,
            userId: admin,
            userName: 'admin');

        expect((await main.session.paymentsFor(id)).single.invoiceId, invoice);
        expect(await main.session.amountDue(id), 0);
        expect((await m.books()).since(before), Books.oneDish);
        await expectLater(
            desk.release(
                orderId: id, reason: 'x', userId: admin, userName: 'admin'),
            _refused(TableErrorCode.paymentNotReserved));
      });

      // ── M11 ───────────────────────────────────────────────────────────────

      test('M11 a cashier who may collect but not add items collects what is on '
          'the table, and cannot change it', () async {
        final gid = await wireB.serve(2, {m.plain(1): 1}, taxed: false);
        final onHost = (await m.order(gid)).id;
        await a.start();
        final order = await a.orderOn(2);
        await _without(t.host, 'كاشير', PermissionCodes.tablesAddItems, () async {
          await a.pressCollect(order);
          await expectLater(
              a.providers
                  .read(tableKitchenDispatchProvider)
                  .syncOrderToCart(order, const []),
              _refused(TableErrorCode.permissionDenied));
          final outcome = await a.settle(order);
          expect(outcome.status, TableSettleStatus.success,
              reason: outcome.message);
        });
        expect(await (await onMain()).session.amountDue(onHost), 0);
      });

      // ── M3 ────────────────────────────────────────────────────────────────

      test('M3 a guest takes his time over the payment sheet of a split: the '
          'table is not locked, and one invoice pays both shares', () async {
        final gid = await wireA.serve(1, {m.plain(1): 2}, taxed: false);
        final onHost = (await m.order(gid)).id;
        await a.start();
        final order = await a.orderOn(1);
        final before = await m.books();
        final during = <Object>[];

        final result = await SplitSettlementRunner(
            _SplitPort(a, order, () async {
          during.add((await pending(onHost)).length);
          during.add((await wireB.cart(gid, {m.plain(1): 2},
                  base: {m.plain(1): 2}))
              .status);
          await fleetIdle(t);
        })).run(previewSum: 30);

        expect(during, [0, 200]);
        expect((result.status, result.settledCount),
            (SplitRunStatus.success, 2),
            reason: result.message);
        final added = (await m.books()).since(before);
        expect((added['invoices'], added['sales'], added['settled']),
            (1, 30, 2));
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
