// A branch device works tables through the main: the production providers of the
// device, over a real socket, against the main on SQLite and on PostgreSQL.
//
// Proven here: the branch writes nothing itself; a cut connection leaves no trace
// on either side; a lost reply never issues a second order, ticket or invoice.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 12))
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/split_plan.dart';
import 'package:picpos_erp/domain/models/table_status.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/table_checkout_coordinator.dart';
import 'package:picpos_erp/services/table_kitchen_dispatch.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/remote_table_kitchen_dispatch.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/fleet_harness.dart';
import '../support/fleet_harness.dart';

/// One device at work: its production providers over its own database.
class _Branch {
  _Branch(this.t, this.device, this.user, this.password)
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
  RemoteTableKitchenDispatch get kitchen =>
      providers.read(tableKitchenDispatchProvider);
  TableCheckoutCoordinator get checkout =>
      providers.read(tableCheckoutCoordinatorProvider);

  /// Why the last [sell] was refused.
  String? saleError;

  /// Makes this device the running one, signed in.
  Future<void> start() async {
    await _idle(t);
    await t.fleet.use(device);
    if (!ServerProxy.instance.hasSessionToken(userId)) {
      await ServerProxy.instance.acquireSession(
          userId: userId, username: user, password: password);
    }
    SyncInterceptor.currentUserId = userId;
  }

  Future<int> open(int table) async {
    final id = await session.openTable(
        tableId: t.seed.tableIds[table],
        guestCount: 2,
        userId: userId,
        userName: user);
    kitchen.cartLoaded(id, const []);
    await _idle(t);
    return id;
  }

  KitchenCartLine line(int product, double quantity) => KitchenCartLine(
        productId: t.seed.productIds[product],
        productName: 'Fleet dish $product',
        quantity: quantity,
        unitPrice: RestaurantSeed.prices[product],
      );

  Future<TableCartResult> send(int order, List<KitchenCartLine> lines,
      {bool toKitchen = false}) async {
    final result = await kitchen.submitCart(
        orderId: order,
        lines: lines,
        sendToKitchen: toKitchen,
        userId: userId,
        userName: user);
    await _idle(t);
    return result;
  }

