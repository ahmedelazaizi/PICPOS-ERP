// Item 3 — a no-invoice quick return of an item never sold on this system:
// default keeps the anti-fraud cap but with an ACTIONABLE message; with the
// policy `pos_no_invoice_return_require_sold=false` it restocks with no prior
// sale or purchase, at the current average cost, with balanced entries.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/no_invoice_return_policy.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart'
    show SaleResult;

import 'scenario_world.dart';

void main() {
  late ScenarioWorld w;
  setUp(() async {
    w = await ScenarioWorld.create();
    await w.db.setSetting('enable_negative_sales', 'true');
  });
  tearDown(() => w.dispose());

  Future<SaleResult> noInvReturn(int p, double q) =>
      w.sales.completeSalesTransaction(SaleRequest(
        items: [w.line(p, q, 10)],
        warehouseId: w.warehouseId,
        userId: w.userId,
        paymentMethod: 'cash',
        paidAmount: q * 10,
        cashAmount: q * 10,
        taxEnabled: false,
        isReturn: true,
        saleType: 'return',
        cashSafeId: w.cashSafeId,
      ));

  test('the DAO literal key equals the policy constant', () {
    expect(kNoInvoiceReturnRequireSoldKey, 'pos_no_invoice_return_require_sold');
  });

  test('default: never-sold item is refused with an actionable message',
      () async {
    final p = await w.addProduct('NS-1', price: 10, cost: 4, stock: 0);
    final r = await noInvReturn(p, 2);
    expect(r.isSuccess, isFalse);
    expect(r.errorMessage, contains('المتاح: 0'));
    expect(r.errorMessage, contains('اشتراط سبق البيع'),
        reason: 'the message must tell the cashier/admin what to change');
  });

  test('policy off: item never sold/purchased is restocked at current cost',
      () async {
    await w.db.setSetting(kNoInvoiceReturnRequireSoldKey, 'false');
    final p = await w.addProduct('NS-2', price: 10, cost: 4, stock: 0);
    final safe = await w.safeBalance();
    final r = await noInvReturn(p, 2);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    expect(await w.stock(p), closeTo(2, kEps));
    expect(await w.whQty(p, w.warehouseId), closeTo(2, kEps));
    expect((await w.db.getProductById(p))!.costPrice, closeTo(4, kEps));
    expect(await w.safeBalance(), closeTo(safe - 20, kEps));
    expect(await w.unbalancedEntries(), isEmpty);
  });
}
