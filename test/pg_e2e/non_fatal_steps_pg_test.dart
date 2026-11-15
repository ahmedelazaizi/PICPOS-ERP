@Tags(['needs_postgres'])
library;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/mappers/product_mapper.dart';
import 'package:postgres/postgres.dart' as pg;
import 'pg_world.dart';

Future<void> rejectInsert(AppDatabase db, String table) async {
  await db.customStatement('''
CREATE FUNCTION qa_reject_optional() RETURNS trigger LANGUAGE plpgsql AS
\$\$ BEGIN RAISE EXCEPTION 'qa injected optional failure' USING ERRCODE = '42P01'; END; \$\$
''');
  await db.customStatement(
    'CREATE TRIGGER qa_optional_failure BEFORE INSERT ON $table '
    'FOR EACH ROW EXECUTE FUNCTION qa_reject_optional()',
  );
}

void expectFailureLogged(String label) {
  expect(
    DiagnosticLogger.testLog.any(
      (line) =>
          line.contains('NONFATAL') &&
          line.contains(label) &&
          line.contains('qa injected optional failure'),
    ),
    isTrue,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'DEFECT-038 failed loyalty award leaves sale, stock and journal committed with repair note',
    () async {
      final w = await PgWorld.seed(await freshPg());
      await w.db
          .into(w.db.loyaltyPrograms)
          .insert(
            LoyaltyProgramsCompanion.insert(
              name: 'QA loyalty',
              pointsPerUnit: 1,
              redemptionRate: .01,
            ),
          );
      // Fail after the ledger insert, while creating the available-points balance.
      await rejectInsert(w.db, 'customer_loyalty_points');
      DiagnosticLogger.enableTestMode();
      await w.db.transaction(() async {
        final sale = await w.sales.completeSalesTransaction(
          SaleRequest(
            items: [w.line()],
            customerId: w.customer,
            warehouseId: w.warehouse,
            userId: w.user,
            paymentMethod: 'cash',
            paidAmount: 100,
            cashAmount: 100,
            cashSafeId: w.safe,
            taxEnabled: false,
          ),
        );
        expect(sale.isSuccess, isTrue, reason: sale.errorMessage);
        await w.db.setSetting('qa_sale_after_optional', 'committed');
      });
      expect(await w.db.getSettingValue('qa_sale_after_optional'), 'committed');
      expect((await w.db.getProductById(w.product))!.currentStock, 1999);
      expect(await w.scalar('SELECT count(*) FROM loyalty_transactions'), 0);
      expect(await w.scalar('SELECT count(*) FROM customer_loyalty_points'), 0);
      expect((await w.db.getSafeById(w.safe))!.balance, closeTo(100, .005));
      expect(
        await w.scalar(
          "SELECT count(*) FROM journal_entries WHERE reference_type='loyalty_earn'",
        ),
        0,
      );
      final repair = await w.db.select(w.db.failedAutoposts).get();
      expect(repair.single.referenceType, 'loyalty_earn');
      expect(repair.single.isResolved, isFalse);
      expect(
        await w.scalar(
          "SELECT count(*) FROM journal_entries WHERE reference_type IN ('sale', 'sales_invoice')",
        ),
        1,
      );
      expectFailureLogged('loyalty award');
      await w.balanced();
    },
  );

  test(
    'return survives failed optional receipt lookup SQL and commits refund and stock',
    () async {
      final w = await PgWorld.seed(await freshPg());
      final sale = await w.sell();
      expect(sale.isSuccess, isTrue, reason: sale.errorMessage);
      final invoice = (await w.db.getSalesInvoiceById(sale.invoiceId!))!;
      final item = (await w.db.getSalesInvoiceItems(sale.invoiceId!)).single;
      final product = (await w.db.getProductById(w.product))!;
      final returns = w.container.read(returnsRepositoryProvider);
      DiagnosticLogger.enableTestMode();
      await w.db.transaction(() async {
        expect(
          await returns.processSalesReturn(
            invoice: invoice,
            returnQuantities: {item.id: 1},
            productCache: {w.product: product.toEntity()},
            userId: w.user,
            userName: 'PG QA',
            isFullReturn: true,
          ),
          isTrue,
        );
        await w.db.customStatement(
          'ALTER TABLE safe_transactions RENAME TO qa_hidden_safe_transactions',
        );
        final receipt = await returns.getSalesReturnPrintData(
          invoiceNumber: invoice.invoiceNumber,
          returnTotal: 100,
          selectedInvoice: invoice,
          invoiceItems: [item],
          productCache: {w.product: product.toEntity()},
          returnQuantities: {item.id: 1},
        );
        expect(receipt, isNotNull);
        await w.db.setSetting('qa_return_after_optional', 'committed');
        await w.db.customStatement(
          'ALTER TABLE qa_hidden_safe_transactions RENAME TO safe_transactions',
        );
      });
      expect(
        await w.db.getSettingValue('qa_return_after_optional'),
        'committed',
      );
      expect((await w.db.getProductById(w.product))!.currentStock, 2000);
      expect((await w.db.getSafeById(w.safe))!.balance, closeTo(0, .005));
      expect(
        DiagnosticLogger.testLog.any(
          (line) =>
              line.contains('return receipt voucher') && line.contains('42P01'),
        ),
        isTrue,
      );
      await w.balanced();
    },
  );

  test(
    'shift close survives failed optional activity SQL inside enclosing transaction',
    () async {
      final w = await PgWorld.seed(await freshPg());
      final shift = (await w.db.getCurrentOpenShift(w.user))!;
      await rejectInsert(w.db, 'activity_logs');
      DiagnosticLogger.enableTestMode();
      await w.db.transaction(() async {
        await w.db.closeShiftWithAudit(shift.id, 0);
        await w.db.setSetting('qa_shift_after_optional', 'committed');
      });
      expect(
        await w.db.getSettingValue('qa_shift_after_optional'),
        'committed',
      );
      final closed = await (w.db.select(
        w.db.shifts,
      )..where((s) => s.id.equals(shift.id))).getSingle();
      expect(closed.status, 'closed');
      expectFailureLogged('shift activity shift_close');
      await w.balanced();
    },
  );

  test(
    'direct return DAO rolls back document and stock when loyalty reversal fails',
    () async {
      final w = await PgWorld.seed(await freshPg());
      await w.db
          .into(w.db.loyaltyPrograms)
          .insert(
            LoyaltyProgramsCompanion.insert(
              name: 'QA loyalty',
              pointsPerUnit: 1,
              redemptionRate: .01,
            ),
          );
      final sale = await w.sell(method: 'credit');
      expect(sale.isSuccess, isTrue, reason: sale.errorMessage);
      await rejectInsert(w.db, 'loyalty_transactions');
      await expectLater(
        w.db.createSalesInvoice(
          customerId: w.customer,
          warehouseId: w.warehouse,
          userId: w.user,
          subtotal: 100,
          discount: 0,
          tax: 0,
          total: 100,
          paid: 0,
          paymentMethod: 'credit',
          saleType: 'return',
          items: [
            SalesInvoiceItemsCompanion(
              productId: Value(w.product),
              quantity: const Value(1),
              unitPrice: const Value(100),
              total: const Value(100),
              costPrice: const Value(60),
            ),
          ],
        ),
        throwsA(
          isA<pg.ServerException>().having((e) => e.code, 'SQLSTATE', '42P01'),
        ),
      );
      expect(await w.scalar('SELECT count(*) FROM sales_invoices'), 1);
      expect((await w.db.getProductById(w.product))!.currentStock, 1999);
      expect((await w.db.getPartyById(w.customer))!.balance, 100);
      expect(
        await w.scalar(
          "SELECT count(*) FROM journal_entries WHERE reference_type='sales_return'",
        ),
        0,
      );
      await w.balanced();
    },
  );

  test(
    'loyalty reversal SQL failure propagates and rolls back outer money marker',
    () async {
      final w = await PgWorld.seed(await freshPg());
      await w.db
          .into(w.db.loyaltyPrograms)
          .insert(
            LoyaltyProgramsCompanion.insert(
              name: 'QA loyalty',
              pointsPerUnit: 1,
              redemptionRate: .01,
            ),
          );
      final sale = await w.sell(method: 'credit');
      expect(sale.isSuccess, isTrue, reason: sale.errorMessage);
      await rejectInsert(w.db, 'loyalty_transactions');
      await expectLater(
        w.db.transaction(() async {
          await w.db.setSetting('qa_fatal_return', 'must roll back');
          await w.db.reverseLoyaltyForReturn(
            originalInvoiceId: sale.invoiceId!,
            returnAmount: 100,
            returnRef: 'qa-fatal',
            isFull: true,
          );
        }),
        throwsA(
          isA<pg.ServerException>().having((e) => e.code, 'SQLSTATE', '42P01'),
        ),
      );
      expect(await w.db.getSettingValue('qa_fatal_return'), isNull);
      expect(
        await w.scalar(
          "SELECT count(*) FROM loyalty_transactions WHERE type='pending_cancel'",
        ),
        0,
      );
    },
  );
}
