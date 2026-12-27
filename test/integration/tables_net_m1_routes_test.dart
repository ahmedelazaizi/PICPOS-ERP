// The phone's `/api/m1/tables/**` surface, over a real socket and the production
// auth middleware, on SQLite and PostgreSQL.
//   PostgreSQL half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite> (-j 1)
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/lan_host_harness.dart';
import '../support/fleet_harness.dart';

final _phoneOps = [for (final op in TableOp.values) if (op.phone) op];

/// Every `<...>` of a phone route filled with a value that names nothing.
Future<ApiResp> _bare(TableFleet t, TableOp op,
    {bool withSession = true}) async {
  final path = op
      .routePattern(forPhone: true)
      .replaceAll(RegExp(r'<\w+>'), 'missing-gid');
  final uri = Uri.parse('${t.fleet.base}$path');
  final headers = {
    ...t.phone.device.headers(withSession: withSession),
    kTableIdempotencyHeader: newTableCommandKey(),
  };
  final response = op.method == 'GET'
      ? await http.get(uri, headers: headers)
      : await http.post(uri, headers: headers, body: '{}');
  return ApiResp(response.statusCode, response.body);
}

/// Runs [body] while role `كاشير` holds none of [codes].
Future<void> _without(
    AppDatabase db, Set<String> codes, Future<void> Function() body) async {
  final role = (await db.getAllRoles()).firstWhere((r) => r.name == 'كاشير');
  final held = await db.getPermissionsForRole(role.id);
  await db.setRolePermissions(role.id,
      [for (final p in held) if (!codes.contains(p.code)) p.id]);
  try {
    await body();
  } finally {
    await db.setRolePermissions(role.id, [for (final p in held) p.id]);
  }
}