  /// The invoice of the order as this device shows it, posted by the production
  /// orchestrator; `null` when refused, as the checkout screen answers.
  Future<int?> sell(int order) async {
    await _idle(t);
    final items = await db.getTableOrderItems(order);
    final total = await session.effectiveTotal(order);
    final result = await providers
        .read(salesRepositoryProvider)
        .completeSalesTransaction(SaleRequest(
          items: [
            for (final i in items)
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
    saleError = result.errorMessage;
    await _idle(t);
    return result.invoiceId;
  }

  Future<TableSettleOutcome> settle(int order,
      {Future<int?> Function()? post}) async {
    await _idle(t);
    final outcome = await checkout.settleFull(
      orderId: order,
      amount: await session.effectiveTotal(order),
      userId: userId,
      userName: user,
      postInvoice: () async {
        await _idle(t);
        return post == null ? sell(order) : post();
      },
    );
    await _idle(t);
    return outcome;
  }

  Future<Map<String, List<String>>> rows() => TableFleet.branchTableRows(db);
}

/// Until no request is in flight. While the in-process main serves one it is a
/// server for the WHOLE process, so a device's code must not run beside it.
Future<void> _idle(TableFleet t) async {
  if (!t.fleet.main.isServing) return;
  await t.fleet.settle();
  await Future<void>.delayed(const Duration(milliseconds: 320));
  var quiet = 0;
  while (quiet < 3) {
    final busy = t.faults.log
        .any((r) => r.status == null && r.fault != FleetFault.dropRequest);
    quiet = busy ? 0 : quiet + 1;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

/// Runs [body] on the main's own database, as its own process would.
Future<T> _onMain<T>(TableFleet t, Future<T> Function(AppDatabase db) body) async {
  await _idle(t);
  final interceptor = SyncInterceptor.instance;
  final user = SyncInterceptor.currentUserId;
  final mode = NetworkService.instance.mode;
  SyncInterceptor.instance = null;
  SyncInterceptor.currentUserId = null;
  NetworkService.instance.debugSetModeForTests(NetworkMode.server);
  try {
    return await body(t.host);
  } finally {
    SyncInterceptor.instance = interceptor;
    SyncInterceptor.currentUserId = user;
    NetworkService.instance.debugSetModeForTests(mode);
  }
}

Matcher _refused(TableErrorCode code) =>
    throwsA(isA<TableApiException>().having((e) => e.code, 'code', code));

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('branch tables on ${engine.name}', () {
      late TableFleet t;
      late _Branch a;
      late _Branch b;
      final printed = <String>[];

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        a = _Branch(t, t.fleet.cashier, 'cashier', kCashPw);
        b = _Branch(t, t.fleet.accountant, 'accountant', kAcctPw);
        debugKitchenTicketPrinter =
            (job) async => printed.add(job.ticket.workOrderGid);
      });
      tearDownAll(() async {
        debugKitchenTicketPrinter = null;
        await _idle(t);
        a.providers.dispose();
        b.providers.dispose();
        await t.dispose();
      });
      setUp(() async {
        ApiRateLimiter.reset(); // every device here shares one address
        printed.clear();
        await a.start();
      });
      // Whatever a test did, the main's books hold and no table stays taken.
      tearDown(() async {
        await _idle(t);
        expect(t.faults.armed, 0, reason: 'a fault never fired');
        expect(await t.invariantViolations(), isEmpty);
        await _onMain(t, (db) async {
          final session = TableSessionService(db);
          for (final o in await (db.select(db.tableOrders)
                ..where((o) => o.status.isIn(kLiveTableOrderStatuses)))
              .get()) {
            if (await session.amountDue(o.id) == 0 && o.paidAmount > 0) {
              await session.closeTable(
                  tableId: o.tableId, userId: 1, userName: 'test');
            } else {
              await db.clearTableOrderItems(o.id);
              await session.cancelOrder(
                  tableId: o.tableId, userId: 1, userName: 'test');
            }
          }
        });
      });

      Future<List<SalesInvoiceData>> tableInvoices() =>
          (t.host.select(t.host.salesInvoices)
                ..where((i) => i.saleType.equals(kTableSaleType))
                ..orderBy([(i) => OrderingTerm.asc(i.id)]))
              .get();

      Future<List<TableOrder>> hostOrders(int table) =>
          (t.host.select(t.host.tableOrders)
                ..where((o) => o.tableId.equals(t.seed.tableIds[table]))
                ..orderBy([(o) => OrderingTerm.asc(o.id)]))
              .get();

      Future<List<WorkOrder>> hostTickets() =>
          (t.host.select(t.host.workOrders)
                ..orderBy([(w) => OrderingTerm.asc(w.id)]))
              .get();

      Iterable<RecordedRequest> sales() =>
          t.faults.requests('POST', '/api/sales');

      test('open, order, collect and close: the main holds one order and one '
          'invoice, the branch reads its copy', () async {
        final before = await tableInvoices();
        final outbox = (await a.rows())['sync_outbox'];

        final order = await a.open(0);
        await a.send(order, [a.line(0, 2), a.line(1, 1)]);
        expect(await a.session.effectiveTotal(order), 35);

        final outcome = await a.settle(order);

        expect(outcome.status, TableSettleStatus.success,
            reason: '${outcome.message} / ${a.saleError}');
        final issued = (await tableInvoices()).skip(before.length).single;
        expect(issued.total, 35);
        // The payment on the branch points at the invoice as saved here.
        final paid = (await a.session.paymentsFor(order)).single;
        expect(paid.invoiceId, outcome.invoiceId);
        expect(await a.session.amountDue(order), 0);

        await a.session.closeTable(
            tableId: t.seed.tableIds[0], userId: a.userId, userName: a.user);
        expect(await a.db.getActiveOrderForTable(t.seed.tableIds[0]), isNull);
        expect((await hostOrders(0)).last.status, 'closed');
        expect((await a.rows())['sync_outbox'], outbox);
      });

      test('an item taken off the order leaves the branch copy, whoever took it '
          'off', () async {
        final order = await a.open(1);
        await a.send(order, [a.line(0, 1), a.line(1, 1), a.line(2, 1)]);
        await a.send(order, [a.line(0, 1), a.line(1, 1)]);
        expect(await a.db.getTableOrderItems(order), hasLength(2));

        final onMain = (await hostOrders(1)).last;
        await _onMain(t,
            (db) => db.removeTableOrderItem(onMain.id, t.seed.productIds[1]));
        await t.fleet
            .deltaPull(a.device, const ['table_orders', 'table_order_items']);
        await _idle(t); // the prune follows the pull

        final left = await a.db.getTableOrderItems(order);
        expect(left.map((i) => i.productId), [t.seed.productIds[0]]);
        expect(await a.session.effectiveTotal(order), 10);
      });

      test('two devices collect the same table: the second is refused while the '
          'first pays, and after it', () async {
        final order = await a.open(2);
        await a.send(order, [a.line(0, 1)]);
        final before = (await tableInvoices()).length;

        TableSettleOutcome? second;
        Future<TableSettleOutcome> collectOnB() async {
          await b.start();
          await t.fleet.deltaPull(b.device, kTableNetTables);
          final there =
              (await b.db.getActiveOrderForTable(t.seed.tableIds[2]))!;
          return b.settle(there.id);
        }

        final first = await a.settle(order, post: () async {
          second = await collectOnB();
          await a.start();
          return a.sell(order);
        });

        expect(first.status, TableSettleStatus.success,
            reason: '${first.message} / ${a.saleError}');
        expect(second!.status, TableSettleStatus.rejected);
        // Who holds it is named: the cashier of A.
        expect(
            second!.message,
            allOf(startsWith(TableErrorCode.paymentInProgress.message),
                contains('الكاشير')));
        expect((await collectOnB()).status, TableSettleStatus.rejected);
        expect(await tableInvoices(), hasLength(before + 1));
      });

      test('two devices reach the main in the same instant: one invoice a round',
          () async {
        final warehouse =
            (await t.host.select(t.host.warehouses).get()).first.id;
        for (var round = 0; round < 15; round++) {
          final before = (await tableInvoices()).length;
          final orderGid = await _onMain(t, (db) async {
            final session = TableSessionService(db);
            final id = await session.openTable(
                tableId: t.seed.tableIds[3],
                guestCount: 1,
                userId: 1,
                userName: 'test');
            await db.addOrUpdateTableOrderItem(
                orderId: id,
                productId: t.seed.productIds[0],
                quantity: 1,
                unitPrice: 10);
            return (await hostOrders(3)).last.globalId!;
          });

          Future<int> collect(FleetActor device) async {
            final gid = newPaymentGid();
            final held = await device.send(
              'POST',
              TableOp.reservePayment.path({'orderGid': orderGid}),
              body: {
                'parts': [
                  TablePaymentPart(paymentGid: gid, amount: 10).toJson(),
                ],
              },
              idempotencyKey: newTableCommandKey(),
            );
            if (held.status != 200) return held.status;
            final sale = await device.send('POST', '/api/sales',
                idempotencyKey: newTableCommandKey(),
                body: {
                  'invoiceNumber': 'RACE-$round-${device.username}',
                  'globalId': UuidV7.generate(),
                  'saleType': kTableSaleType,
                  kSaleTablePaymentGidsField: [gid],
                  'subtotal': 10.0,
                  'total': 10.0,
                  'paid': 10.0,
                  'paymentMethod': 'cash',
                  'branchId': t.fleet.branch1,
                  'warehouseId': warehouse,
                  'userId': t.fleet.userIds[device.username],
                  'items': [
                    {
                      'productId': t.seed.productIds[0],
                      'productGlobalId': t.seed.productGids[0],
                      'quantity': 1.0,
                      'unitPrice': 10.0,
                      'total': 10.0,
                    },
                  ],
                });
            return sale.status;
          }

          final answers =
              await Future.wait([collect(t.branchA), collect(t.branchB)]);
          expect(answers..sort(), [200, 409], reason: 'round $round');
          expect(await tableInvoices(), hasLength(before + 1),
              reason: 'round $round');
          await _onMain(
              t,
              (db) => TableSessionService(db).closeTable(
                  tableId: t.seed.tableIds[3], userId: 1, userName: 'test'));
        }
      });

      test('the main is down: every action is refused with the reason and '
          'neither side changes', () async {
        final order = await a.open(4);
        await a.send(order, [a.line(0, 1)], toKitchen: true);
        final ticket = (await a.db.select(a.db.workOrders).get()).last;
        final item = (await a.db.getTableOrderItems(order)).single;
        await _idle(t);
        await t.fleet.mainDown();
        final here = await a.rows();
        final there = await TableFleet.branchTableRows(t.host);
        final invoices = (await a.db.select(a.db.salesInvoices).get()).length;
        final tables = t.seed.tableIds;
        final repo = a.providers.read(restaurantRepositoryProvider);
        final tickets = a.providers.read(kitchenRepositoryProvider);

        final actions = <String, Future<void> Function()>{
          'open': () => a.session.openTable(
              tableId: tables[5], guestCount: 1, userId: 1, userName: ''),
          'open from the POS screen': () => repo.createTableOrder(tables[5]),
          'cart': () => a.kitchen.syncOrderToCart(order, [a.line(0, 3)]),
          'send to kitchen': () => a.kitchen.submitCart(
              orderId: order,
              lines: [a.line(0, 3)],
              sendToKitchen: true,
              userId: 1,
              userName: ''),
          'discount': () => a.session.setOrderDiscount(
              orderId: order,
              type: 'amount',
              value: 1,
              userId: 1,
              userName: ''),
          'tax': () => a.session.setOrderTax(
              orderId: order, enabled: true, userId: 1, userName: ''),
          'item note': () =>
              a.session.setItemNotes(orderItemId: item.id, notes: 'x'),
          'bill': () => a.session
              .requestBill(orderId: order, userId: 1, userName: ''),
          'transfer': () => a.session.transferOrder(
              fromTableId: tables[4],
              toTableId: tables[5],
              userId: 1,
              userName: ''),
          'move an item': () => a.session.partialTransferOrder(
              fromTableId: tables[4],
              toTableId: tables[5],
              itemQuantities: {item.id: 1},
              userId: 1,
              userName: ''),
          'cancel': () => a.session
              .cancelOrder(tableId: tables[4], userId: 1, userName: ''),
          'close': () => a.session
              .closeTable(tableId: tables[4], userId: 1, userName: ''),
          'out of service': () => a.session.setTableStatus(
              tableId: tables[5],
              status: TableStatus.outOfService,
              userId: 1,
              userName: ''),
          'leave with an empty cart': () =>
              repo.updateTableStatus(tables[4], TableStatus.available),
          'clear the table': () => repo.clearTableOrderItems(order),
          'hold a payment': () =>
              a.session.reservePayment(orderId: order, amount: 10),
          'ticket status': () =>
              tickets.updateWorkOrderStatus(ticket.id, 'preparing'),
        };
        for (final action in actions.entries) {
          await expectLater(
              action.value(), _refused(TableErrorCode.hostUnreachable),
              reason: action.key);
        }
        // What the main alone may do is refused whether it answers or not.
        for (final action in [
          () => repo.createTable(name: 'X', capacity: 2, sectionId: 1),
          () => repo.deleteTable(tables[5]),
          () => repo.updateTablePosition(tables[5], 1, 1),
          () => tickets.generateWorkOrderNumber(),
          () => tickets.markItemReady(1),
        ]) {
          await expectLater(
              action(), throwsA(isA<TableTransitionException>()));
        }
        var posted = false;
        final outcome = await a.settle(order, post: () async {
          posted = true;
          return null;
        });

        expect(outcome.status, TableSettleStatus.rejected);
        expect(outcome.message, TableErrorCode.hostUnreachable.message);
        expect(posted, isFalse);
        expect(await a.rows(), here);
        expect(await TableFleet.branchTableRows(t.host), there);
        expect(await a.db.select(a.db.salesInvoices).get(),
            hasLength(invoices));
        await t.fleet.mainUp();
      });

      test('the invoice never reaches the main: nothing is sold, nothing is '
          'queued, and the table can be paid again', () async {
        final order = await a.open(0);
        await a.send(order, [a.line(1, 1)]);
        final before = (await tableInvoices()).length;
        final local = (await a.db.select(a.db.salesInvoices).get()).length;
        final outbox = (await a.rows())['sync_outbox'];
        t.faults.dropRequest('POST', '/api/sales', times: 3);

        final lost = await a.settle(order);

        expect(lost.status, TableSettleStatus.aborted);
        expect(a.saleError, TableErrorCode.hostUnreachable.message);
        expect(await tableInvoices(), hasLength(before));
        expect(await a.db.select(a.db.salesInvoices).get(), hasLength(local));
        expect((await a.rows())['sync_outbox'], outbox);
        expect(await t.invariantViolations(), isEmpty);
        expect(await a.session.amountDue(order), 15);

        final again = await a.settle(order);
        expect(again.status, TableSettleStatus.success,
            reason: '${again.message} / ${a.saleError}');
        expect(await tableInvoices(), hasLength(before + 1));
      });

      test('the reply is lost after the commit: the device asks about the '
          'payment, keeps the one invoice and collects nothing again', () async {
        final order = await a.open(1);
        await a.send(order, [a.line(1, 2)]);
        final before = (await tableInvoices()).length;
        final sent = sales().length;
        t.faults.dropResponse('POST', '/api/sales', times: 3);

        final outcome = await a.settle(order);

        expect(outcome.status, TableSettleStatus.success,
            reason: '${outcome.message} / ${a.saleError}');
        final issued = (await tableInvoices()).skip(before).single;
        final here = await a.db.getSalesInvoiceById(outcome.invoiceId!);
        expect(here!.globalId, issued.globalId);
        expect(
            sales().skip(sent).map((r) => r.headers['x-idempotency-key']).toSet(),
            hasLength(1));
        expect((await a.settle(order)).status, TableSettleStatus.rejected);
        expect(await tableInvoices(), hasLength(before + 1));
      });

      test('the reply is lost and the main stays silent: the cashier is told the '
          'outcome is unknown, and the next attempt finds the invoice', () async {
        final order = await a.open(2);
        await a.send(order, [a.line(0, 1)]);
        final before = (await tableInvoices()).length;
        t.faults.dropResponse('POST', '/api/sales', times: 3);
        t.faults.dropRequest('GET', RegExp(r'^/api/tables/payments/'));
        t.faults.dropRequest('POST', RegExp(r'^/api/tables/payments/.*release$'),
            times: 3);

        final unknown = await a.settle(order);

        expect(unknown.status, TableSettleStatus.aborted);
        expect(unknown.message, TableErrorCode.outcomeUnknown.message);
        expect(await tableInvoices(), hasLength(before + 1));

        final again = await a.settle(order);
        expect(again.status, TableSettleStatus.rejected);
        expect(again.message, contains('صدرت فاتورة الدفعة السابقة'));
        expect(await tableInvoices(), hasLength(before + 1));
      });

      test('the cashier backs out: the hold is released on the main', () async {
        final order = await a.open(3);
        await a.send(order, [a.line(0, 1)]);

        final outcome = await a.settle(order, post: () async => null);

        expect(outcome.status, TableSettleStatus.aborted);
        expect(outcome.message, contains('لم تُصدَر فاتورة'));
        expect(await t.host.select(t.host.tableOrderPayments).get(),
            everyElement(isA<TableOrderPayment>()
                .having((p) => p.status, 'status', 'settled')));
        expect(await a.session.pendingReservations(order), isEmpty);
        expect(await a.session.amountDue(order), 10);
      });

      test('an equal split: every share is held at once and one invoice settles '
          'them all', () async {
        final order = await a.open(4);
        await a.send(order, [a.line(1, 2)]);
        final before = (await tableInvoices()).length;
        final plan = await a.checkout
            .buildSplitPlan(orderId: order, mode: SplitMode.equal, ways: 3);

        final held =
            await a.checkout.reserveParts(orderId: order, parts: plan.parts);
        expect(await a.session.pendingReservations(order), hasLength(3));
        final invoice = await a.sell(order);
        expect(invoice, isNotNull, reason: a.saleError);
        for (final share in held) {
          await a.checkout.confirmPart(reservationId: share, invoiceId: invoice!);
        }

        final issued = (await tableInvoices()).skip(before).single;
        expect(issued.total, 30);
        expect(sales().last.json[kSaleTablePaymentGidsField], hasLength(3));
        final shares = await a.session.paymentsFor(order);
        expect(shares.map((p) => p.splitLabel),
            unorderedEquals(plan.parts.map((p) => p.label)));
        expect(shares.map((p) => p.invoiceId).toSet(), {invoice});
      });

      test('a lost reply to open and to the kitchen: one order, one ticket, one '
          'print', () async {
        final orders = (await hostOrders(5)).length;
        t.faults.dropResponse('POST', RegExp(r'^/api/tables/.*/open$'));
        final order = await a.open(5);
        expect(await hostOrders(5), hasLength(orders + 1));

        final tickets = (await hostTickets()).length;
        t.faults.dropResponse('POST', RegExp(r'/cart$'));
        final sent = await a.send(order, [a.line(0, 1)], toKitchen: true);

        expect(sent.allPrinted, isTrue);
        expect(await hostTickets(), hasLength(tickets + 1));
        expect(printed, [sent.tickets.single.workOrderGid]);
        // The branch reads the ticket and moves it on the main.
        final here = (await a.db.select(a.db.workOrders).get()).firstWhere(
            (w) => w.globalId == sent.tickets.single.workOrderGid);
        await a.providers
            .read(kitchenRepositoryProvider)
            .updateWorkOrderStatus(here.id, 'preparing');
        final onMain = (await hostTickets()).last;
        expect(onMain.status, 'preparing');
        await _idle(t);
        await a.kitchen.reprint(onMain.globalId!,
            userId: a.userId, userName: a.user);
        expect(printed, hasLength(2));
      });

      test('a cart loaded before another device added an item cannot delete it',
          () async {
        final order = await a.open(0);
        await a.send(order, [a.line(0, 1)]);
        final onMain = (await hostOrders(0)).last;
        await _onMain(
            t,
            (db) => db.addOrUpdateTableOrderItem(
                orderId: onMain.id,
                productId: t.seed.productIds[2],
                quantity: 1,
                unitPrice: 2));
        // The addition is already in the branch copy; the open cart is older.
        await t.fleet.deltaPull(a.device, kTableNetTables);
        await _idle(t);

        await expectLater(a.send(order, [a.line(0, 2)]),
            _refused(TableErrorCode.orderChanged));

        expect(await t.host.getTableOrderItems(onMain.id), hasLength(2));
      });

      test('an item another device just added stops the collection before any '
          'invoice', () async {
        final order = await a.open(1);
        await a.send(order, [a.line(0, 1)]);
        final before = (await tableInvoices()).length;
        final onMain = (await hostOrders(1)).last;
        await _onMain(
            t,
            (db) => db.addOrUpdateTableOrderItem(
                orderId: onMain.id,
                productId: t.seed.productIds[2],
                quantity: 1,
                unitPrice: 2));

        final outcome = await a.settle(order); // the copy still says 10

        expect(outcome.status, TableSettleStatus.rejected);
        expect(outcome.message, TableErrorCode.orderChanged.message);
        expect(await tableInvoices(), hasLength(before));
        expect(await t.invariantViolations(), isEmpty);
        expect(await a.session.amountDue(order), 12);
      });

      test('an order opened by a user this branch does not know still shows',
          () async {
        final stranger = t.fleet.userIds['b2emp']!;
        expect(
            await (a.db.select(a.db.users)..where((u) => u.id.equals(stranger)))
                .get(),
            isEmpty);
        await _onMain(
            t,
            (db) => TableSessionService(db).openTable(
                tableId: t.seed.tableIds[2],
                guestCount: 3,
                userId: stranger,
                userName: 'b2emp'));

        await t.fleet.deltaPull(a.device, kTableNetTables);

        final seen = await a.db.getActiveOrderForTable(t.seed.tableIds[2]);
        expect(seen?.guestCount, 3);
      });

      test('a main without the feature: refused, and no command is sent',
          () async {
        final paths = <String>[];
        final old = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        old.listen((request) async {
          paths.add(request.uri.path);
          request.response
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'status': 'ok', 'hostFeatures': const []}));
          await request.response.close();
        });
        final here = await a.rows();
        NetworkService.instance.setServerAddress('127.0.0.1', port: old.port);
        try {
          await expectLater(
              a.session.openTable(
                  tableId: t.seed.tableIds[5],
                  guestCount: 1,
                  userId: 1,
                  userName: ''),
              _refused(TableErrorCode.hostTooOld));
        } finally {
          NetworkService.instance
              .setServerAddress('127.0.0.1', port: t.fleet.port);
          await old.close(force: true);
        }
        expect(paths.toSet(), {'/api/health'});
        expect(await a.rows(), here);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }

  test('a standalone till works on its own database and calls no one',
      () async {
    final interceptor = SyncInterceptor.instance;
    final mode = NetworkService.instance.mode;
    SyncInterceptor.instance = null;
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    final db = AppDatabase.forTesting();
    final providers =
        ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(() async {
      providers.dispose();
      await db.close();
      SyncInterceptor.instance = interceptor;
      NetworkService.instance.debugSetModeForTests(mode);
    });
    final product = await db.insertProduct(
        ProductsCompanion.insert(code: 'ALONE', name: 'dish'));
    final repo = providers.read(restaurantRepositoryProvider);
    final section = await repo.createSection('hall');
    final table =
        await repo.createTable(name: 'S1', capacity: 2, sectionId: section);
    final session = providers.read(tableSessionServiceProvider);

    final order = await session.openTable(
        tableId: table, guestCount: 1, userId: null, userName: 'x');
    await providers.read(tableKitchenDispatchProvider).syncOrderToCart(order, [
      KitchenCartLine(
          productId: product, productName: 'dish', quantity: 2, unitPrice: 4),
    ]);
    expect(await session.amountDue(order), 8);

    final held = await session.reservePayment(orderId: order, amount: 8);
    final row = (await session.pendingReservations(order)).single;
    expect(row.id, held);
    // Its own invoice settles the hold in its transaction, as on a branch.
    expect(session.takeHeldPaymentGids(kTableSaleType), [row.globalId]);
    await session.releaseReservation(reservationId: held, reason: 'x');
    expect(await session.amountDue(order), 8);
  });
}
