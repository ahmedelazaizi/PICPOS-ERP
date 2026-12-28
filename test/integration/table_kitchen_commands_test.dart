// The table cart and the kitchen on the main (`TableKitchenCommands`), on SQLite
// and on PostgreSQL (two connections = two real writers), with a fake printer.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 5))
library;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/line_config.dart';
import 'package:picpos_erp/services/printing/pdf_compute_helper.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_command_service.dart';
import 'package:picpos_erp/services/tables_net/table_kitchen_commands.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../pg_e2e/pg_world.dart' show extraPg, rawPg;
import '../support/fleet_harness.dart';

Matcher _refused(TableErrorCode code) =>
    throwsA(isA<TableApiException>().having((e) => e.code, 'code', code));

/// `{dish index: quantity}`.
typedef _Cart = Map<int, double>;

void _suite(FleetEngine engine) {
  late AppDatabase db, other;
  late TableKitchenCommands host, peer;
  late TableCommandService tables;
  late RestaurantSeed seed;
  late TableActor actor;
  late int invoice;
  final broadcasts = <List<String>>[];
  final printed = <KitchenTicketPrintJob>[];

  String k() => newTableCommandKey();

  setUpAll(() async {
    if (engine == FleetEngine.postgres) {
      final admin = await rawPg();
      await admin.execute('DROP SCHEMA public CASCADE');
      await admin.execute('CREATE SCHEMA public');
      await admin.close();
      db = extraPg();
      await db.customSelect('SELECT 1').get();
      other = extraPg();
      await other.customSelect('SELECT 1').get();
    } else {
      db = other = AppDatabase.forTesting();
    }
    host = TableKitchenCommands(db, onCommitted: broadcasts.add);
    peer = TableKitchenCommands(other);
    tables = TableCommandService(db);
    seed = await RestaurantSeed.apply(db);
    final role =
        await db.into(db.roles).insert(RolesCompanion.insert(name: 'kit'));
    final user = await db.createUser(
        username: 'kit', password: 'pw', displayName: 'نادل', roleId: role);
    actor = TableActor(
        userId: user,
        userName: 'نادل',
        origin: TableOrigin.branch,
        canCancelSent: true);
    final warehouse = await db
        .into(db.warehouses)
        .insert(WarehousesCompanion.insert(name: 'kit'));
    invoice = await db.into(db.salesInvoices).insert(
        SalesInvoicesCompanion.insert(
            invoiceNumber: 'KIT-1',
            warehouseId: warehouse,
            userId: user,
            invoiceDate: DateTime.now()));
  });

  tearDownAll(() async {
    await db.close();
    if (!identical(db, other)) await other.close();
  });

  setUp(() async {
    await db.customStatement("UPDATE table_orders SET status = 'cancelled' "
        "WHERE status IN ('open', 'bill_requested')");
    for (final id in seed.tableIds) {
      await db.updateTableStatus(id, 'available');
    }
    debugKitchenTicketPrinter = (job) async => printed.add(job);
    broadcasts.clear();
    printed.clear();
  });
  tearDown(() => debugKitchenTicketPrinter = null);

  Future<TableOrderView> open([int table = 0]) async => (await tables.open(
          actor,
          OpenTableCommand(
              idempotencyKey: k(),
              tableGid: seed.tableGids[table],
              guestCount: 2)))
      .orders
      .single;

  SubmitTableCartCommand cart(String orderGid, _Cart base, _Cart lines,
          {bool send = true, String? key, String? note, String? orderNote}) =>
      SubmitTableCartCommand(
        idempotencyKey: key ?? k(),
        orderGid: orderGid,
        base: {for (final e in base.entries) seed.productIds[e.key]: e.value},
        lines: [
          for (final e in lines.entries)
            TableCartLine(
              productId: seed.productIds[e.key],
              productName: 'Dish ${e.key}',
              quantity: e.value,
              unitPrice: RestaurantSeed.prices[e.key],
              note: note,
            ),
        ],
        sendToKitchen: send,
        orderNote: orderNote,
      );

  Future<TableOrderView> view(String gid) async => (await tables.live(actor,
          alsoOrderGids: [gid]))
      .orders
      .singleWhere((o) => o.gid == gid);

  /// A dish ordered with a note and again without it is two rows of the order.
  _Cart dishes(TableOrderView o) => sumLines([
        for (final i in o.items)
          (seed.productIds.indexOf(i.productId), i.quantity),
      ]);

  Future<List<WorkOrder>> ticketsOf(TableOrderView o) =>
      (db.select(db.workOrders)
            ..where((w) => w.tableOrderId.equals(o.id))
            ..orderBy([(w) => OrderingTerm.asc(w.id)]))
          .get();

  Future<Object> attempt(Future<Object> Function() run) async {
    try {
      return await run();
    } on TableApiException catch (e) {
      return e.code;
    }
  }

  test('four dishes of two sections: two tickets; one more dish: one ticket '
      'with the increase only', () async {
    final o = await open();
    final first = await host.submitCart(
        actor,
        cart(o.gid, {}, {0: 1, 1: 2, 2: 1, 3: 1},
            note: 'بلا بصل', orderNote: 'حساسية مكسرات'));

    expect(first.tickets.map((t) => t.station), RestaurantSeed.stations);
    expect(first.tickets.map((t) => t.orderNumber).toSet(), hasLength(2));
    expect(first.allPrinted, isTrue);
    expect(first.order.total, 45);
    expect([
      for (final job in printed)
        [for (final l in job.lines) '${l.name} ${l.quantity} ${l.note}'],
    ], [
      ['Dish 0 1.0 بلا بصل', 'Dish 1 2.0 بلا بصل'],
      ['Dish 2 1.0 بلا بصل', 'Dish 3 1.0 بلا بصل'],
    ]);
    expect(printed.first.tableName, 'T1');
    expect(printed.first.categoryName, 'Fleet category 0');
    expect(printed.first.orderNote, 'حساسية مكسرات');
    expect(broadcasts, [kTableNetTables]);

    printed.clear();
    final second = await host.submitCart(
        actor,
        cart(o.gid, {0: 1, 1: 2, 2: 1, 3: 1}, {0: 1, 1: 2, 2: 3, 3: 1}));

    expect(second.tickets.single.station, RestaurantSeed.stations[1]);
    expect(printed.single.lines.single,
        (name: 'Dish 2', quantity: 2.0, note: 'زيادة'));
    expect(dishes(second.order), {0: 1.0, 1: 2.0, 2: 3.0, 3: 1.0});
    expect(second.order.total, 49);
    expect([
      for (final i in second.order.items)
        if (i.productId == seed.productIds[2]) (i.quantity, i.notes),
    ], [
      (1.0, 'بلا بصل'),
      (2.0, null),
    ]);
    expect(await ticketsOf(o), hasLength(3));
    final log = await (db.select(db.activityLogs)
          ..where((l) => l.action.equals('send_to_kitchen'))
          ..orderBy([(l) => OrderingTerm.desc(l.id)])
          ..limit(1))
        .getSingle();
    expect((log.userId, log.entityId), (actor.userId, seed.tableIds[0]));
  });

  test('a printer that throws: that ticket is printed:false, and stays on the '
      'kitchen screen', () async {
    debugKitchenTicketPrinter = (job) async {
      if (job.ticket.station == RestaurantSeed.stations[0]) {
        throw StateError('SocketException 10.0.0.9');
      }
      printed.add(job);
    };
    final o = await open();
    final command = cart(o.gid, {}, {0: 1, 2: 1});

    final result = await host.submitCart(actor, command);

    expect(result.tickets.map((t) => t.printed), [false, true]);
    expect(result.allPrinted, isFalse);
    expect(result.tickets.first.printError, isNotEmpty);
    expect(result.tickets.first.printError, isNot(contains('10.0.0.9')));
    expect((await ticketsOf(o)).map((w) => w.status), ['pending', 'pending']);
    // The stored result says the same: a repeat does not claim success.
    expect((await peer.submitCart(actor, command)).toJson(), result.toJson());
    final log = await (db.select(db.activityLogs)
          ..where((l) => l.action.equals('kitchen_print_failed'))
          ..orderBy([(l) => OrderingTerm.desc(l.id)])
          ..limit(1))
        .getSingle();
    expect(log.description, contains(result.tickets.first.orderNumber));
  });

  test('the same key again: the stored result, no new ticket, no new print',
      () async {
    final o = await open();
    final command = cart(o.gid, {}, {0: 2, 2: 1});
    final first = await host.submitCart(actor, command);

    final again = await peer.submitCart(actor, command);

    expect(again.toJson(), first.toJson());
    expect(again.allPrinted, isTrue);
    expect(await ticketsOf(o), hasLength(2));
    expect(printed, hasLength(2));
    expect(broadcasts, hasLength(1));
    await expectLater(
        host.submitCart(
            actor, cart(o.gid, {}, {0: 3}, key: command.idempotencyKey)),
        _refused(TableErrorCode.idempotencyKeyReused));
  });

  test('the same key while the first is still printing, x20: one print, equal '
      'replies', () async {
    debugKitchenTicketPrinter = (job) async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      printed.add(job);
    };
    for (var i = 0; i < 20; i++) {
      final o = await open();
      printed.clear();
      final command = cart(o.gid, {}, {0: 1});
      final [a, b] = await Future.wait(
          [host.submitCart(actor, command), peer.submitCart(actor, command)]);
      expect(a.toJson(), b.toJson(), reason: 'round $i');
      expect(a.allPrinted, isTrue, reason: 'round $i');
      expect(printed, hasLength(1), reason: 'round $i');
      expect(await ticketsOf(o), hasLength(1), reason: 'round $i');
      await tables.cancel(
          actor, CancelOrderCommand(idempotencyKey: k(), orderGid: o.gid));
    }
  });

  test('a cart while a payment is pending: 409, nothing written or printed',
      () async {
    final o = await open();
    await host.submitCart(actor, cart(o.gid, {}, {0: 2}));
    printed.clear();
    final session = TableSessionService(db);
    final held = await session.reservePayment(orderId: o.id, amount: 20);
    final command = cart(o.gid, {0: 2}, {0: 2, 2: 1});

    await expectLater(
        host.submitCart(actor, command),
        throwsA(isA<TableApiException>()
            .having((e) => e.code, 'code', TableErrorCode.paymentInProgress)
            .having((e) => e.code.status, 'status', 409)));

    expect(dishes(await view(o.gid)), {0: 2.0});
    expect(await ticketsOf(o), hasLength(1));
    expect(printed, isEmpty);
    // Released: the very same command (same key) goes through.
    await session.releaseReservation(reservationId: held, reason: 'test');
    expect((await host.submitCart(actor, command)).tickets, hasLength(1));
  });

  test('an addition against a hold of the whole bill, x30: the loser gets its '
      'wire code', () async {
    final session = TableSessionService(other);
    for (var i = 0; i < 30; i++) {
      final o = await open();
      await host.submitCart(actor, cart(o.gid, {}, {0: 2}, send: false));
      Object? holdError;
      int? held;
      final results = await Future.wait<Object?>([
        attempt(() => host.submitCart(
            actor, cart(o.gid, {0: 2}, {0: 2, 2: 1}, send: false))),
        () async {
          try {
            held = await session.reservePayment(orderId: o.id, amount: 20);
          } catch (e) {
            holdError = e;
          }
          return null;
        }(),
      ]);
      expect(holdError, isNull, reason: 'round $i');
      final now = await view(o.gid);
      if (results.first is TableCartResult) {
        expect(now.total, 22, reason: 'round $i');
      } else {
        expect(results.first, TableErrorCode.paymentInProgress,
            reason: 'round $i');
        expect(now.total, 20, reason: 'round $i');
      }
      await session.releaseReservation(reservationId: held!, reason: 'test');
      await tables.cancel(
          actor, CancelOrderCommand(idempotencyKey: k(), orderGid: o.gid));
    }
  });

  test("a stale cart never deletes another device's item", () async {
    final o = await open();
    await host.submitCart(actor, cart(o.gid, {}, {0: 1}));
    await peer.submitCart(actor, cart(o.gid, {0: 1}, {0: 1, 2: 1}));
    printed.clear();

    await expectLater(host.submitCart(actor, cart(o.gid, {0: 1}, {0: 4})),
        _refused(TableErrorCode.orderChanged));

    expect(dishes(await view(o.gid)), {0: 1.0, 2: 1.0});
    expect(printed, isEmpty);
  });

  test('two devices add from the same cart, x30: one wins, the other must '
      'reload', () async {
    for (var i = 0; i < 30; i++) {
      final o = await open();
      printed.clear();
      final results = await Future.wait([
        attempt(() => host.submitCart(actor, cart(o.gid, {}, {0: 1}))),
        attempt(() => peer.submitCart(actor, cart(o.gid, {}, {2: 1}))),
      ]);
      expect(results.whereType<TableCartResult>(), hasLength(1),
          reason: 'round $i: $results');
      expect(results, contains(TableErrorCode.orderChanged),
          reason: 'round $i');
      expect((await view(o.gid)).items, hasLength(1), reason: 'round $i');
      expect(printed, hasLength(1), reason: 'round $i');
      await tables.cancel(
          actor, CancelOrderCommand(idempotencyKey: k(), orderGid: o.gid));
    }
  });

  test('reducing below what was paid is refused as a whole', () async {
    final o = await open();
    await host.submitCart(actor, cart(o.gid, {}, {0: 2, 2: 1}));
    await TableSessionService(db)
        .recordPayment(orderId: o.id, invoiceId: invoice, amount: 15);
    printed.clear();

    await expectLater(
        host.submitCart(actor, cart(o.gid, {0: 2, 2: 1}, {0: 1, 2: 1})),
        _refused(TableErrorCode.totalBelowPaid));
    expect(dishes(await view(o.gid)), {0: 2.0, 2: 1.0});
    expect(await ticketsOf(o), hasLength(2));
    expect(printed, isEmpty);

    // Down to 20 of 15 paid: allowed.
    final ok =
        await host.submitCart(actor, cart(o.gid, {0: 2, 2: 1}, {0: 2}));
    expect(ok.order.total, 20);
  });

  test('a fully paid table takes no more items on the same order', () async {
    final o = await open();
    await host.submitCart(actor, cart(o.gid, {}, {0: 2}));
    await TableSessionService(db)
        .recordPayment(orderId: o.id, invoiceId: invoice, amount: 20);

    await expectLater(
        host.submitCart(actor, cart(o.gid, {0: 2}, {0: 2, 2: 1})),
        _refused(TableErrorCode.transitionRejected));
    expect((await view(o.gid)).total, 20);
  });

  test('what was sent and then removed prints a cancel ticket', () async {
    final o = await open();
    await host.submitCart(actor, cart(o.gid, {}, {0: 3, 2: 1}));
    printed.clear();

    final result =
        await host.submitCart(actor, cart(o.gid, {0: 3, 2: 1}, {0: 1}));

    expect(result.tickets.map((t) => t.isCancel), [true, true]);
    expect([
      for (final job in printed) (job.lines.single.quantity, job.lines.single.note),
    ], [
      (2.0, 'إلغاء'),
      (1.0, 'إلغاء'),
    ]);
    expect(printed.last.lines.single.name, 'Fleet dish 2');
    expect(dishes(result.order), {0: 1.0});
    expect(result.order.kitchenSent.single.quantity, 1);
  });

  for (final origin in [TableOrigin.branch, TableOrigin.phone]) {
    test('without tables_cancel a ${origin.name} cannot take back what the '
        'kitchen has, so it cannot wipe the order either', () async {
      final waiter = TableActor(
          userId: actor.userId, userName: 'نادل', origin: origin);
      final refusal = throwsA(isA<TableApiException>()
          .having((e) => e.code, 'code', TableErrorCode.permissionDenied)
          .having((e) => e.permission, 'permission', 'tables_cancel')
          .having((e) => e.message, 'message', contains('المطبخ')));
      final o = await open();
      await host.submitCart(waiter, cart(o.gid, {}, {0: 3, 2: 1}));

      for (final lines in <_Cart>[{}, {0: 3}, {0: 2, 2: 1}]) {
        for (final send in [true, false]) {
          await expectLater(
              host.submitCart(
                  waiter, cart(o.gid, {0: 3, 2: 1}, lines, send: send)),
              refusal,
              reason: '$lines send=$send');
        }
      }
      expect(dishes(await view(o.gid)), {0: 3.0, 2: 1.0});
      expect((await ticketsOf(o)).where((w) => w.orderNumber.startsWith('XL')),
          isEmpty);
      await expectLater(
          tables.discardEmptyOrder(
              waiter,
              DiscardEmptyOrderCommand(
                  idempotencyKey: k(), orderGid: o.gid)),
          _refused(TableErrorCode.transitionRejected));

      // Adding, and dropping what was never sent, are the waiter's own.
      await host.submitCart(waiter,
          cart(o.gid, {0: 3, 2: 1}, {0: 4, 1: 2, 2: 1}, send: false));
      await host.submitCart(waiter,
          cart(o.gid, {0: 4, 1: 2, 2: 1}, {0: 3, 2: 1}, send: false));
      // What a manager took off does not hold the next waiter back.
      await host.submitCart(
          actor, cart(o.gid, {0: 3, 2: 1}, {0: 2, 2: 1}, send: false));
      final after = await host.submitCart(
          waiter, cart(o.gid, {0: 2, 2: 1}, {0: 2, 1: 1, 2: 1}));
      expect(dishes(after.order), {0: 2.0, 1: 1.0, 2: 1.0});
      // The main's own screen has asked for the permission before it sends.
      await host.submitCart(
          TableActor(
              userId: actor.userId, userName: 'u', origin: TableOrigin.host),
          cart(o.gid, {0: 2, 1: 1, 2: 1}, {1: 1}));
    });
  }

  test('saving without sending creates no ticket; sending later sends it all',
      () async {
    final o = await open();
    // The screen was left with an empty cart: the table looks free.
    await db.updateTableStatus(seed.tableIds[0], 'available');

    final saved =
        await host.submitCart(actor, cart(o.gid, {}, {0: 1}, send: false));
    expect(saved.tickets, isEmpty);
    expect(saved.order.items.single.quantity, 1);
    expect(printed, isEmpty);
    final table = (await tables.live(actor))
        .tables
        .singleWhere((t) => t.gid == seed.tableGids[0]);
    expect(table.status, 'occupied');

    final sent = await host.submitCart(actor, cart(o.gid, {0: 1}, {0: 1}));
    expect(sent.tickets, hasLength(1));
    final nothingNew =
        await host.submitCart(actor, cart(o.gid, {0: 1}, {0: 1}));
    expect(nothingNew.tickets, isEmpty);
    expect(printed, hasLength(1));
  });

  test("the main's gid and, for a phone, the main's price decide the line",
      () async {
    SubmitTableCartCommand forged(String orderGid, String? gid) =>
        SubmitTableCartCommand(
          idempotencyKey: k(),
          orderGid: orderGid,
          base: const {},
          lines: [
            TableCartLine(
              productId: seed.productIds[3],
              productGid: gid,
              productName: 'forged',
              quantity: 1,
              unitPrice: 0.5,
              taxRate: 9,
            ),
          ],
          sendToKitchen: true,
        );
    final phone = TableActor(
        userId: actor.userId, userName: 'نادل', origin: TableOrigin.phone);

    final o = await open();
    final item =
        (await host.submitCart(phone, forged(o.gid, seed.productGids[1])))
            .order
            .items
            .single;
    expect(item.productId, seed.productIds[1]);
    expect((item.unitPrice, item.taxRate), (RestaurantSeed.prices[1], 0));
    expect(printed.single.lines.single.name, 'Fleet dish 1');

    final p = await open(1);
    final branch = await host.submitCart(actor, forged(p.gid, null));
    expect(branch.order.items.single.unitPrice, 0.5);

    final q = await open(2);
    await expectLater(host.submitCart(actor, forged(q.gid, 'no-such-product')),
        _refused(TableErrorCode.validationFailed));
  });

  test('a closed order and an unknown order are refused', () async {
    final o = await open();
    await tables.cancel(
        actor, CancelOrderCommand(idempotencyKey: k(), orderGid: o.gid));

    await expectLater(host.submitCart(actor, cart(o.gid, {}, {0: 1})),
        _refused(TableErrorCode.transitionRejected));
    await expectLater(host.submitCart(actor, cart('no-such-order', {}, {0: 1})),
        _refused(TableErrorCode.notFound));
  });

  test('reprint: the same sheet once per key, no new ticket', () async {
    debugKitchenTicketPrinter = (_) async => throw StateError('off');
    final o = await open();
    final failed = (await host.submitCart(
            actor, cart(o.gid, {}, {0: 2}, note: 'حار', orderNote: 'مستعجل')))
        .tickets
        .single;
    ReprintWorkOrderCommand again([String? gid]) => ReprintWorkOrderCommand(
        idempotencyKey: k(), workOrderGid: gid ?? failed.workOrderGid);

    final stillOff = await host.reprint(actor, again());
    expect(stillOff.printed, isFalse);
    expect(stillOff.printError, isNotEmpty);

    debugKitchenTicketPrinter = (job) async => printed.add(job);
    broadcasts.clear();
    final command = again();
    final ok = await host.reprint(actor, command);
    expect((ok.printed, ok.workOrderGid, ok.orderNumber),
        (true, failed.workOrderGid, failed.orderNumber));
    expect((await peer.reprint(actor, command)).toJson(), ok.toJson());
    expect(printed.single.lines.single,
        (name: 'Dish 0', quantity: 2.0, note: 'حار'));
    expect(printed.single.orderNote, 'مستعجل');
    expect(await ticketsOf(o), hasLength(1));
    expect(broadcasts, isEmpty);
    await expectLater(host.reprint(actor, again('no-such-ticket')),
        _refused(TableErrorCode.notFound));
  });

  test('ticket status: the lifecycle, under the name of who pressed', () async {
    final o = await open();
    final gid = (await host.submitCart(actor, cart(o.gid, {}, {0: 1})))
        .tickets
        .single
        .workOrderGid;
    SetWorkOrderStatusCommand to(String status) => SetWorkOrderStatusCommand(
        idempotencyKey: k(), workOrderGid: gid, status: status);
    broadcasts.clear();

    await expectLater(host.setStatus(actor, to('served')),
        _refused(TableErrorCode.transitionRejected));
    await expectLater(host.setStatus(actor, to('burnt')),
        _refused(TableErrorCode.validationFailed));
    for (final status in ['preparing', 'ready', 'served']) {
      expect((await host.setStatus(actor, to(status))).status, status);
    }
    expect((await ticketsOf(o)).single.status, 'served');
    expect(broadcasts, hasLength(3));
    final log = await (db.select(db.activityLogs)
          ..where((l) => l.action.equals('kitchen_order_status_changed'))
          ..orderBy([(l) => OrderingTerm.desc(l.id)])
          ..limit(1))
        .getSingle();
    expect((log.userId, log.userName), (actor.userId, 'نادل'));
  });

  test('two screens move one ticket two ways, x30: one wins', () async {
    for (var i = 0; i < 30; i++) {
      final o = await open();
      final gid = (await host.submitCart(actor, cart(o.gid, {}, {0: 1})))
          .tickets
          .single
          .workOrderGid;
      SetWorkOrderStatusCommand to(String status) => SetWorkOrderStatusCommand(
          idempotencyKey: k(), workOrderGid: gid, status: status);
      await host.setStatus(actor, to('preparing'));

      final results = await Future.wait([
        attempt(() => host.setStatus(actor, to('ready'))),
        attempt(() => peer.setStatus(actor, to('ready'))),
      ]);

      expect(results.whereType<WorkOrderState>(), hasLength(1),
          reason: 'round $i: $results');
      expect(results, contains(TableErrorCode.transitionRejected),
          reason: 'round $i');
      await tables.cancel(
          actor, CancelOrderCommand(idempotencyKey: k(), orderGid: o.gid));
    }
  });

  group('the real printer', () {
    const channel = MethodChannel('net.nfet.printing');
    final sheets = <String>[];
    var dialogs = 0;
    var accepts = true;

    setUp(() async {
      debugKitchenTicketPrinter = null;
      sheets.clear();
      dialogs = 0;
      accepts = true;
      await db.customStatement('DELETE FROM printers');
      PdfComputeHelper.nativeLayoutOverride = (_, _) async {
        dialogs++;
        return true;
      };
      PdfComputeHelper.directPrintOverride = (printer, _) async {
        sheets.add(printer.name);
        return accepts;
      };
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              channel,
              (call) async => call.method == 'listPrinters'
                  ? [
                      {'url': 'q://office', 'name': 'Office', 'default': true},
                      {'url': 'q://grill', 'name': 'Grill', 'default': false},
                    ]
                  : null);
    });
    tearDown(() {
      PdfComputeHelper.nativeLayoutOverride = null;
      PdfComputeHelper.directPrintOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    Future<KitchenTicketResult> send() async {
      final o = await open();
      return (await host.submitCart(actor, cart(o.gid, {}, {0: 1})))
          .tickets
          .single;
    }

    test('none set up, or one the main cannot see: a reason, never a dialog '
        'and never another printer', () async {
      final none = await send();
      expect(none.printed, isFalse);
      expect(none.printError, contains('لا توجد طابعة مطبخ'));

      await db.customStatement("UPDATE table_orders SET status = 'cancelled'");
      await db.updateTableStatus(seed.tableIds[0], 'available');
      await db.insertPrinter(name: 'Missing', purpose: 'kitchen');
      final missing = await send();
      expect(missing.printed, isFalse);
      expect(missing.printError, contains('Missing'));
      expect(sheets, isEmpty);
      expect(dialogs, 0);
    });

    test('it prints on the kitchen printer, and a refused job is '
        'printed:false', () async {
      await db.insertPrinter(name: 'Grill', purpose: 'kitchen');

      final ok = await send();
      expect(ok.printError, isNull);
      expect(ok.printed, isTrue);
      expect(sheets, ['Grill']);

      accepts = false;
      final refused = await host.reprint(
          actor,
          ReprintWorkOrderCommand(
              idempotencyKey: k(), workOrderGid: ok.workOrderGid));
      expect(refused.printed, isFalse);
      expect(refused.printError, contains('Grill'));
      expect(dialogs, 0);
    });
  });
}

void main() {
  bindTableFleetEnvironment();
  group('SQLite', () => _suite(FleetEngine.sqlite));
  group('PostgreSQL', () => _suite(FleetEngine.postgres),
      skip: pgFleetSkip);
}
