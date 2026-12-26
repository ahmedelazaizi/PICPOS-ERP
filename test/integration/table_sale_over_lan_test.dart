// A branch device pays a table over a real socket: the main's auth, router and
// invoice transaction, with a lost reply and with a device too old to link its
// invoice (F-05, F-06 and F-23 of the fleet matrix, the main's half).
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 8))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_payment_commands.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../support/fleet_harness.dart';

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('table sale over the LAN on ${engine.name}', () {
      late TableFleet t;
      late TablePaymentCommands payments;
      late TableActor cashier;
      late int warehouse;

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        payments = TablePaymentCommands(t.host);
        cashier = TableActor(
            userId: t.fleet.userIds['cashier']!,
            userName: 'cashier',
            origin: TableOrigin.branch);
        warehouse = (await t.host.select(t.host.warehouses).get()).first.id;
      });
      tearDownAll(() async => t.dispose());

      /// Holds a new order of one dish on [table]; returns the payment's gid.
      Future<String> held(int table) async {
        final id = await TableSessionService(t.host).openTable(
            tableId: t.seed.tableIds[table],
            guestCount: 1,
            userId: cashier.userId,
            userName: cashier.userName);
        await t.host.addOrUpdateTableOrderItem(
            orderId: id,
            productId: t.seed.productIds.first,
            quantity: 1,
            unitPrice: RestaurantSeed.prices.first);
        final order = await (t.host.select(t.host.tableOrders)
              ..where((o) => o.id.equals(id)))
            .getSingle();
        final gid = newPaymentGid();
        await payments.reserve(
            cashier,
            ReservePaymentCommand(
                idempotencyKey: newTableCommandKey(),
                orderGid: order.globalId!,
                parts: [
                  TablePaymentPart(
                      paymentGid: gid, amount: RestaurantSeed.prices.first)
                ]));
        return gid;
      }

      Map<String, dynamic> sale(String number, {String? paymentGid}) => {
            'invoiceNumber': number,
            'globalId': 'lan-$number',
            'saleType': kTableSaleType,
            if (paymentGid != null) kSaleTablePaymentGidsField: [paymentGid],
            'subtotal': RestaurantSeed.prices.first,
            'total': RestaurantSeed.prices.first,
            'paid': RestaurantSeed.prices.first,
            'paymentMethod': 'cash',
            'branchId': t.fleet.branch1,
            'warehouseId': warehouse,
            'userId': cashier.userId,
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

      Future<int> tableInvoices() async => (await (t.host.select(
                  t.host.salesInvoices)
                ..where((i) => i.saleType.equals(kTableSaleType)))
              .get())
          .length;

      test('the reply is lost after the commit: the payment reads settled and '
          'sending again returns the same invoice', () async {
        final gid = await held(0);
        final body = sale('LAN-1', paymentGid: gid);
        final before = await tableInvoices();
        final key = newTableCommandKey();
        t.faults.dropResponse('POST', '/api/sales');

        await expectLater(
            t.branchA.send('POST', '/api/sales', body: body, idempotencyKey: key),
            throwsA(isA<http.ClientException>()));

        final state = await payments.status(cashier, gid);
        expect(state.status, TablePaymentStatus.settled);
        expect(state.invoiceGlobalId, 'lan-LAN-1');
        final again = await t.branchA
            .send('POST', '/api/sales', body: body, idempotencyKey: key);
        expect(again.status, 200, reason: '$again');
        expect(again.json['serverId'], state.invoiceId);
        expect(await tableInvoices(), before + 1);
        expect(await t.invariantViolations(), isEmpty);
      });

      test('the request is lost: no invoice, and the hold can be released',
          () async {
        final gid = await held(1);
        final before = await tableInvoices();
        t.faults.dropRequest('POST', '/api/sales');

        await expectLater(
            t.branchA.send('POST', '/api/sales',
                body: sale('LAN-2', paymentGid: gid),
                idempotencyKey: newTableCommandKey()),
            throwsA(isA<http.ClientException>()));

        expect((await payments.status(cashier, gid)).status,
            TablePaymentStatus.pending);
        await payments.release(
            cashier,
            ReleasePaymentCommand(
                idempotencyKey: newTableCommandKey(),
                paymentGid: gid,
                reason: 'lost'));
        expect(await tableInvoices(), before);
        // The same request arriving late finds nothing to settle.
        final late = await t.branchA.send('POST', '/api/sales',
            body: sale('LAN-2', paymentGid: gid),
            idempotencyKey: newTableCommandKey());
        expect((late.status, late.code), (409, 'table_payment_not_reserved'));
        expect(await tableInvoices(), before);
        expect(await t.invariantViolations(), isEmpty);
      });

      test('an old device sends a table sale without the link: 409, no invoice',
          () async {
        final before = await tableInvoices();
        final reply = await t.branchA.send('POST', '/api/sales',
            body: sale('LAN-3'), idempotencyKey: newTableCommandKey());
        expect((reply.status, reply.code), (409, 'table_payment_required'),
            reason: '$reply');
        expect(await tableInvoices(), before);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
