// Smoke test of the tables fleet: the main on each engine, two branch devices and
// a phone reach it, and a request or its reply can be lost on demand.
//   PostgreSQL half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:picpos_erp/services/server_proxy.dart';

import 'fleet_harness.dart';

Map<String, dynamic> _sale(TableFleet t, String number) => {
      'invoiceNumber': number,
      'globalId': 'smoke-$number',
      'subtotal': RestaurantSeed.prices.first,
      'total': RestaurantSeed.prices.first,
      'paid': RestaurantSeed.prices.first,
      'paymentMethod': 'cash',
      'branchId': t.fleet.branch1,
      'userId': t.fleet.userIds['cashier'],
      'createdByUsername': 'cashier',
      'items': [
        {
          'productId': t.seed.productIds.first,
          'productGlobalId': t.seed.productGids.first,
          'quantity': 1.0,
          'unitPrice': RestaurantSeed.prices.first,
          'total': RestaurantSeed.prices.first,
        }
      ],
    };

Future<int> _invoices(TableFleet t) async =>
    (await t.host.select(t.host.salesInvoices).get()).length;

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('tables fleet on ${engine.name}', () {
      late TableFleet t;

      setUpAll(() async => t = await TableFleet.start(engine: engine));
      tearDownAll(() async => t.dispose());

      test('two branch devices and the phone reach /api/health', () async {
        expect(t.host.isPostgres, engine == FleetEngine.postgres);
        for (final actor in [t.branchA, t.branchB, t.phone]) {
          final health = await actor.health();
          expect(health.status, 200, reason: '$health');
          expect(health.json['status'], 'ok');
        }
        // and the production client of each installed device
        for (final device in [t.fleet.cashier, t.fleet.accountant]) {
          await t.fleet.use(device);
          expect((await ServerProxy.instance.hostHealth())?['status'], 'ok');
        }
      });

      test('the branch replicas hold the seeded tables with the same gids',
          () async {
        for (final device in [t.fleet.cashier, t.fleet.accountant]) {
          final rows = await device.db.select(device.db.restaurantTables).get();
          expect(rows.map((r) => r.globalId), containsAll(t.seed.tableGids));
        }
        expect(await t.invariantViolations(), isEmpty);
      });

      test('a dropped request never runs; a dropped reply runs once', () async {
        final warehouse =
            (await t.host.select(t.host.warehouses).get()).first.id;
        final body = {..._sale(t, 'SMOKE-1'), 'warehouseId': warehouse};
        final before = await _invoices(t);
        Future<void> send() => t.branchA.send('POST', '/api/sales',
            body: body, idempotencyKey: 'smoke-sale-1');

        t.faults.dropRequest('POST', '/api/sales',
            deviceId: t.branchA.device.id);
        await expectLater(send(), throwsA(isA<http.ClientException>()));
        expect(await _invoices(t), before);
        expect(t.faults.requests('POST', '/api/sales').last.status, isNull);

        t.faults.dropResponse('POST', '/api/sales');
        await expectLater(send(), throwsA(isA<http.ClientException>()));
        expect(t.faults.requests('POST', '/api/sales').last.status, 200);
        expect(await _invoices(t), before + 1);
        expect(t.faults.armed, 0);

        final replay = await t.branchA.send('POST', '/api/sales',
            body: body, idempotencyKey: 'smoke-sale-1');
        expect(replay.status, 200, reason: '$replay');
        expect(await _invoices(t), before + 1);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
