// Paying a table on the main: the hold (`TablePaymentCommands`) and the invoice
// that settles it inside its own transaction (`POST /api/sales`), on SQLite and
// on PostgreSQL (two connections = two real writers).
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 8))
library;

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/table_status.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_handler_base.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_payment_commands.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';
import 'package:shelf/shelf.dart';

import '../pg_e2e/pg_world.dart' show extraPg, rawPg;
import '../support/fleet_harness.dart';

Matcher _refused(TableErrorCode code) =>
    throwsA(isA<TableApiException>().having((e) => e.code, 'code', code));

typedef _Reply = ({int status, Map<String, dynamic> body});

void _suite(FleetEngine engine) {
  late AppDatabase db, other;
  late TablePaymentCommands host, peer;
  late ApiSalesHandler hostApi, peerApi;
  late RestaurantSeed seed;
  late TableActor actor;
  late int warehouse;
  final broadcasts = <List<String>>[];
  var number = 0;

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
    AuditLog.configure(ActivityLogger(db));
    await db.setSetting('pos_default_tax_rate', '0');
    await db.syncDefaultAccounts();
    await db.ensureSystemCashParties();
    host = TablePaymentCommands(db, onCommitted: broadcasts.add);
    peer = TablePaymentCommands(other);
    hostApi = ApiSalesHandler(db, {});
    peerApi = ApiSalesHandler(other, {});
    seed = await RestaurantSeed.apply(db);
    warehouse = (await db.getDefaultWarehouse())!.id;
    final role = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'pay', isSystemRole: const Value(false)));
    for (final code in const [
      PermissionCodes.salesCreate,
      PermissionCodes.salesReturnCreate,
      PermissionCodes.posPaymentCredit,
      PermissionCodes.posPaymentMultiple,
    ]) {
      final permission = await (db.select(db.permissions)
            ..where((p) => p.code.equals(code)))
          .getSingle();
      await db.addPermissionToRole(role, permission.id);
    }
    final user = await db.createUser(
        username: 'pay', password: 'pw123456', displayName: 'أمين', roleId: role);
    actor = TableActor(
        userId: user, userName: 'أمين', origin: TableOrigin.branch);
  });

  tearDownAll(() async {
    await db.close();
    if (!identical(db, other)) await other.close();
  });

  // ── the order, the hold and the invoice ───────────────────────────────────

  /// A fresh order of 20.000 (two of dish 0) on table [table].
  Future<TableOrder> order([int table = 0]) async {
    final tableId = seed.tableIds[table];
    await (db.update(db.tableOrders)
          ..where((o) =>
              o.tableId.equals(tableId) &
              o.status.isIn(kLiveTableOrderStatuses)))
        .write(const TableOrdersCompanion(status: Value('cancelled')));
    await db.updateTableStatus(tableId, 'available');
    final id = await TableSessionService(db).openTable(
        tableId: tableId,
        guestCount: 2,
        userId: actor.userId,
        userName: actor.userName);
    await db.addOrUpdateTableOrderItem(
        orderId: id,
        productId: seed.productIds[0],
        quantity: 2,
        unitPrice: RestaurantSeed.prices[0]);
    return (db.select(db.tableOrders)..where((o) => o.id.equals(id)))
        .getSingle();
  }

  ReservePaymentCommand hold(TableOrder order, Map<String, double> parts,
          {String? key}) =>
      ReservePaymentCommand(
        idempotencyKey: key ?? k(),
        orderGid: order.globalId!,
        parts: [
          for (final e in parts.entries)
            TablePaymentPart(
                paymentGid: e.key,
                amount: e.value,
                splitLabel: parts.length > 1 ? e.key : null),
        ],
      );

  ReleasePaymentCommand letGo(String gid) => ReleasePaymentCommand(
      idempotencyKey: k(), paymentGid: gid, reason: 'اختبار');

  /// A walk-in cash invoice for [quantity] of dish 0.
  Map<String, dynamic> invoice(List<String>? paymentGids,
      {double quantity = 2, String? gid, Map<String, Object?> extra = const {}}) {
    final n = ++number;
    final total = quantity * RestaurantSeed.prices[0];
    return {
      'invoiceNumber': 'PAY-$n',
      'globalId': gid ?? 'pay-gid-$n',
      'saleType': kTableSaleType,
      kSaleTablePaymentGidsField: ?paymentGids,
      'subtotal': total,
      'discount': 0,
      'tax': 0,
      'total': total,
      'paid': total,
      'paymentMethod': 'cash',
      'warehouseId': warehouse,
      'userId': actor.userId,
      'items': [
        {
          'productId': seed.productIds[0],
          'quantity': quantity,
          'unitPrice': RestaurantSeed.prices[0],
          'discount': 0,
          'total': total,
        }
      ],
      ...extra,
    };
  }

  Future<_Reply> call(Future<Response> Function(Request) endpoint, Object body,
      {String? key}) async {
    final response = await endpoint(Request(
      'POST',
      Uri.parse('http://main.test/api/sales'),
      body: jsonEncode(body),
      headers: {
        'content-type': 'application/json',
        'X-Idempotency-Key': ?key,
      },
      context: {ApiUserCtx.userIdKey: actor.userId},
    ));
    return (
      status: response.statusCode,
      body: jsonDecode(await response.readAsString()) as Map<String, dynamic>,
    );
  }

  Future<_Reply> post(Map<String, dynamic> body, {String? key}) =>
      call(hostApi.postSale, body, key: key);

  /// Everything a sale writes; equal before and after = nothing was written.
  Future<Map<String, Object?>> footprint() async => (await db.customSelect(
          'SELECT (SELECT COUNT(*) FROM sales_invoices) AS invoices, '
          '(SELECT COUNT(*) FROM sales_invoice_items) AS lines, '
          '(SELECT COUNT(*) FROM journal_entries) AS entries, '
          '(SELECT COUNT(*) FROM safe_transactions) AS safe, '
          '(SELECT COUNT(*) FROM parties) AS parties')
      .getSingle())
      .data;

  Future<TablePaymentStatus> statusOf(String gid) async =>
      (await host.status(actor, gid)).status;

  Future<double> due(TableOrder order) =>
      TableSessionService(db).amountDue(order.id);

  Future<void> expectRefusedSale(
      Map<String, dynamic> body, int status, String code) async {
    final before = await footprint();
    final reply = await post(body);
    expect(reply.status, status, reason: '${reply.body}');
    expect(reply.body['code'], code);
    expect(reply.body['message'], isNotEmpty);
    expect(await footprint(), before, reason: 'the refusal left a trace');
  }

  // The invariant, after every test: a table invoice exists exactly where its
  // settled payments do, for the same money; outside a split, one each.
  tearDown(() async {
    final invoices = {
      for (final i in await (db.select(db.salesInvoices)
            ..where((i) => i.saleType.equals(kTableSaleType)))
          .get())
        i.id: i,
    };
    final settled = await (db.select(db.tableOrderPayments)
          ..where((p) => p.status.equals('settled')))
        .get();
    expect(settled.map((p) => p.invoiceId).toSet(), invoices.keys.toSet());
    for (final i in invoices.values) {
      final paid = settled.where((p) => p.invoiceId == i.id).toList();
      expect(paid.fold<double>(0, (s, p) => s + p.amount), closeTo(i.total, 1e-6),
          reason: i.invoiceNumber);
      if (paid.every((p) => p.splitLabel == null)) {
        expect(paid, hasLength(1), reason: i.invoiceNumber);
      }
    }
  });

  // ── the hold ──────────────────────────────────────────────────────────────

  test('a hold carries the device\'s gid, and asking again never holds twice',
      () async {
    final o = await order();
    final gid = newPaymentGid();
    broadcasts.clear();

    final first = await host.reserve(actor, hold(o, {gid: 20}));

    expect(first.payments.single.paymentGid, gid);
    expect(first.payments.single.status, TablePaymentStatus.pending);
    expect(first.order!.paidAmount, 20);
    expect(broadcasts, [kTableNetTables]);
    final state = await peer.status(actor, gid);
    expect((state.status, state.amount, state.orderGid),
        (TablePaymentStatus.pending, 20.0, o.globalId));

    // Another key: the device restarted and lost its first one.
    final again = await peer.reserve(actor, hold(o, {gid: 20}));
    expect(again.payments.single.toJson(), first.payments.single.toJson());
    expect(
        await TableSessionService(db).pendingReservations(o.id), hasLength(1));

    await expectLater(host.reserve(actor, hold(o, {gid: 19})),
        _refused(TableErrorCode.paymentMismatch));
    await expectLater(host.reserve(actor, hold(await order(1), {gid: 20})),
        _refused(TableErrorCode.paymentMismatch));
    await host.release(actor, letGo(gid));
  });

  test('two devices hold one order, x200: one hold, the other is told the '
      'table is being paid', () async {
    final o = await order();
    final bad = <String>[];
    for (var i = 0; i < 200; i++) {
      final gids = [newPaymentGid(), newPaymentGid()];
      Future<Object> attempt(TablePaymentCommands device, String gid) async {
        try {
          return await device.reserve(actor, hold(o, {gid: 20}));
        } on TableApiException catch (e) {
          return e.code;
        }
      }

      final results = await Future.wait(
          [attempt(host, gids[0]), attempt(peer, gids[1])]);
      final held = await TableSessionService(db).pendingReservations(o.id);
      if (held.length != 1 ||
          !results.contains(TableErrorCode.paymentInProgress)) {
        bad.add('round $i: ${held.length} holds, $results');
      }
      for (final p in held) {
        await host.release(actor, letGo(p.globalId!));
      }
    }
    expect(bad, isEmpty);
    expect(await due(o), 20);
  });

  test('one gid sent twice at the same moment, x30: one hold, equal answers',
      () async {
    final o = await order();
    for (var i = 0; i < 30; i++) {
      final gid = newPaymentGid();
      final [a, b] = await Future.wait([
        host.reserve(actor, hold(o, {gid: 20})),
        peer.reserve(actor, hold(o, {gid: 20})),
      ]);
      expect(a.payments.single.toJson(), b.payments.single.toJson(),
          reason: 'round $i');
      expect(await TableSessionService(db).pendingReservations(o.id),
          hasLength(1));
      await host.release(actor, letGo(gid));
    }
  });

  test('all shares or none: a sum over the due holds nothing', () async {
    final o = await order();
    final gids = [for (var i = 0; i < 3; i++) newPaymentGid()];

    await expectLater(
        host.reserve(actor, hold(o, {gids[0]: 8, gids[1]: 8, gids[2]: 5})),
        _refused(TableErrorCode.paymentExceedsDue));
    expect(await due(o), 20);
    for (final gid in gids) {
      expect(await statusOf(gid), TablePaymentStatus.notFound);
    }

    await host.reserve(actor, hold(o, {gids[0]: 8, gids[1]: 8, gids[2]: 4}));
    final reply = await post(invoice(gids));

    expect(reply.status, 200, reason: '${reply.body}');
    for (final gid in gids) {
      final state = await host.status(actor, gid);
      expect(state.status, TablePaymentStatus.settled);
      expect(state.invoiceId, reply.body['serverId']);
    }
  });

  test('a malformed hold and an unknown order are refused', () async {
    final o = await order();
    final gid = newPaymentGid();
    await expectLater(host.reserve(actor, hold(o, const {})),
        _refused(TableErrorCode.validationFailed));
    await expectLater(
        host.reserve(
            actor,
            ReservePaymentCommand(
                idempotencyKey: k(),
                orderGid: o.globalId!,
                parts: [
                  TablePaymentPart(paymentGid: gid, amount: 10),
                  TablePaymentPart(paymentGid: gid, amount: 10),
                ])),
        _refused(TableErrorCode.validationFailed));
    await expectLater(
        host.reserve(
            actor,
            ReservePaymentCommand(
                idempotencyKey: k(),
                orderGid: 'no-such-order',
                parts: [TablePaymentPart(paymentGid: gid, amount: 10)])),
        _refused(TableErrorCode.notFound));
  });

  // ── the release ───────────────────────────────────────────────────────────

  test('release gives the due back; an absent hold is a success, a settled one '
      'is refused', () async {
    final o = await order();
    final gid = newPaymentGid();
    await host.reserve(actor, hold(o, {gid: 20}));

    final released = await host.release(actor, letGo(gid));
    expect(released.payments.single.status, TablePaymentStatus.notFound);
    expect(released.order!.paidAmount, 0);
    expect(await due(o), 20);
    expect((await host.release(actor, letGo(gid))).payments.single.status,
        TablePaymentStatus.notFound);

    await host.reserve(actor, hold(o, {gid: 20}));
    expect((await post(invoice([gid]))).status, 200);
    await expectLater(host.release(actor, letGo(gid)),
        _refused(TableErrorCode.paymentAlreadySettled));
    expect(await statusOf(gid), TablePaymentStatus.settled);
  });

  test('release against the invoice, x40: one of them wins, never both',
      () async {
    for (var i = 0; i < 40; i++) {
      final o = await order();
      final gid = newPaymentGid();
      await host.reserve(actor, hold(o, {gid: 20}));

      final (reply, released) = await (
        post(invoice([gid])),
        peer.release(actor, letGo(gid)).then<Object>((r) => r,
            onError: (Object e) => (e as TableApiException).code),
      ).wait;

      if (reply.status == 200) {
        expect(released, TableErrorCode.paymentAlreadySettled,
            reason: 'round $i');
        expect(await statusOf(gid), TablePaymentStatus.settled);
      } else {
        expect(reply.body['code'], 'table_payment_not_reserved',
            reason: 'round $i: ${reply.body}');
        expect(released, isA<TablePaymentResult>());
        expect(await statusOf(gid), TablePaymentStatus.notFound);
      }
    }
  });

  // ── the invoice ───────────────────────────────────────────────────────────

  test('a walk-in pays the whole table in cash: invoice, entry and settled '
      'payment together', () async {
    final o = await order();
    final gid = newPaymentGid();
    await host.reserve(actor, hold(o, {gid: 20}));
    final before = await footprint();
    final announced = <String>[];
    final listener = ApiHandlerBase.onDataChanged.listen(announced.add);

    final reply = await post(invoice([gid]));

    expect(reply.status, 200, reason: '${reply.body}');
    final saved =
        (await db.getSalesInvoiceById(reply.body['serverId'] as int))!;
    expect((saved.total, saved.paid, saved.status), (20.0, 20.0, 'completed'));
    expect((await footprint())['entries'], (before['entries']! as int) + 1);
    final state = await host.status(actor, gid);
    expect((state.status, state.invoiceGlobalId, state.invoiceNumber),
        (TablePaymentStatus.settled, saved.globalId, saved.invoiceNumber));
    final log = await (db.select(db.activityLogs)
          ..where((l) => l.action.equals('table_payment'))
          ..orderBy([(l) => OrderingTerm.desc(l.id)])
          ..limit(1))
        .getSingle();
    expect((log.userId, log.userName, log.entityId),
        (actor.userId, actor.userName, o.tableId));
    await pumpEventQueue();
    await listener.cancel();
    expect(announced, contains('table_order_payments'));
  });

  test('without a customer a table is cash in full: a short payment is refused '
      'and the hold survives it', () async {
    final o = await order();
    final gid = newPaymentGid();
    await host.reserve(actor, hold(o, {gid: 20}));

    await expectRefusedSale(invoice([gid], extra: {'paid': 15}), 422,
        'customer_required_for_credit');
    await expectRefusedSale(
        invoice([gid], extra: {'paid': 0, 'paymentMethod': 'credit'}),
        422,
        'customer_required_for_credit');

    expect(await statusOf(gid), TablePaymentStatus.pending);
    expect((await post(invoice([gid]))).status, 200);
  });

  test('no link: an old device\'s table invoice is refused', () async {
    await order();
    await expectRefusedSale(invoice(null), 422, 'table_payment_required');
    await expectRefusedSale(invoice(const []), 422, 'table_payment_required');
  });

  test('a released or unknown hold: 409 and no invoice', () async {
    final o = await order();
    final gid = newPaymentGid();
    await host.reserve(actor, hold(o, {gid: 20}));
    await host.release(actor, letGo(gid));

    await expectRefusedSale(invoice([gid]), 409, 'table_payment_not_reserved');
    await expectRefusedSale(
        invoice([newPaymentGid()]), 409, 'table_payment_not_reserved');
  });

  test('one hold never pays two invoices', () async {
    final o = await order();
    final gid = newPaymentGid();
    await host.reserve(actor, hold(o, {gid: 20}));
    expect((await post(invoice([gid]))).status, 200);

    await expectRefusedSale(invoice([gid]), 409, 'table_payment_not_reserved');
  });

  test('the hold must be this invoice\'s: another total, a hold listed twice or '
      'holds of two orders roll the invoice back', () async {
    final first = await order();
    final second = await order(1);
    final a = newPaymentGid(), b = newPaymentGid();
    await host.reserve(actor, hold(first, {a: 20}));
    await host.reserve(actor, hold(second, {b: 20}));

    await expectRefusedSale(
        invoice([a], quantity: 1), 409, 'table_payment_mismatch');
    await expectRefusedSale(
        invoice([a, a], quantity: 4), 409, 'table_payment_mismatch');
    await expectRefusedSale(
        invoice([a, b], quantity: 4), 409, 'table_payment_mismatch');

    for (final gid in [a, b]) {
      expect(await statusOf(gid), TablePaymentStatus.pending);
      await host.release(actor, letGo(gid));
    }
  });

  test('a hold on a sale of another type, or a malformed list, is refused',
      () async {
    final o = await order();
    final gid = newPaymentGid();
    await host.reserve(actor, hold(o, {gid: 20}));

    await expectRefusedSale(invoice([gid], extra: {'saleType': 'default'}), 422,
        'validation_failed');
    await expectRefusedSale(
        invoice(null, extra: {kSaleTablePaymentGidsField: gid}),
        422,
        'validation_failed');

    expect(await statusOf(gid), TablePaymentStatus.pending);
    await host.release(actor, letGo(gid));
  });

  test('a quick sale needs no hold', () async {
    final reply = await post(invoice(null, extra: {'saleType': 'default'}));
    expect(reply.status, 200, reason: '${reply.body}');
  });

  test('the invoice sent again is the same invoice: one invoice, one entry',
      () async {
    final o = await order();
    final gid = newPaymentGid();
    await host.reserve(actor, hold(o, {gid: 20}));
    final body = invoice([gid]);
    final key = k();
    final first = await post(body, key: key);
    expect(first.status, 200, reason: '${first.body}');
    final after = await footprint();

    final sameKey = await post(body, key: key);
    final lostKey = await call(peerApi.postSale, body, key: k());

    for (final again in [sameKey, lostKey]) {
      expect(again.status, 200, reason: '${again.body}');
      expect(again.body['serverId'], first.body['serverId']);
      expect(again.body['invoiceNumber'], first.body['invoiceNumber']);
    }
    expect(await footprint(), after);
  });

  test('the invoice sent twice at the same moment, x30: both get the one '
      'invoice', () async {
    for (var i = 0; i < 30; i++) {
      final o = await order();
      final gid = newPaymentGid();
      await host.reserve(actor, hold(o, {gid: 20}));
      final body = invoice([gid]);
      final before = await footprint();

      final [a, b] = await Future.wait([
        call(hostApi.postSale, body, key: k()),
        call(peerApi.postSale, body, key: k()),
      ]);

      expect((a.status, b.status), (200, 200),
          reason: 'round $i: ${a.body} / ${b.body}');
      expect(a.body['serverId'], b.body['serverId'], reason: 'round $i');
      final after = await footprint();
      for (final table in ['invoices', 'lines', 'entries']) {
        expect(after[table], (before[table]! as int) + 1,
            reason: 'round $i: $table');
      }
    }
  });

  test('an exchange cannot issue a table invoice', () async {
    final before = await footprint();
    final reply = await call(hostApi.postSalesExchange, {
      'exchangeKey': k(),
      'returnLegs': [invoice(null)],
      'sale': invoice(null),
    });
    expect((reply.status, reply.body['code']), (422, 'table_payment_required'),
        reason: '${reply.body}');
    expect(await footprint(), before);
  });

  // ── the resume ────────────────────────────────────────────────────────────

  test('confirm links a hold to an invoice the main issued before a crash',
      () async {
    Future<String> issued(String type) async {
      final gid = 'crash-$type-${++number}';
      await db.createSalesInvoice(
        globalId: gid,
        invoiceNumber: 'CRASH-$number',
        customerId: null,
        warehouseId: warehouse,
        userId: actor.userId,
        subtotal: 20,
        discount: 0,
        tax: 0,
        total: 20,
        paid: 20,
        paymentMethod: 'cash',
        saleType: type,
        items: [
          SalesInvoiceItemsCompanion(
            productId: Value(seed.productIds[0]),
            quantity: const Value(2),
            unitPrice: const Value(10),
            total: const Value(20),
          ),
        ],
      );
      return gid;
    }

    Future<TablePaymentResult> confirm(String gid, String invoiceGid) =>
        host.confirm(
            actor,
            ConfirmPaymentCommand(
                idempotencyKey: k(),
                paymentGid: gid,
                invoiceGlobalId: invoiceGid));

    final o = await order();
    final gid = newPaymentGid(), late = newPaymentGid();
    await host.reserve(actor, hold(o, {gid: 20}));
    final table = await issued(kTableSaleType);
    final quick = await issued('default');

    await expectLater(
        confirm(late, table), _refused(TableErrorCode.paymentNotReserved));
    await expectLater(
        confirm(gid, 'no-such-invoice'), _refused(TableErrorCode.notFound));
    await expectLater(
        confirm(gid, quick), _refused(TableErrorCode.paymentMismatch));

    final result = await confirm(gid, table);
    expect(result.payments.single.status, TablePaymentStatus.settled);
    expect(result.payments.single.invoiceGlobalId, table);
    expect((await confirm(gid, table)).payments.single.invoiceGlobalId, table);
    await expectLater(
        confirm(gid, quick), _refused(TableErrorCode.paymentMismatch));

    // The invoice is covered: nobody else's hold may lean on it.
    final another = await order(1);
    await host.reserve(actor, hold(another, {late: 20}));
    await expectLater(
        confirm(late, table), _refused(TableErrorCode.paymentMismatch));
    await host.release(actor, letGo(late));
  });
}

void main() {
  bindTableFleetEnvironment();
  group('SQLite', () => _suite(FleetEngine.sqlite));
  group('PostgreSQL', () => _suite(FleetEngine.postgres), skip: pgFleetSkip);
}
