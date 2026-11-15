@Tags(['needs_postgres'])
library;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/quotations/quotation_conversion_service.dart';
import 'package:picpos_erp/data/mappers/product_mapper.dart';
import 'pg_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'fresh PG schema seeds and reopens with permissions and role grants',
    () async {
      final db = await freshPg();
      final w = await PgWorld.seed(db);
      final codes = (await db.select(db.permissions).get())
          .map((p) => p.code)
          .toSet();
      expect(
        codes,
        containsAll(PermissionCodes.masterList.map((p) => p['code']!)),
      );
      expect(
        await db.userHasPermission(w.user, PermissionCodes.posPaymentCredit),
        isTrue,
      );
      final role = await db
          .into(db.roles)
          .insert(RolesCompanion.insert(name: 'PG restricted'));
      final actor = await db.createUser(
        username: 'pg_restricted',
        password: 'qa-only',
        displayName: 'Restricted',
        roleId: role,
      );
      expect(
        await db.userHasPermission(actor, PermissionCodes.posPaymentCredit),
        isFalse,
      );
      final permission =
          await (db.select(db.permissions)
                ..where((p) => p.code.equals(PermissionCodes.posPaymentCredit)))
              .getSingle();
      await db.addPermissionToRole(role, permission.id);
      expect(
        await db.userHasPermission(actor, PermissionCodes.posPaymentCredit),
        isTrue,
      );
      await db.removePermissionFromRole(role, permission.id);
      expect(
        await db.userHasPermission(actor, PermissionCodes.posPaymentCredit),
        isFalse,
      );
      final reopened = extraPg();
      addTearDown(reopened.close);
      expect(
        await reopened.userHasPermission(
          w.user,
          PermissionCodes.posPaymentCredit,
        ),
        isTrue,
      );
      expect((await reopened.getProductById(w.product))!.currentStock, 2000);
    },
  );

  for (final method in ['cash', 'credit', 'mixed']) {
    test(
      '$method sale posts once; safes, party, stock and sales report reconcile',
      () async {
        final w = await PgWorld.seed(await freshPg());
        final cashBefore = (await w.db.getSafeById(w.safe))!.balance;
        final bankBefore = (await w.db.getSafeById(w.bank))!.balance;
        final result = await w.sell(method: method);
        expect(result.isSuccess, isTrue, reason: result.errorMessage);
        final id = result.invoiceId!;
        expect((await w.db.getProductById(w.product))!.currentStock, 1999);
        expect(
          await w.scalar(
            "SELECT count(*) FROM journal_entries WHERE reference_id=$id "
            "AND reference_type IN ('sale','sales_invoice') AND NOT is_deleted",
          ),
          1,
        );
        expect(
          (await w.db.getSafeById(w.safe))!.balance - cashBefore,
          method == 'cash'
              ? 100
              : method == 'mixed'
              ? 40
              : 0,
        );
        expect(
          (await w.db.getSafeById(w.bank))!.balance - bankBefore,
          method == 'mixed' ? 60 : 0,
        );
        expect(
          (await w.db.getPartyById(w.customer))!.balance,
          method == 'credit' ? 100 : 0,
        );
        final receivable = await w.scalar(
          "SELECT coalesce(sum(l.debit-l.credit),0) "
          "FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id "
          "WHERE a.code LIKE '1121%'",
        );
        expect(receivable, closeTo(method == 'credit' ? 100 : 0, .005));
        for (final safeId in [w.safe, w.bank]) {
          final safe = (await w.db.getSafeById(safeId))!;
          final code = safe.safeType == 'bank' ? '1112' : '1111';
          final ledger = await w.scalar(
            'SELECT coalesce(sum(l.debit-l.credit),0) '
            'FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id '
            "WHERE ${safe.linkedAccountId != null ? 'a.id=${safe.linkedAccountId}' : "a.code='$code'"}",
          );
          expect(ledger, closeTo(safe.balance, .005), reason: 'safe=$safeId');
        }
        final report = await w.db.getSalesAnalytics(
          DateTime.now().subtract(const Duration(days: 1)),
          DateTime.now().add(const Duration(days: 1)),
        );
        final revenue = await w.scalar(
          "SELECT coalesce(sum(l.credit-l.debit),0) "
          "FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id WHERE a.code='4121'",
        );
        expect(report.totalSales, closeTo(revenue, .005));
        await w.balanced();
      },
    );
  }

  test(
    'cash sale return restores stock, refunds cash and reverses revenue',
    () async {
      final w = await PgWorld.seed(await freshPg());
      final before = (await w.db.getSafeById(w.safe))!.balance;
      final sale = await w.sell();
      expect(sale.isSuccess, isTrue, reason: sale.errorMessage);
      final item = (await w.db.getSalesInvoiceItems(sale.invoiceId!)).single;
      final product = (await w.db.getProductById(w.product))!;
      // Same repository and real ProductEntity mapping as the application.
      final ok = await w.container
          .read(returnsRepositoryProvider)
          .processSalesReturn(
            invoice: (await w.db.getSalesInvoiceById(sale.invoiceId!))!,
            returnQuantities: {item.id: 1},
            productCache: {w.product: product.toEntity()},
            userId: w.user,
            userName: 'PG QA',
            isFullReturn: true,
          );
      expect(ok, isTrue);
      expect((await w.db.getProductById(w.product))!.currentStock, 2000);
      expect((await w.db.getSafeById(w.safe))!.balance, closeTo(before, .005));
      expect(
        await w.scalar(
          "SELECT coalesce(sum(l.credit-l.debit),0) FROM journal_entry_lines l "
          "JOIN accounts a ON a.id=l.account_id WHERE a.code IN ('4121','4211')",
        ),
        closeTo(0, .005),
      );
      await w.balanced();
    },
  );

  test(
    'quick return after a real sale respects sale cap and refunds the linked safe account',
    () async {
      final w = await PgWorld.seed(await freshPg());
      final sale = await w.sell();
      expect(sale.isSuccess, isTrue, reason: sale.errorMessage);
      final returned = await w.sales.completeSalesTransaction(
        SaleRequest(
          items: [w.line()],
          warehouseId: w.warehouse,
          userId: w.user,
          paymentMethod: 'cash',
          paidAmount: 100,
          cashAmount: 100,
          cashSafeId: w.safe,
          isReturn: true,
          saleType: 'return',
          taxEnabled: false,
        ),
      );
      expect(returned.isSuccess, isTrue, reason: returned.errorMessage);
      final safe = (await w.db.getSafeById(w.safe))!;
      expect(safe.balance, closeTo(0, .005));
      expect((await w.db.getProductById(w.product))!.currentStock, 2000);
      expect(safe.linkedAccountId, isNotNull);
      final linkedNet = await w.scalar(
        'SELECT coalesce(sum(debit-credit),0) '
        'FROM journal_entry_lines WHERE account_id=${safe.linkedAccountId}',
      );
      expect(linkedNet, closeTo(safe.balance, .005));
      await w.balanced();
    },
  );

  test(
    'credit purchase including zero-cost bonus lowers WAC and matches payable',
    () async {
      final w = await PgWorld.seed(await freshPg(), stock: 100);
      final bonus = await w.db.insertProduct(
        ProductsCompanion.insert(
          code: 'PG-BONUS',
          name: 'Bonus',
          costPrice: const Value(10),
        ),
      );
      await w.container
          .read(inventoryServiceProvider)
          .createOpeningBalanceBond(
            warehouseId: w.warehouse,
            userId: w.user,
            items: [
              InventoryBondItemsCompanion.insert(
                bondId: 0,
                productId: bonus,
                quantity: 100,
                unitCost: const Value(10),
              ),
            ],
          );
      final id = await w.container
          .read(purchasesRepositoryProvider)
          .createInvoice(
            CreatePurchaseInvoiceParams(
              supplierId: w.supplier,
              warehouseId: w.warehouse,
              paid: 0,
              paymentMethod: 'credit',
              userId: w.user,
              items: [
                PurchaseItemParams(
                  productId: w.product,
                  quantity: 10,
                  unitCost: 60,
                  salePrice: 100,
                  taxRate: 0,
                  taxAmount: 0,
                ),
                PurchaseItemParams(
                  productId: bonus,
                  quantity: 15,
                  unitCost: 0,
                  salePrice: 10,
                  taxRate: 0,
                  taxAmount: 0,
                ),
              ],
            ),
          );
      expect((await w.db.getPurchaseInvoiceById(id))!.total, 600);
      final b = (await w.db.getProductById(bonus))!;
      expect(b.currentStock, 115);
      expect(b.costPrice, closeTo(1000 / 115, .005));
      final payable = await w.scalar(
        "SELECT coalesce(sum(l.credit-l.debit),0) FROM journal_entry_lines l "
        "JOIN accounts a ON a.id=l.account_id WHERE a.code LIKE '2111%'",
      );
      expect(payable, closeTo(600, .005));
      expect(
        (await w.db.getPartyById(w.supplier))!.balance,
        closeTo(payable, .005),
      );
      await w.balanced();
    },
  );

  test(
    'transfer preserves global stock and shift closes after a sale',
    () async {
      final w = await PgWorld.seed(await freshPg());
      final target = await w.db
          .into(w.db.warehouses)
          .insert(WarehousesCompanion.insert(name: 'PG destination'));
      await w.db.transferStock(
        fromWarehouseId: w.warehouse,
        toWarehouseId: target,
        userId: w.user,
        items: [
          {'productId': w.product, 'quantity': 5.0},
        ],
      );
      expect((await w.db.getProductById(w.product))!.currentStock, 2000);
      final balance =
          await (w.db.select(w.db.inventoryBalances)..where(
                (b) =>
                    b.productId.equals(w.product) &
                    b.warehouseId.equals(target),
              ))
              .getSingle();
      expect(balance.quantity, 5);
      final sale = await w.sell();
      expect(sale.isSuccess, isTrue, reason: sale.errorMessage);
      final shift = await (w.db.select(
        w.db.shifts,
      )..where((s) => s.userId.equals(w.user))).getSingle();
      await w.db.closeShiftWithAudit(shift.id, 100);
      final closed = await (w.db.select(
        w.db.shifts,
      )..where((s) => s.id.equals(shift.id))).getSingle();
      expect(closed.endTime, isNotNull);
      await w.balanced();
    },
  );

  test(
    'quotation converts to exactly one posted invoice and cannot convert twice',
    () async {
      final w = await PgWorld.seed(await freshPg());
      final repo = w.container.read(quotationsRepositoryProvider);
      final id = await repo.saveQuotation(
        items: [w.line()],
        customerId: null,
        warehouseId: w.warehouse,
        userId: w.user,
        subtotal: 100,
        discount: 0,
        tax: 0,
        total: 100,
      );
      final service = QuotationConversionService(
        w.db,
        w.sales.completeSalesTransaction,
      );
      await service.convertDirect(
        quotationId: id,
        userId: w.user,
        warehouseId: w.warehouse,
      );
      final quote = (await repo.getQuotationWithDetails(id))!;
      expect(quote.status, 'converted');
      expect(await w.scalar('SELECT count(*) FROM sales_invoices'), 1);
      final again = await service.convertDirect(
        quotationId: id,
        userId: w.user,
        warehouseId: w.warehouse,
      );
      expect(again.alreadyConverted, isTrue);
      expect(await w.scalar('SELECT count(*) FROM sales_invoices'), 1);
      await w.balanced();
    },
  );
}
