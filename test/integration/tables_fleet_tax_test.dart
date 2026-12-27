// Tables fleet, sales tax: what a branch device can collect under each tax
// setting of the main. A dish shown at 100.000 on a main with 16% VAT.
//
// `prices_include_tax` is ON after the first-run wizard (`ServerSetupInput`), and
// an order is born with its tax off (`TableSessionService._insertOrder`).
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 10))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/services/api/server_sale_tax_guard.dart';
import 'package:picpos_erp/services/table_checkout_coordinator.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/fleet_harness.dart' show knownDefect;
import '../support/fleet_harness.dart';
import '../support/table_fleet_money.dart';

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('fleet tax on ${engine.name}', () {
      late TableFleet t;

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        await runAsMain(t);
      });
      tearDownAll(() async => t.dispose());

      test('the wizard leaves the main with prices that include 16%', () async {
        expect(await t.host.getSettingValue('prices_include_tax'), 'true');
        expect(await t.host.getSettingValue('pos_default_tax_rate'), '0.16');
      });

      test('prices without tax: tax on gives 100.000 with 13.793; tax off is '
          'refused to a cashier who may not change the tax', () async {
        final m = await FleetMoney.seed(t);
        final a = m.till(t.branchA);
        final before = await m.books();
        final taxed = await a.serve(0, {m.dish: 1});
        expect(await a.collect(taxed, {m.dish: 1}), 'paid');
        expect((await m.books()).since(before), Books.oneDish);

        final untaxed = await a.serve(1, {m.dish: 1}, taxed: false);
        expect(await a.collect(untaxed, {m.dish: 1}, taxed: false),
            kTaxOverrideNotAllowedCode);
        expect((await m.books()).since(before), Books.oneDish);
        expect(await t.invariantViolations(), isEmpty);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }

  // The table's total (`TableOrderTotals`) adds the tax over the price whatever
  // the setting says, and the invoice takes it out of the price: 116.000 against
  // 100.000. A branch device is refused; the main's screen charges 116.000 and
  // its invoice says 100.000.
  group('prices that include tax', () {
    late TableFleet t;
    late FleetMoney m;

    setUpAll(() async {
      t = await TableFleet.start();
      await runAsMain(t);
      m = await FleetMoney.seed(t, pricesIncludeTax: true);
    });
    tearDownAll(() async => t.dispose());

    test('a table with a dish at 100.000 owes 100.000 of which 13.793 is tax, '
        'and a branch device collects it', () async {
      final a = m.till(t.branchA);
      final before = await m.books();
      final order = await a.serve(0, {m.dish: 1});
      final live = TableLiveSnapshot.fromJson(
          (await a.run(TableOp.live, const {})).json);
      final shown = live.orders.singleWhere((o) => o.gid == order);
      final payment = newPaymentGid();
      final held = await a.hold(order, {payment: shown.total});
      final sold = await a.sell(a.invoice({m.dish: 1}, [payment]));
      // ignore: avoid_print
      print('inclusive: table total ${shown.total} tax ${shown.tax}; '
          'hold ${held.status}; invoice $sold');
      if (sold.status != 200) await a.release(payment);
      expect((shown.total, shown.tax, sold.status), (100, 13.793, 200));
      expect((await m.books()).since(before), Books.oneDish);
    });

    test('the main\'s own screen charges what its invoice says', () async {
      final a = m.till(t.branchA);
      final order = await a.serve(1, {m.dish: 1});
      final id = (await m.order(order)).id;
      final main = MainTill(m);
      addTearDown(main.providers.dispose);
      final due = await main.session.amountDue(id);
      final outcome = await main.collect(id,
          post: () => main.sell(id, pricesIncludeTax: true));
      final invoice = outcome.status == TableSettleStatus.success
          ? await t.host.getSalesInvoiceById(outcome.invoiceId!)
          : null;
      // ignore: avoid_print
      print('inclusive, on the main: due $due, ${outcome.status.name} '
          '${main.saleError ?? ''}, invoice total ${invoice?.total} '
          'tax ${invoice?.tax} paid ${invoice?.paid}');
      expect((due, invoice?.total, invoice?.paid), (100, 100, 100));
    });
  },
      skip: knownDefect('KNOWN-DEFECT-D11-1: table totals ignore '
          'prices_include_tax'));
}
