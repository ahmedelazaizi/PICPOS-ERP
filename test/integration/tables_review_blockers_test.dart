// The table findings of the final review, each with the review's own numbers, on
// a main with SQLite and with PostgreSQL. The tag that opens a name is the
// finding's:
//   M2  the main's own «collect» wrote an old cart over the order
//   H4  a billed line taken off left another line unbilled on a paid table
//   H5  an order that owes nothing closed without an invoice
//   H6  a table invoice was matched by its amount only
//   A10 a user of one branch worked the tables of another
//   A12 the report showed a branch the open orders of another
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 12))
library;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/line_config_loader.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/table_checkout_coordinator.dart';
import 'package:picpos_erp/services/table_kitchen_dispatch.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/fleet_harness.dart';
import '../helpers/lan_host_harness.dart';
import '../support/fleet_harness.dart';
import '../support/table_fleet_money.dart';

KitchenCartLine _line(Dish dish, double quantity) => KitchenCartLine(
    productId: dish.id,
    productName: dish.gid,
    quantity: quantity,
    unitPrice: dish.price);

Matcher _refused(TableErrorCode code) =>
    throwsA(isA<TableApiException>().having((e) => e.code, 'code', code));

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('table review on ${engine.name}', () {
      late TableFleet t;
      late FleetMoney m;
      late Till wireA;
      late Till wireB2;
      late Dish burger, salad, kebab, steak, water, feast;

      Future<Dish> food(String code, double price) async {
        final id = await t.host.insertProduct(ProductsCompanion.insert(
            code: code,
            name: code,
            salePrice: Value(price),
            trackInventory: const Value(false),
            globalId: Value(code)));
        await t.host.customStatement(
            'UPDATE products SET tax_exempt = 1 WHERE id = $id');
        return Dish(id, code, price);
      }

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        m = await FleetMoney.seed(t);
        wireA = m.till(t.branchA);
        burger = await food('rev-burger', 5);
        salad = await food('rev-salad', 3);
        kebab = await food('rev-kebab', 5);
        steak = await food('rev-steak', 10);
        water = await food('rev-water', 1);
        feast = await food('rev-feast', 40);
        await Fleet.grantPermissions(
            t.host, 'موظف فرع (fleet)', kFleetTablePermissions);
        final device = LanDevice(
            t.fleet.main.overHttp(t.fleet.base), 'fleet-b2-${engine.name}',
            name: 'B2');
        final offer = await t.fleet.main
            .issue(kind: 'client', branchId: t.fleet.branch2);
        final paired = await device.pair(offer.code,
            kind: 'client', branchId: t.fleet.branch2);
        expect(paired.status, 200, reason: '$paired');
        final session = await device.login('b2emp', kB2Pw);
        expect(session.status, 200, reason: '$session');
        wireB2 = m.till(FleetActor(device, t.fleet.base, 'b2emp'));
        debugKitchenTicketPrinter = (_) async {};
      });
      tearDownAll(() async {
        debugKitchenTicketPrinter = null;
        await t.dispose();
      });
      setUp(() async {
        ApiRateLimiter.reset();
        await runAsMain(t);
      });
      tearDown(() async {
        await fleetIdle(t);
        final broken = await t.invariantViolations();
        await runAsMain(t);
        for (var i = 0; i < 6; i++) {
          await m.clear(i);
        }
        expect(broken, isEmpty);
      });

      Future<MainTill> onMain() async {
        final main = MainTill(m);
        addTearDown(main.providers.dispose);
        return main;
      }

      Future<List<int>> productsOn(int order) async => [
            for (final i in await t.host.getTableOrderItems(order)) i.productId,
          ];

      /// The main's screen as it opens on [order]: its cart is read once.
      Future<List<KitchenCartLine>> openScreen(MainTill main, int order) async {
        final items = await t.host.getTableOrderItems(order);
        main.providers
            .read(tableKitchenDispatchProvider)
            .cartLoaded(order, items);
        return [
          for (final i in items)
            KitchenCartLine(
                productId: i.productId,
                productName: '',
                quantity: i.quantity,
                unitPrice: i.unitPrice,
                taxRate: i.taxRate,
                note: i.notes,
                extras: i.extras),
        ];
      }

      /// The main's invoice for what its screen shows, whatever the order holds.
      Future<int?> sellShown(MainTill main, Lines shown) async {
        final total =
            shown.entries.fold<double>(0, (s, e) => s + e.key.price * e.value);
        final result = await main.providers
            .read(salesRepositoryProvider)
            .completeSalesTransaction(SaleRequest(
              items: [
                for (final e in shown.entries)
                  CartItemEntity(
                      productId: e.key.id,
                      productName: e.key.gid,
                      productCode: e.key.gid,
                      quantity: e.value,
                      unitPrice: e.key.price),
              ],
              warehouseId: m.warehouse,
              branchId: t.fleet.branch1,
              userId: 1,
              paymentMethod: 'cash',
              paidAmount: total,
              cashAmount: total,
              cashOutsideDrawer: true,
              taxEnabled: false,
              saleType: kTableSaleType,
              globalId: UuidV7.generate(),
              tablePaymentGids:
                  main.session.takeHeldPaymentGids(kTableSaleType),
            ));
        main.saleError = result.errorMessage;
        return result.invoiceId;
      }

      // ── M2 ────────────────────────────────────────────────────────────────

      test('M2 the main collects 5.000 from an open screen after a branch added '
          '3.000 and sent it: refused, nothing is taken off, no invoice',
          () async {
        final gid = await wireA.serve(0, {burger: 1}, taxed: false);
        final id = (await m.order(gid)).id;
        final main = await onMain();
        final screen = await openScreen(main, id);
        final added = await wireA.cart(gid, {burger: 1, salad: 1},
            base: {burger: 1}, kitchen: true);
        expect(added.status, 200, reason: '$added');
        final before = await m.books();

        await expectLater(
            main.providers
                .read(tableKitchenDispatchProvider)
                .syncOrderToCart(id, screen),
            _refused(TableErrorCode.orderChanged));

        expect(await productsOn(id), unorderedEquals([burger.id, salad.id]));
        expect(await main.session.amountDue(id), 8);
        expect((await m.books()).since(before), Books.nothing);
      });

      test('M2 what the main put on its own screen is still collected, twice in '
          'a row from the same screen', () async {
        final gid = await wireA.serve(0, {burger: 1}, taxed: false);
        final id = (await m.order(gid)).id;
        final main = await onMain();
        final screen = await openScreen(main, id);
        final dispatch = main.providers.read(tableKitchenDispatchProvider);

        // «Collect», back out of the payment sheet, add, «collect» again.
        await dispatch.syncOrderToCart(id, screen);
        await dispatch.syncOrderToCart(id, [...screen, _line(salad, 1)]);
        await dispatch.syncOrderToCart(id, [...screen, _line(salad, 2)]);

        expect(await main.session.amountDue(id), 11);
        final paid = await main.collect(id,
            post: () => sellShown(main, {burger: 1, salad: 2}));
        expect(paid.status, TableSettleStatus.success, reason: main.saleError);
        expect(await m.tableStatus(0), 'paid');
      });

      // ── H4 ────────────────────────────────────────────────────────────────

      test('H4 two dishes of 5.000, the first billed: it cannot be taken off, so '
          'the second is not left unbilled on a paid table', () async {
        final gid = await wireA.serve(1, {burger: 1, kebab: 1}, taxed: false);
        expect(await wireA.collect(gid, {burger: 1}, taxed: false), 'paid');

        final cut = await wireA
            .cart(gid, {kebab: 1}, base: {burger: 1, kebab: 1});
        final closed = await wireA.run(TableOp.close, {'orderGid': gid});

        expect((cut.status, cut.code),
            (409, TableErrorCode.transitionRejected.wire),
            reason: '$cut');
        expect(closed.status, 409, reason: '$closed');
        final order = await m.order(gid);
        expect(await productsOn(order.id),
            unorderedEquals([burger.id, kebab.id]));

        // The unbilled one may still go, and the rest is collected as before.
        expect(await wireA.collect(gid, {kebab: 1}, taxed: false), 'paid');
        final done = await wireA.run(TableOp.close, {'orderGid': gid});
        expect(done.status, 200, reason: '$done');
      });

      test('H4 the unbilled dish may be taken off after a part was paid',
          () async {
        final gid = await wireA.serve(1, {burger: 2, salad: 1}, taxed: false);
        expect(await wireA.collect(gid, {burger: 1}, taxed: false), 'paid');

        final cut = await wireA
            .cart(gid, {burger: 1}, base: {burger: 2, salad: 1});

        expect(cut.status, 200, reason: '$cut');
        final done = await wireA.run(TableOp.close, {'orderGid': gid});
        expect(done.status, 200, reason: '$done');
      });

      test('H4 the main cannot clear a table that was partly billed', () async {
        final gid = await wireA.serve(1, {burger: 1, kebab: 1}, taxed: false);
        expect(await wireA.collect(gid, {burger: 1}, taxed: false), 'paid');
        final id = (await m.order(gid)).id;
        final main = await onMain();

        await expectLater(
            main.providers
                .read(restaurantRepositoryProvider)
                .clearTableOrderItems(id),
            throwsA(isA<TableTransitionException>()));

        expect(await productsOn(id), hasLength(2));
      });

      // ── H5 ────────────────────────────────────────────────────────────────

      test('H5 a line of price 0 makes the order owe nothing: it does not close, '
          'and it can be cancelled', () async {
        final gid = await wireA.open(2);
        final free = await wireA.cart(gid, {Dish(steak.id, steak.gid, 0): 1});
        expect(free.status, 200, reason: '$free');

        final closed = await wireA.run(TableOp.close, {'orderGid': gid});

        expect((closed.status, closed.code),
            (409, TableErrorCode.transitionRejected.wire),
            reason: '$closed');
        expect((await m.order(gid)).status, 'open');
        final cancelled = await wireA.run(TableOp.cancel, {'orderGid': gid});
        expect(cancelled.status, 200, reason: '$cancelled');
      });

      test('N9 a paid table with a line of price 0 closes, and the free line '
          'leaves a note for review', () async {
        final free = Dish(water.id, water.gid, 0);
        final gid = await wireA.serve(2, {burger: 1, free: 2}, taxed: false);
        expect(await wireA.collect(gid, {burger: 1}, taxed: false), 'paid');

        final closed = await wireA.run(TableOp.close, {'orderGid': gid});

        expect(closed.status, 200, reason: '$closed');
        final id = (await m.order(gid)).id;
        final notes = (await t.host.select(t.host.activityLogs).get()).where(
            (l) =>
                l.action == 'table_payment_reconcile_needed' &&
                l.description.contains('#$id'));
        expect(notes, hasLength(1));
      });

      test('H5 a user limited to 10% cannot give 100%, and an order somebody '
          'else gave 100% does not close unbilled', () async {
        final cashier = t.fleet.userIds['cashier']!;
        Future<void> limit(double? percent) => (t.host.update(t.host.users)
              ..where((u) => u.id.equals(cashier)))
            .write(UsersCompanion(maxDiscountPercent: Value(percent)));
        final gid = await wireA.serve(2, {steak: 1}, taxed: false);
        Future<ApiResp> discount(String type, double value) => wireA.run(
            TableOp.discount, {'orderGid': gid},
            body: {'type': type, 'value': value});
        await limit(10);
        addTearDown(() => limit(null));

        final all = await discount('percent', 100);
        final most = await discount('amount', 1.5);
        final fair = await discount('percent', 10);

        expect((all.status, most.status, fair.status), (409, 409, 200),
            reason: '$all\n$most\n$fair');
        expect(await TableSessionService(t.host)
            .amountDue((await m.order(gid)).id), 9);

        await limit(null);
        expect((await discount('percent', 100)).status, 200);
        final closed = await wireA.run(TableOp.close, {'orderGid': gid});
        expect(closed.status, 409, reason: '$closed');
        expect((await m.order(gid)).status, 'open');
      });

      // ── H6 ────────────────────────────────────────────────────────────────

      test('H6 a hold of 10.000 for a steak and an invoice of 10 waters: '
          'refused, and the steak is still owed', () async {
        final gid = await wireA.serve(3, {steak: 1}, taxed: false);
        final before = await m.books();

        final sold = await wireA.collect(gid, {water: 10}, taxed: false);

        expect(sold, TableErrorCode.orderChanged.wire);
        expect((await m.books()).since(before), Books.nothing);
        expect(await wireA.collect(gid, {steak: 1}, taxed: false), 'paid');
      });

      test('H6 a branch swaps the steak for 10 waters while the main\'s payment '
          'sheet is open: no invoice for the steak', () async {
        final gid = await wireA.serve(3, {steak: 1}, taxed: false);
        final id = (await m.order(gid)).id;
        final main = await onMain();
        final screen = await openScreen(main, id);
        await main.providers
            .read(tableKitchenDispatchProvider)
            .syncOrderToCart(id, screen);
        final before = await m.books();
        final swapped =
            await wireA.cart(gid, {water: 10}, base: {steak: 1});
        expect(swapped.status, 200, reason: '$swapped');

        final outcome =
            await main.collect(id, post: () => sellShown(main, {steak: 1}));

        expect(outcome.status, TableSettleStatus.aborted);
        expect((await m.books()).since(before), Books.nothing);
        expect(await main.session.pendingReservations(id), isEmpty);
      });

      test('H6 the screen says what it filled its cart from: a swap is refused '
          'by name before the invoice is tried', () async {
        final gid = await wireA.serve(3, {steak: 1}, taxed: false);
        final id = (await m.order(gid)).id;
        final main = await onMain();
        final shown = await t.host.getTableOrderItems(id);
        final swapped =
            await wireA.cart(gid, {water: 10}, base: {steak: 1});
        expect(swapped.status, 200, reason: '$swapped');
        var posted = false;

        final outcome = await main.checkout.settleFull(
            orderId: id,
            amount: 10,
            userId: 1,
            userName: 'main',
            shown: shown,
            postInvoice: () async {
              posted = true;
              return null;
            });

        expect((outcome.status, outcome.message),
            (TableSettleStatus.rejected, TableErrorCode.orderChanged.message));
        expect(posted, isFalse);
        expect(await main.session.pendingReservations(id), isEmpty);
        expect(await main.session.amountDue(id), 10);
      });

      test('H6 the last payment bills every dish that is left', () async {
        // 5.000 + 5.000: two burgers cost what a burger and a kebab do.
        final gid = await wireA.serve(3, {burger: 2, kebab: 1}, taxed: false);
        expect(await wireA.collect(gid, {burger: 1}, taxed: false), 'paid');
        expect(await wireA.collect(gid, {burger: 2}, taxed: false),
            TableErrorCode.orderChanged.wire);
        expect(await wireA.collect(gid, {burger: 1, kebab: 1}, taxed: false),
            'paid');
      });

      // ── A10 / A12 ─────────────────────────────────────────────────────────

      test('A10 a user of branch 2 neither sees nor touches the 40.000 open in '
          'branch 1\'s hall', () async {
        // The hall is branch 1's: its invoices say so.
        final paid = await wireA.serve(4, {water: 1}, taxed: false);
        expect(await wireA.collect(paid, {water: 1}, taxed: false), 'paid');
        final gid = await wireA.serve(5, {feast: 1}, taxed: false);
        final sent = await wireA.cart(gid, {feast: 1, water: 1},
            base: {feast: 1}, kitchen: true);
        expect(sent.status, 200, reason: '$sent');
        final cart = TableCartResult.fromJson(sent.json);
        final other = t.seed.tableGids[4];
        final hold = newPaymentGid();
        expect((await wireA.hold(gid, {hold: 1})).status, 200);
        final rows = await TableFleet.branchTableRows(t.host);

        final live = TableLiveSnapshot.fromJson((await wireB2.run(
                TableOp.live, const {}))
            .json);
        final params = {
          'tableGid': t.seed.tableGids[0],
          'orderGid': gid,
          'itemGid': cart.order.items.first.gid,
          'paymentGid': hold,
          'workOrderGid': cart.tickets.first.workOrderGid,
        };
        final bodies = <TableOp, Object>{
          TableOp.open: {'guestCount': 2},
          TableOp.openOnPaid: {'guestCount': 2},
          TableOp.setStatus: {'status': 'out_of_service'},
          TableOp.cart: {
            'base': const <Object>[],
            'lines': const <Object>[],
            'sendToKitchen': false,
          },
          TableOp.discount: {'type': 'percent', 'value': 5},
          TableOp.tax: {'enabled': true},
          TableOp.itemNotes: {'notes': 'x'},
          TableOp.transfer: {'toTableGid': other},
          TableOp.merge: {'targetOrderGid': paid},
          TableOp.reservePayment: {
            'parts': [
              {'paymentGid': newPaymentGid(), 'amount': 1},
            ],
          },
          TableOp.releasePayment: {'reason': 'x'},
          TableOp.confirmPayment: {'invoiceGlobalId': 'x'},
          TableOp.resolvePayment: {'reason': 'x'},
          TableOp.workOrderStatus: {'status': 'ready'},
          TableOp.guests: {'guestCount': 3},
          TableOp.book: {
            'guestName': 'x',
            'startsAt': DateTime(2030).toIso8601String(),
            'endsAt': DateTime(2030, 1, 1, 2).toIso8601String(),
            'guestCount': 2,
          },
        };
        final answers = <TableOp, ApiResp>{
          for (final op in const [
            TableOp.open, TableOp.openOnPaid, TableOp.setStatus, TableOp.cart, //
            TableOp.discardEmptyOrder, TableOp.discount, TableOp.tax,
            TableOp.itemNotes, TableOp.billRequest, TableOp.transfer,
            TableOp.merge, TableOp.cancel, TableOp.close,
            TableOp.reservePayment, TableOp.paymentStatus,
            TableOp.releasePayment, TableOp.confirmPayment,
            TableOp.resolvePayment, TableOp.workOrderStatus, TableOp.reprint,
            TableOp.guests,
          ])
            op: await wireB2.run(op, params, body: bodies[op] ?? const {}),
        };

        expect(live.orders, isEmpty);
        expect(live.tables, isEmpty);
        expect(live.sections, isEmpty);
        for (final e in answers.entries) {
          expect((e.value.status, e.value.code),
              (403, TableErrorCode.permissionDenied.wire),
              reason: '${e.key.name}: ${e.value}');
        }
        expect(await TableFleet.branchTableRows(t.host), rows);

        // Branch 1 works on as it did.
        expect((await wireA.release(hold)).status, 200);
        final mine = TableLiveSnapshot.fromJson(
            (await wireA.run(TableOp.live, const {})).json);
        expect([for (final o in mine.orders) o.gid], contains(gid));
      });

      test('A12 the report of branch 2 leaves out the open order in branch 1\'s '
          'hall; the report of branch 1 keeps it', () async {
        final paid = await wireA.serve(4, {water: 1}, taxed: false);
        expect(await wireA.collect(paid, {water: 1}, taxed: false), 'paid');
        final gid = await wireA.serve(5, {feast: 1}, taxed: false);
        final id = (await m.order(gid)).id;
        Future<Iterable<int>> seen(Set<int>? branches) async =>
            (await t.host.getTableOrdersForReport(
                    from: DateTime.now().subtract(const Duration(days: 1)),
                    to: DateTime.now().add(const Duration(days: 1)),
                    allowedBranchIds: branches))
                .map((o) => o.id);

        expect(await seen({t.fleet.branch2}), isNot(contains(id)));
        expect(await seen({t.fleet.branch1}), contains(id));
        expect(await seen(null), contains(id));
      });

      test('A10 a hall both branches bill stays open to both', () async {
        final shared = await t.host.createSection('مشترك');
        final table = await t.host.createTable(name: 'S1', sectionId: shared);
        final tableGid = (await (t.host.select(t.host.restaurantTables)
                  ..where((r) => r.id.equals(table)))
                .getSingle())
            .globalId!;
        final warehouse2 = await t.host.into(t.host.warehouses).insert(
            WarehousesCompanion.insert(
                name: 'B2 store', branchId: Value(t.fleet.branch2)));
        Future<void> billed(String number, int branch, int warehouse) async {
          final order = await t.host.into(t.host.tableOrders).insert(
              TableOrdersCompanion.insert(
                  tableId: table,
                  status: const Value('closed'),
                  total: const Value(0),
                  globalId: Value('order-$number')));
          final invoice = await t.host.into(t.host.salesInvoices).insert(
              SalesInvoicesCompanion.insert(
                  invoiceNumber: number,
                  warehouseId: warehouse,
                  userId: 1,
                  saleType: const Value(kTableSaleType),
                  branchId: Value(branch),
                  invoiceDate: DateTime.now()));
          await t.host.into(t.host.tableOrderPayments).insert(
              TableOrderPaymentsCompanion.insert(
                  tableOrderId: order, amount: 0, invoiceId: Value(invoice)));
        }

        await billed('SHARED-1', t.fleet.branch1, m.warehouse);
        await billed('SHARED-2', t.fleet.branch2, warehouse2);

        final opened = await wireB2.run(TableOp.open, {'tableGid': tableGid},
            body: {'guestCount': 2});
        expect(opened.status, 200, reason: '$opened');
        final gid = TableCommandResult.fromJson(opened.json).orderGid!;
        final cancelled = await wireA.run(TableOp.cancel, {'orderGid': gid});
        expect(cancelled.status, 200, reason: '$cancelled');
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
