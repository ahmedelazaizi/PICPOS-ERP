import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';

import 'qa_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final available in [200, 0, 1000]) {
    test(
      '[DEFECT-037] receipt reflects persisted loyalty shortfall with $available points available',
      () async {
        final q = await QaWorld.create();
        addTearDown(q.dispose);
        await q.db.ensureAccountPurposeConfiguration();
        final cat = await q.seedCatalog();
        final cashier = await q.user(QaRole.admin);
        await q.openShift(cashier, opening: 100);
        final customer = await q.addCustomer('عميل إيصال ولاء');
        final program = await q.db
            .into(q.db.loyaltyPrograms)
            .insert(
              LoyaltyProgramsCompanion.insert(
                name: 'ولاء',
                pointsPerUnit: 10,
                redemptionRate: 0.1,
                minRedeemPoints: const Value(100),
              ),
            );
        final sale = await q.sell(cashier, [
          q.line(cat.a, 1, 100),
        ], customerId: customer);
        final original = (await q.db.getSalesInvoiceById(sale))!;
        if (available < 1000) {
          await q.db.adjustLoyaltyPointsManual(
            customerId: customer,
            programId: program,
            points: available - 1000,
          );
        }
        expect(
          await q.returnInvoice(cashier, sale, {cat.a: 1}, full: true),
          isTrue,
        );
        // تغيير الرصيد بعد المرتجع لا يغيّر إيصالاً صدر بالفعل.
        await q.db.adjustLoyaltyPointsManual(
          customerId: customer,
          programId: program,
          points: 5000,
        );
        final receipt = await q.w.container
            .read(returnsRepositoryProvider)
            .getSalesReturnPrintData(
              invoiceNumber: original.invoiceNumber,
              returnTotal: 100,
            );
        expect(receipt, isNotNull);
        expect(receipt!.cashRefund, closeTo(available / 10, 0.001));
        expect(receipt.bankRefund, 0);
        expect(receipt.returnVoucherNumber, startsWith('SRET-'));
      },
    );
  }
}