Map<String, Object> _line(TableFleet t, int product, double quantity,
        {double unitPrice = 0.5}) =>
    {
      'productId': t.seed.productIds[product],
      'productName': 'phone made up this name',
      'quantity': quantity,
      // What a tampered phone would send; the main must ignore both.
      'unitPrice': unitPrice,
      'taxRate': 40,
    };

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('phone table routes on ${engine.name}', () {
      late TableFleet t;
      final printed = <KitchenTicketPrintJob>[];

      setUpAll(() async => t = await TableFleet.start(engine: engine));
      tearDownAll(() async => t.dispose());
      setUp(() {
        ApiRateLimiter.reset();
        printed.clear();
        debugKitchenTicketPrinter = (job) async => printed.add(job);
      });
      tearDown(() => debugKitchenTicketPrinter = null);

      Future<ApiResp> send(TableOp op, Map<String, String> params,
              {Object? body, String? key}) =>
          t.phone.send(op.method, op.path(params, forPhone: true),
              body: op.method == 'GET' ? null : body ?? const {},
              idempotencyKey: key ?? newTableCommandKey());

      Future<String> open(int table) async {
        final r = await send(
            TableOp.open, {'tableGid': t.seed.tableGids[table]},
            body: {'guestCount': 2});
        expect(r.status, 200, reason: '$r');
        return TableCommandResult.fromJson(r.json).orderGid!;
      }

      Future<ApiResp> cart(String orderGid, List<Map<String, Object>> lines,
              {List<Map<String, Object>> base = const [], String? key}) =>
          send(TableOp.cart, {'orderGid': orderGid},
              body: {'base': base, 'lines': lines, 'sendToKitchen': true},
              key: key);

      Future<TableOrderView> liveOrder(String gid) async {
        final r = await send(TableOp.live, const {});
        expect(r.status, 200, reason: '$r');
        return TableLiveSnapshot.fromJson(r.json)
            .orders
            .singleWhere((o) => o.gid == gid);
      }

      test('the phone opens, sends to the kitchen and reads the floor',
          () async {
        final gid = await open(0);
        final key = newTableCommandKey();
        final lines = [_line(t, 0, 2), _line(t, 1, 1)];
        final sent = await cart(gid, lines, key: key);
        expect(sent.status, 200, reason: '$sent');
        final result = TableCartResult.fromJson(sent.json);
        expect(result.tickets, hasLength(1));
        expect(result.allPrinted, isTrue);
        expect(printed, hasLength(1));

        final replay = await cart(gid, lines, key: key);
        expect(replay.json, sent.json);
        expect(printed, hasLength(1), reason: 'a replay must not print again');

        final snapshot = TableLiveSnapshot.fromJson(
            (await send(TableOp.live, const {})).json);
        expect([for (final s in snapshot.sections) s.gid],
            contains(RestaurantSeed.sectionGid));
        expect([for (final s in snapshot.tables) s.gid],
            containsAll(t.seed.tableGids));
        final order = snapshot.orders.singleWhere((o) => o.gid == gid);
        expect(order.items, hasLength(2));

        final note = await send(TableOp.itemNotes,
            {'orderGid': gid, 'itemGid': order.items.first.gid},
            body: {'notes': 'بلا بصل'});
        expect(note.status, 200, reason: '$note');
        final bill = await send(TableOp.billRequest, {'orderGid': gid});
        expect(bill.status, 200, reason: '$bill');
        final again = await send(TableOp.reprint,
            {'workOrderGid': result.tickets.single.workOrderGid});
        expect(again.status, 200, reason: '$again');
        expect(printed, hasLength(2));
        final after = await liveOrder(gid);
        expect(after.status, 'bill_requested');
        expect(after.items.first.notes, 'بلا بصل');
      });

      test('the price, rate and name sent by the phone are ignored', () async {
        final gid = await open(1);
        final sent = await cart(gid, [_line(t, 0, 2), _line(t, 1, 1)]);
        expect(sent.status, 200, reason: '$sent');
        final order = await liveOrder(gid);
        expect([for (final i in order.items) i.unitPrice],
            [RestaurantSeed.prices[0], RestaurantSeed.prices[1]]);
        expect([for (final i in order.items) i.taxRate], [0, 0]);
        expect(order.total,
            2 * RestaurantSeed.prices[0] + RestaurantSeed.prices[1]);
        expect([for (final job in printed) ...job.lines.map((l) => l.name)],
            ['Fleet dish 0', 'Fleet dish 1']);
      });

      test('a product of another branch warehouse is refused', () async {
        final gid = await open(2);
        final elsewhere = await t.host.into(t.host.warehouses).insert(
            WarehousesCompanion.insert(
                name: 'other ${engine.name}',
                branchId: Value(t.fleet.branch2)));
        Future<void> move(int? warehouseId) => (t.host.update(t.host.products)
              ..where((p) => p.id.equals(t.seed.productIds[3])))
            .write(ProductsCompanion(warehouseId: Value(warehouseId)));
        await move(elsewhere);
        addTearDown(() => move(null));

        final refused = await cart(gid, [_line(t, 0, 1), _line(t, 3, 1)]);
        expect(refused.status, 422, reason: '$refused');
        expect(refused.json['code'], 'validation_failed');
        expect((await liveOrder(gid)).items, isEmpty);
        expect(printed, isEmpty);
      });

      test('a device that is not a Cashier phone is refused with 403',
          () async {
        for (final op in _phoneOps) {
          // A branch device is paired as `client`, with a live session.
          final path = op
              .routePattern(forPhone: true)
              .replaceAll(RegExp(r'<\w+>'), 'x');
          final r = await t.branchA.send(op.method, path,
              body: op.method == 'GET' ? null : const {},
              idempotencyKey: newTableCommandKey());
          expect(r.status, 403, reason: '${op.name}: $r');
          expect(r.json['error'], 'pos_scope_denied', reason: op.name);
        }
      });

      test('no session is 401 and a missing permission is 403', () async {
        for (final op in _phoneOps) {
          final r = await _bare(t, op, withSession: false);
          expect(r.status, 401, reason: '${op.name}: $r');
        }
        await _without(t.host, {for (final op in _phoneOps) op.permission},
            () async {
          for (final op in _phoneOps) {
            final r = await _bare(t, op);
            expect(r.status, 403, reason: '${op.name}: $r');
            expect('${r.json['error']}', contains(op.permission),
                reason: op.name);
          }
        });
        await _without(t.host, {PermissionCodes.posAccess}, () async {
          final r = await send(TableOp.live, const {});
          expect(r.status, 403, reason: '$r');
          expect(r.json['error'], 'pos_scope_denied');
        });
      });

      test('a user without access to the phone branch is refused', () async {
        final user = t.fleet.userIds['cashier']!;
        Future<void> clear() => (t.host.delete(t.host.userBranchAccess)
              ..where((a) => a.userId.equals(user)))
            .go();
        final held = await (t.host.select(t.host.userBranchAccess)
              ..where((a) => a.userId.equals(user)))
            .get();
        await clear();
        await t.host.into(t.host.userBranchAccess).insert(
            UserBranchAccessCompanion.insert(
                userId: user, branchId: t.fleet.branch2));
        addTearDown(() async {
          await clear();
          for (final row in held) {
            await t.host.into(t.host.userBranchAccess).insert(row);
          }
        });

        for (final op in [TableOp.live, TableOp.open]) {
          final r = await _bare(t, op);
          expect(r.status, 403, reason: '${op.name}: $r');
        }
      });

      test('the phone has no way to collect a table bill', () async {
        final gid = await open(3);
        expect((await cart(gid, [_line(t, 0, 1)])).status, 200);
        final reserve = await t.phone.send(
            'POST', '/api/m1/tables/orders/$gid/payments',
            body: {
              'parts': [
                {'paymentGid': newPaymentGid(), 'amount': 10},
              ],
            },
            idempotencyKey: newTableCommandKey());
        expect(reserve.status, 404, reason: '$reserve');
        final sale = await t.phone.send('POST', '/api/m1/pos/sales',
            body: {'saleType': kTableSaleType, 'items': const []},
            idempotencyKey: newTableCommandKey());
        expect(sale.status, 403, reason: '$sale');
        expect(sale.json['field'], 'saleType', reason: '$sale');
        expect(await t.host.select(t.host.tableOrderPayments).get(), isEmpty);
        expect(await t.invariantViolations(), isEmpty);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
