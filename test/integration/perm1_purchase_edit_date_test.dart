// PERM-1: the purchase form's date is not dropped silently on an edit — a
// different day is refused; the same day saves as before.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';

import '../integration_pg/_support/fix40_settled_invoice.dart';

void main() {
  test('an edit on another day is refused; the same day is saved', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final v = (await SettledInvoice.create(db)).v;
    addTearDown(v.f.container.dispose);
    final c = await v.buy('supplier');
    final repo = v.f.container.read(purchasesRepositoryProvider);
    final stored = (await db.getPurchaseInvoiceById(c.invoiceId))!;

    Future<void> save(DateTime date, String notes) => repo.updateInvoice(
          UpdatePurchaseInvoiceParams(
              invoiceId: c.invoiceId,
              supplierId: c.partyId,
              warehouseId: v.f.warehouseId,
              userId: v.f.userId,
              date: date,
              notes: notes,
              paid: 0,
              paymentMethod: 'credit',
              items: [
                PurchaseItemParams(
                    productId: v.f.productId,
                    quantity: 10,
                    unitCost: 100,
                    salePrice: 0,
                    taxRate: 0,
                    taxAmount: 0),
              ]),
        );

    await expectLater(
        save(stored.invoiceDate.subtract(const Duration(days: 3)), 'moved'),
        throwsA(predicate((e) => '$e'.contains('تاريخ فاتورة شراء'))));
    final kept = (await db.getPurchaseInvoiceById(c.invoiceId))!;
    expect((kept.invoiceDate, kept.notes), (stored.invoiceDate, stored.notes));

    await save(stored.invoiceDate, 'same day');
    expect((await db.getPurchaseInvoiceById(c.invoiceId))!.notes, 'same day');
  });
}
