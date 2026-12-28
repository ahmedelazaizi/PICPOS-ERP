// The `/api/tables/**` and `/api/kitchen/**` surface of the main, over a real
// socket and the production auth middleware, on SQLite and PostgreSQL.
//   PostgreSQL half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite> (-j 1)
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_handler_base.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/lan_host_harness.dart';
import '../support/fleet_harness.dart';

/// Every `<...>` of a route filled with a value that names nothing.
String _anyPath(TableOp op) => op.routePattern().replaceAll(
    RegExp(r'<\w+>'), 'missing-gid');

Future<ApiResp> _bare(TableFleet t, LanDevice device, TableOp op,
    {bool withSession = true}) async {
  final uri = Uri.parse('${t.fleet.base}${_anyPath(op)}');
  final headers = {
    ...device.headers(withSession: withSession),
    kTableIdempotencyHeader: newTableCommandKey(),
  };
  final response = op.method == 'GET'
      ? await http.get(uri, headers: headers)
      : await http.post(uri, headers: headers, body: '{}');
  return ApiResp(response.statusCode, response.body);
}

/// Runs [body] while role [roleName] holds none of [codes].
Future<void> _without(AppDatabase db, String roleName, Set<String> codes,
    Future<void> Function() body) async {
  final role = (await db.getAllRoles()).firstWhere((r) => r.name == roleName);
  final held = await db.getPermissionsForRole(role.id);
  await db.setRolePermissions(role.id,
      [for (final p in held) if (!codes.contains(p.code)) p.id]);
  try {
    await body();
  } finally {
    await db.setRolePermissions(role.id, [for (final p in held) p.id]);
  }
}

class _Payments implements TablePaymentApi {
  final reserved = <(TableActor, ReservePaymentCommand)>[];

  @override
  Future<TablePaymentResult> reserve(
      TableActor actor, ReservePaymentCommand command) async {
    reserved.add((actor, command));
    return TablePaymentResult(payments: [
      for (final p in command.parts)
        TablePaymentState(
            paymentGid: p.paymentGid,
            status: TablePaymentStatus.pending,
            amount: p.amount),
    ]);
  }

  @override
  Future<TablePaymentState> status(TableActor actor, String paymentGid) async =>
      TablePaymentState(
          paymentGid: paymentGid, status: TablePaymentStatus.notFound);

  @override
  Future<TablePaymentResult> release(
          TableActor actor, ReleasePaymentCommand command) async =>
      throw TableApiException(TableErrorCode.paymentAlreadySettled);

  @override
  Future<TablePaymentResult> confirm(
          TableActor actor, ConfirmPaymentCommand command) async =>
      const TablePaymentResult(payments: []);

  final resolved = <ResolvePaymentCommand>[];

  @override
  Future<TablePaymentResult> resolve(
      TableActor actor, ResolvePaymentCommand command) async {
    resolved.add(command);
    return const TablePaymentResult(payments: []);
  }
}

class _Kitchen implements TableKitchenApi {
  final carts = <SubmitTableCartCommand>[];

  @override
  Future<TableCartResult> submitCart(
      TableActor actor, SubmitTableCartCommand command) async {
    carts.add(command);
    throw TableApiException(TableErrorCode.orderChanged);
  }

  @override
  Future<KitchenTicketResult> reprint(
          TableActor actor, ReprintWorkOrderCommand command) async =>
      KitchenTicketResult(
          workOrderGid: command.workOrderGid,
          orderNumber: 'KT-1',
          station: 'grill',
          printed: false);

