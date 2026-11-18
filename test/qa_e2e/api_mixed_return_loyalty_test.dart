import 'dart:convert';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'qa_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'DEFECT-036 API mixed return derives tender from server without client split fields',
    () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      await q.db.ensureAccountPurposeConfiguration();
      final cat = await q.seedCatalog();
      final user = await q.user(QaRole.admin);
      await q.openShift(user, opening: 100);
      final customer = await q.addCustomer('عميل مرتجع API مختلط');
      final program = await q.db
          .into(q.db.loyaltyPrograms)
          .insert(
            LoyaltyProgramsCompanion.insert(
              name: 'ولاء',
              pointsPerUnit: 10,
              redemptionRate: .1,
            ),
          );
      final sale = await q.sell(
        user,
        [q.line(cat.a, 1, 100)],
        customerId: customer,
        method: 'mixed',
        cash: 40,
        bank: 60,
      );
      final original = (await q.db.getSalesInvoiceById(sale))!;
      await q.db.adjustLoyaltyPointsManual(
        customerId: customer,
        programId: program,
        points: -800,
      );
      final bank = (await q.db.getDefaultSafeByType('bank'))!.id;
      final cashBefore = (await q.db.getSafeById(q.cashSafeId))!.balance;
      final bankBefore = (await q.db.getSafeById(bank))!.balance;
      final response = await ApiSalesHandler(q.db, {}).postSalesReturn(
        Request(
          'POST',
          Uri.parse('http://localhost/api/sales/return'),
          context: {ApiUserCtx.userIdKey: user.id},
          body: jsonEncode({
            'globalId': 'sol-api-mixed-return',
            'originalInvoiceId': original.id,
            'originalInvoiceGlobalId': original.globalId,
            'customerId': customer,
            'warehouseId': q.warehouseId,
            'userId': user.id,
            'subtotal': 100,
            'total': 100,
            'paid': 100,
            'paymentMethod': 'mixed',
            'items': [
              {
                'productId': cat.a,
                'quantity': 1,
                'unitPrice': 100,
                'total': 100,
              },
            ],
          }),
        ),
      );
      expect(response.statusCode, 200, reason: await response.readAsString());
      expect((await q.db.getSafeById(q.cashSafeId))!.balance, cashBefore);
      expect(bankBefore - (await q.db.getSafeById(bank))!.balance, 20);
      expect((await q.db.getPartyById(customer))!.balance, 0);
      final receipt = await q.w.container
          .read(returnsRepositoryProvider)
          .getSalesReturnPrintData(
            invoiceNumber: original.invoiceNumber,
            returnTotal: 100,
          );
      expect(receipt!.cashRefund, 0);
      expect(receipt.bankRefund, 20);
    },
  );
}
