import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'qa_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // DEFECT-036: no original invoice; exhaust cash, then bank, then AR.
  for (final paid in [60.0, 80.0, 100.0]) {
    test(
      'unlinked mixed return deducts 80 from cash-bank-AR with paid=$paid',
      () async {
        final q = await QaWorld.create();
        addTearDown(q.dispose);
        await q.db.ensureAccountPurposeConfiguration();
        final cat = await q.seedCatalog();
        final user = await q.user(QaRole.admin);
        await q.openShift(user, opening: 100);
        await q.sell(user, [q.line(cat.a, 1, 100)]);
        final customer = await q.addCustomer('عميل مرتجع سريع مختلط');
        final program = await q.db
            .into(q.db.loyaltyPrograms)
            .insert(
              LoyaltyProgramsCompanion.insert(
                name: 'ولاء',
                pointsPerUnit: 10,
                redemptionRate: .1,
              ),
            );
        await q.db.adjustLoyaltyPointsManual(
          customerId: customer,
          programId: program,
          points: 200,
        );
        final bankSafeId = (await q.db.getDefaultSafeByType('bank'))!.id;
        final cashBefore = (await q.db.getSafeById(q.cashSafeId))!.balance;
        final bankBefore = (await q.db.getSafeById(bankSafeId))!.balance;
        final partyBefore = (await q.db.getPartyById(customer))!.balance;
        final costBefore = (await q.db.getProductById(cat.a))!.costPrice;
        final rid = await q.db.createSalesInvoice(
          customerId: customer,
          warehouseId: q.warehouseId,
          userId: user.id,
          subtotal: 100,
          discount: 0,
          tax: 0,
          total: 100,
          paid: paid,
          paymentMethod: 'mixed',
          cashAmount: 30,
          bankAmount: paid - 30,
          cashSafeId: q.cashSafeId,
          bankSafeId: bankSafeId,
          saleType: 'return',
          items: [
            SalesInvoiceItemsCompanion(
              productId: Value(cat.a),
              quantity: const Value(1),
              unitPrice: const Value(100),
              total: const Value(100),
              costPrice: Value(costBefore),
            ),
          ],
        );
        expect((await q.db.getSafeById(q.cashSafeId))!.balance, cashBefore);
        expect(
          bankBefore - (await q.db.getSafeById(bankSafeId))!.balance,
          (paid - 80).clamp(0, 100),
        );
        expect(
          partyBefore - (await q.db.getPartyById(customer))!.balance,
          (100 - paid).clamp(0, 20),
        );
        expect(
          (await q.db.getSalesInvoiceById(rid))!.paid,
          (paid - 80).clamp(0, 100),
        );
        expect(await q.db.loyaltyBalanceForCustomer(customer), 0);
        expect((await q.db.getProductById(cat.a))!.costPrice, costBefore);
        final journal = await q.db
            .customSelect(
              "SELECT sum(l.debit)-sum(l.credit) AS difference FROM journal_entry_lines l JOIN journal_entries e ON e.id=l.entry_id WHERE e.reference_type='sales_return' AND e.reference_id=$rid",
            )
            .getSingle();
        expect(
          (journal.data['difference'] as num).toDouble(),
          closeTo(0, .001),
        );
      },
    );
  }
}