  @override
  Future<WorkOrderState> setStatus(
          TableActor actor, SetWorkOrderStatusCommand command) async =>
      WorkOrderState(
          workOrderGid: command.workOrderGid, status: command.status);
}

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('table routes on ${engine.name}', () {
      late TableFleet t;
      final changes = <String>[];
      late StreamSubscription<String> subscription;

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        subscription = ApiHandlerBase.onDataChanged.listen(changes.add);
      });
      tearDownAll(() async {
        await subscription.cancel();
        await t.dispose();
      });
      setUp(ApiRateLimiter.reset);
      tearDown(() {
        debugTablePaymentApi = null;
        debugTableKitchenApi = null;
      });

      Future<ApiResp> send(TableOp op, Map<String, String> params,
              {Object? body, String? key}) =>
          t.branchA.send(op.method, op.path(params),
              body: op.method == 'GET' ? null : body ?? const {},
              idempotencyKey: key ?? newTableCommandKey());

      Future<ApiResp> open(int table, {String? key}) => send(
          TableOp.open, {'tableGid': t.seed.tableGids[table]},
          body: {'guestCount': 2}, key: key);

      /// The tables broadcast since the last call, once delivery ran.
      Future<Set<String>> broadcast() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final seen = changes.toSet().intersection(kTableNetTables.toSet());
        changes.clear();
        return seen;
      }

      test('health announces the tables host feature', () async {
        final health = await t.branchA.health();
        expect(health.json['hostFeatures'], contains(kTablesHostFeature),
            reason: '$health');
      });

      test('every route refuses a device without a session with 401', () async {
        for (final op in TableOp.values) {
          final r =
              await _bare(t, t.branchA.device, op, withSession: false);
          expect(r.status, 401, reason: '${op.name}: $r');
        }
      });

      test('every route refuses a user without its permission with 403',
          () async {
        await _without(t.host, 'محاسب',
            {for (final op in TableOp.values) op.permission}, () async {
          for (final op in TableOp.values) {
            final r = await _bare(t, t.branchB.device, op);
            expect(r.status, 403, reason: '${op.name}: $r');
            expect('${r.json['error']}', contains(op.permission),
                reason: op.name);
          }
        });
      });

      test('every route refuses a mirror with 403 device_scope', () async {
        final mirror = LanDevice(
            t.fleet.main.overHttp(t.fleet.base), 'fleet-mirror-${engine.name}');
        final offer = await t.fleet.main.issue(kind: 'mirror');
        final paired = await mirror.pair(offer.code, kind: 'mirror');
        expect(paired.status, 200, reason: '$paired');
        for (final op in TableOp.values) {
          final r = await _bare(t, mirror, op);
          expect(r.status, 403, reason: '${op.name}: $r');
          expect(r.json['error'], 'device_scope', reason: op.name);
        }
      });

      test('a command runs once and broadcasts the six tables', () async {
        await broadcast();
        final key = newTableCommandKey();
        final opened = await open(0, key: key);
        expect(opened.status, 200, reason: '$opened');
        final result = TableCommandResult.fromJson(opened.json);
        expect(result.orderGid, isNotNull);
        expect(await broadcast(), kTableNetTables.toSet());

        final replay = await open(0, key: key);
        expect(replay.status, 200, reason: '$replay');
        expect(replay.json['orderGid'], result.orderGid);
        expect(await broadcast(), isEmpty);

        final again = await open(0);
        expect(again.status, 409, reason: '$again');
        expect(again.json['code'], 'table_transition_rejected');
        expect(await broadcast(), isEmpty);

        final live = await send(TableOp.live, const {});
        expect(live.status, 200, reason: '$live');
        final snapshot = TableLiveSnapshot.fromJson(live.json);
        expect([for (final o in snapshot.orders) o.gid],
            contains(result.orderGid));
      });

      test('live also returns the closed orders the caller asks about',
          () async {
        final opened = TableCommandResult.fromJson((await open(1)).json);
        final gid = opened.orderGid!;
        final cancelled = await send(TableOp.cancel, {'orderGid': gid});
        expect(cancelled.status, 200, reason: '$cancelled');
        Future<List<String>> orders(String query) async {
          final r = await t.branchA
              .send('GET', '${TableOp.live.routePattern()}$query');
          return [
            for (final o in TableLiveSnapshot.fromJson(r.json).orders) o.gid,
          ];
        }

        expect(await orders(''), isNot(contains(gid)));
        expect(await orders('?alsoOrderGids=$gid,none'), contains(gid));
      });

      test('bad commands answer with the wire error codes', () async {
        final missing =
            await send(TableOp.close, const {'orderGid': 'no-such-order'});
        expect(missing.status, 404, reason: '$missing');
        expect(missing.json['code'], 'table_target_not_found');

        final noKey = await t.branchA.send(
            'POST', TableOp.open.path({'tableGid': t.seed.tableGids[2]}),
            body: {'guestCount': 2});
        expect(noKey.status, 422, reason: '$noKey');

        final notAMap = await send(
            TableOp.open, {'tableGid': t.seed.tableGids[2]},
            body: const [1]);
        expect(notAMap.status, 422, reason: '$notAMap');
      });

      test('payment and kitchen routes reach the real host executors', () async {
        final gid =
            TableCommandResult.fromJson((await open(2)).json).orderGid!;
        await broadcast();
        final calls = <Future<ApiResp>>[
          send(TableOp.paymentStatus, const {'paymentGid': 'p'}),
          send(TableOp.releasePayment, const {'paymentGid': 'p'},
              body: {'reason': 'x'}),
          send(TableOp.workOrderStatus, const {'workOrderGid': 'w'},
              body: {'status': 'ready'}),
          send(TableOp.reprint, const {'workOrderGid': 'w'}),
        ];
        for (final r in await Future.wait(calls)) {
          // Unknown ids: refused by the executor, never a fake success.
          expect(r.status, isNot(503), reason: '$r');
          expect(r.json['code'], isNot('not_enabled'), reason: '$r');
        }
        expect(gid, isNotEmpty);
        expect(await t.host.select(t.host.tableOrderPayments).get(), isEmpty);
      });

      test('wired payment and kitchen executors receive the parsed command',
          () async {
        final payments = debugTablePaymentApi = _Payments();
        final kitchen = debugTableKitchenApi = _Kitchen();

        final reserved = await send(
            TableOp.reservePayment, const {'orderGid': 'o-1'},
            body: _oneShare);
        expect(reserved.status, 200, reason: '$reserved');
        final (actor, command) = payments.reserved.single;
        expect(actor.userId, t.fleet.userIds['cashier']);
        expect(actor.origin, TableOrigin.branch);
        expect(actor.deviceId, t.branchA.device.id);
        expect(command.orderGid, 'o-1');
        expect(command.parts.single.amount, 5);

        final state =
            await send(TableOp.paymentStatus, const {'paymentGid': 'p-1'});
        expect(state.json['status'], 'not_found', reason: '$state');
        final release = await send(
            TableOp.releasePayment, const {'paymentGid': 'p-1'},
            body: {'reason': 'x'});
        expect(release.status, 409, reason: '$release');
        expect(release.json['code'], 'table_payment_already_settled');
        final confirmed = await send(
            TableOp.confirmPayment, const {'paymentGid': 'p-1'},
            body: {'invoiceGlobalId': 'i-1'});
        expect(confirmed.status, 200, reason: '$confirmed');
        final resolved = await send(
            TableOp.resolvePayment, const {'paymentGid': 'p-1'},
            body: {'reason': 'x'});
        expect(resolved.status, 200, reason: '$resolved');
        expect(
            (payments.resolved.single.reason,
                payments.resolved.single.invoiceGlobalId),
            ('x', null));

        final cart =
            await send(TableOp.cart, const {'orderGid': 'o-1'}, body: _cart);
        expect(cart.json['code'], 'table_order_changed', reason: '$cart');
        expect(kitchen.carts.single.orderGid, 'o-1');
        final status = await send(
            TableOp.workOrderStatus, const {'workOrderGid': 'w-1'},
            body: {'status': 'ready'});
        expect(status.json, {'workOrderGid': 'w-1', 'status': 'ready'});
        final reprint =
            await send(TableOp.reprint, const {'workOrderGid': 'w-1'});
        expect(reprint.json['printed'], isFalse, reason: '$reprint');
      });

      test('several shares or a named share also need tables_split_bill',
          () async {
        final payments = debugTablePaymentApi = _Payments();
        await _without(
            t.host, 'كاشير', {PermissionCodes.tablesSplitBill}, () async {
          for (final parts in [
            [
              {'paymentGid': 'a', 'amount': 1},
              {'paymentGid': 'b', 'amount': 2},
            ],
            [
              {'paymentGid': 'a', 'amount': 1, 'splitLabel': 'guest 1'},
            ],
          ]) {
            final r = await send(
                TableOp.reservePayment, const {'orderGid': 'o'},
                body: {'parts': parts});
            expect(r.status, 403, reason: '$r');
            expect('${r.json['error']}',
                contains(PermissionCodes.tablesSplitBill));
          }
          final whole = await send(
              TableOp.reservePayment, const {'orderGid': 'o'},
              body: _oneShare);
          expect(whole.status, 200, reason: '$whole');
        });
        expect(payments.reserved, hasLength(1));
      });

      test('a main on the fallback database refuses with host_degraded',
          () async {
        await PostgresConfig.setOfflineFallback(true);
        try {
          final r = await open(3);
          expect(r.status, 503, reason: '$r');
          expect(r.json['code'], 'host_degraded');
        } finally {
          await PostgresConfig.setOfflineFallback(false);
        }
        expect((await open(3)).status, 200);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}

const _oneShare = {
  'parts': [
    {'paymentGid': 'p-1', 'amount': 5},
  ],
};

const _cart = {
  'base': <Object>[],
  'lines': [
    {'productId': 1, 'quantity': 1, 'unitPrice': 2},
  ],
  'sendToKitchen': false,
};
