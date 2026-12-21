import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';

import '../scenarios/scenario_world.dart';

void main() {
  test('open invoice lookup excludes positive-total return documents', () async {
    final world = await ScenarioWorld.create();
    addTearDown(world.dispose);
    final customer = await world.addCustomer('Return allocation customer');
    final product = await world.addProduct('Return allocation product',
        price: 5, cost: 1, stock: 4);
    await world.sell([world.line(product, 1, 5)],
        customerId: customer, method: 'credit');
    final open = await world.db.getOpenInvoicesForParty(
        partyId: customer, forSupplier: false);
    expect(open, hasLength(1));
    await (world.db.update(world.db.salesInvoices)
          ..where((invoice) => invoice.id.equals(open.single.id)))
        .write(const SalesInvoicesCompanion(saleType: Value('return')));
    expect(
        await world.db.getOpenInvoicesForParty(
            partyId: customer, forSupplier: false),
        isEmpty);
  });
}
