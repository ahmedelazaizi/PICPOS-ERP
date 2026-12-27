@Tags(['pg'])
library;

// CON-AN (batch 2) on PostgreSQL: the SRET-3 scenario reversed with option (d),
// the explicit second-attempt rejection and the atomic rollback (nested
// transactions behave differently on PG). Run only against a disposable
// picpos_qa_conam_* database on 127.0.0.1:55432.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/daos/sales_return_leg_posting.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/data/repositories/treasury_repository_impl.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/return_reversal_request.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/returns/sales_return_reversal_service.dart';

import '_support/pg_fixture.dart';
import '../helpers/shift_drawer_fixture.dart';

const _codes = ['4211', '2121', '111-00001', '1136', '5211', '4318'];

void main() {
  late PgTestFixture fx;
  late AppDatabase db;
  late ProviderContainer container;
  late int exec, approver, warehouse, safe, p1, p3, invoiceId, shiftId;
  late String sret3;

  Future<void> officeReturn(int productId) async {
    final items = await db.getSalesInvoiceItems(invoiceId);
    final it = items.firstWhere((i) => i.productId == productId);
    final pr = (await db.getProductById(productId))!;
    final ok = await container.read(returnsRepositoryProvider).processSalesReturn(
      invoice: (await db.getSalesInvoiceById(invoiceId))!,
      returnQuantities: {it.id: 1},
      productCache: {
        productId: ProductEntity(id: pr.id, name: pr.name, code: pr.code,
            salePrice: pr.salePrice, costPrice: pr.costPrice,
            currentStock: pr.currentStock, minStock: pr.minStock,
            trackInventory: pr.trackInventory)
      },
      reason: 'pg', userId: exec, userName: 'exec', isFullReturn: false,
    );
    expect(ok, isTrue);
  }

  setUp(() async {
    final uri = Uri.parse(Platform.environment['PG_TEST_DSN'] ?? '');
    expect('${uri.host}:${uri.port}', '127.0.0.1:55432');
    expect(uri.pathSegments.single, startsWith('picpos_qa_conam_'));
    fx = await bootPgTestSchema();
    db = fx.db;
    await db.syncDefaultAccounts();
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      accountingServiceProvider.overrideWith((ref) => AccountingService(
            ref.watch(accountingRepositoryProvider),
            ref.watch(partiesRepositoryProvider),
            TreasuryRepositoryImpl(db, ref),
            ref.watch(productRepositoryProvider),
            ref.watch(inventoryRepositoryProvider),
            ref.watch(settingsRepositoryProvider),
            ref.watch(auditRepositoryProvider),
          )),
    ]);
    exec = await _user(db, 'exec', [
      PermissionCodes.salesReturnDelete, PermissionCodes.posReturn,
      PermissionCodes.voidPaidInvoice, PermissionCodes.posDiscount,
      PermissionCodes.posPriceEdit, PermissionCodes.posExchange,
    ]);
    approver = await _user(db, 'approver', [PermissionCodes.accountingJournalApprove]);
    warehouse = (await db.getDefaultWarehouse())!.id;
    safe = (await db.getDefaultSafeByType('cash'))!.id;
    await db.setSetting('invoice_edit_policy', 'open');
    await giveTill(db, exec);
    shiftId = await db.openShift(exec, 0);
    p1 = await _product(db, 'PGRV-1', warehouse);
    final p2 = await _product(db, 'PGRV-2', warehouse);
    p3 = await _product(db, 'PGRV-3', warehouse);
    CartItemEntity line(int p) => CartItemEntity(
        productId: p, productName: 'p$p', productCode: 'c$p', quantity: 1, unitPrice: 5);
    final sale = await SalesTransactionOrchestrator(
            db, container.read(accountingServiceProvider))
        .completeSalesTransaction(SaleRequest(
            items: [line(p1), line(p2), line(p3)], warehouseId: warehouse,
            userId: exec, paymentMethod: 'cash', paidAmount: 100,
            taxEnabled: true, cashSafeId: safe));
    expect(sale.isSuccess, isTrue, reason: sale.errorMessage);
    invoiceId = sale.invoiceId!;
    await officeReturn(p1);
    final orig = (await db.getSalesInvoiceById(invoiceId))!;
    final docId = await db.transaction(() async {
      final id = await db.createSalesInvoice(
        deferAutoPost: true, warehouseId: warehouse, userId: exec,
        subtotal: 5, discount: 0, tax: 0, total: 5, paid: 5,
        paymentMethod: 'cash', saleType: 'return',
        notes: localReturnLinkNote(orig.id, originalGlobalId: orig.globalId),
        items: [SalesInvoiceItemsCompanion.insert(invoiceId: 0, productId: p3,
            quantity: 1, unitPrice: 5, total: 5, costPrice: const Value(4))],
      );
      await db.reverseAndPostReturnLeg(original: orig, returnId: id);
      return id;
    });
    Future<void> hide(bool v) => (db.update(db.salesInvoices)..where((s) => s.id.equals(docId)))
        .write(SalesInvoicesCompanion(isDeleted: Value(v)));
    await hide(true);
    await officeReturn(p3); // the over-return (cap hides the phone document)
    await hide(false);
    sret3 = (await _one(db, "SELECT voucher_number AS v FROM safe_transactions WHERE reference_type = 'sales_return' ORDER BY id DESC LIMIT 1")).read<String>('v');
    await db.customStatement('UPDATE products SET cost_price = 9');
    final bal = (await db.getSafeById(safe))!.balance;
    await db.closeShiftWithAudit(shiftId, bal + 5.7);
  });
  tearDown(() async {
    container.dispose();
    await fx.tearDown();
  });

  Future<Map<String, double>> nets() async => {
        for (final c in _codes)
          c: (await _one(db, 'SELECT COALESCE(SUM(l.debit - l.credit), 0) AS n FROM journal_entry_lines l '
                  "JOIN journal_entries e ON e.id = l.entry_id JOIN accounts a ON a.id = l.account_id "
                  "WHERE e.is_deleted = false AND a.code = '$c'")).read<double>('n'),
      };
  Future<Map<String, int>> counts() async => {
        for (final t in ['journal_entries', 'journal_entry_lines', 'stock_movements', 'activity_logs', 'safe_transactions'])
          t: (await _one(db, 'SELECT COUNT(*) AS n FROM $t')).read<int>('n'),
      };
  ReturnReversalRequest req() => ReturnReversalRequest(
      originalInvoiceId: invoiceId, returnVoucher: sret3,
      cashSide: ReturnReversalCashSide.shiftSurplus, shiftId: shiftId,
      reason: 'إرجاع زائد سمح به خلل حد الكمية', executedBy: exec, approvedBy: approver);

  test('SRET-3 on PostgreSQL: mirror R1, R2 on 4318, -1 at historical cost, second attempt throws', () async {
    final before = await nets();
    final stock = (await db.getProductById(p3))!.currentStock;
    final res = await SalesReturnReversalService(db).reverse(req());
    final r1 = await _lines(db, res.mirrorEntryId), r2 = await _lines(db, res.cashEntryId);
    final srcId = (await _one(db, 'SELECT reference_id AS r FROM journal_entries WHERE id = ${res.mirrorEntryId}')).read<int>('r');
    final src = await _lines(db, srcId);
    expect(r1, [for (final s in src) '${s.split(':')[0]}:${s.split(':')[2]}:${s.split(':')[1]}']);
    expect(r2, ['4318:5.7:0.0', '111-00001:0.0:5.7']);
    final after = await nets();
    const expected = {'4211': -5.0, '2121': -0.7, '111-00001': 0.0, '1136': -4.0, '5211': 4.0, '4318': 5.7};
    for (final c in _codes) {
      expect(after[c]! - before[c]!, closeTo(expected[c]!, 0.0005), reason: 'account $c');
    }
    final mv = await _one(db, "SELECT quantity AS q, unit_cost AS u, reference_id AS r FROM stock_movements WHERE movement_type = 'return_cancel'");
    expect([mv.read<double>('q'), mv.read<double>('u'), mv.read<int>('r')], [-1.0, 4.0, invoiceId]);
    expect((await db.getProductById(p3))!.currentStock, stock - 1);
    expect(await db.getReturnedBaseQtyByProduct(invoiceId), {p1: 1.0, p3: 1.0});
    final c = await counts();
    await expectLater(SalesReturnReversalService(db).reverse(req()), throwsA(isA<ReturnAlreadyReversedException>()));
    expect(await counts(), c);
  });

  test('atomic on PostgreSQL: failure after the stock write leaves zero rows', () async {
    final before = await counts(), n0 = await nets();
    final stock = (await db.getProductById(p3))!.currentStock;
    await expectLater(
        SalesReturnReversalService(db, debugAfterStockWrite: () async => throw StateError('boom')).reverse(req()),
        throwsStateError);
    expect(await counts(), before);
    expect(await nets(), n0);
    expect((await db.getProductById(p3))!.currentStock, stock);
    await SalesReturnReversalService(db).reverse(req());
  });

}

Future<QueryRow> _one(AppDatabase db, String sql) => db.customSelect(sql).getSingle();

/// `account:debit:credit` per line, in insertion order.
Future<List<String>> _lines(AppDatabase db, int entryId) async => [
      for (final r in await db.customSelect(
          'SELECT a.code AS code, l.debit AS d, l.credit AS c FROM journal_entry_lines l '
          'JOIN accounts a ON a.id = l.account_id WHERE l.entry_id = $entryId ORDER BY l.id').get())
        '${r.read<String>('code')}:${r.read<double>('d')}:${r.read<double>('c')}',
    ];

Future<int> _product(AppDatabase db, String code, int warehouse) async {
  final id = await db.insertProduct(ProductsCompanion.insert(
      code: code, name: code, salePrice: const Value(5),
      costPrice: const Value(4), trackInventory: const Value(true)));
  await db.adjustStock(productId: id, warehouseId: warehouse, quantity: 10,
      type: 'in', unitCost: 4, notes: 'opening');
  return id;
}

Future<int> _user(AppDatabase db, String name, List<String> codes) async {
  final role = await db.into(db.roles).insert(
      RolesCompanion.insert(name: 'pgrv-$name', isSystemRole: const Value(false)));
  for (final c in codes) {
    final p = await (db.select(db.permissions)..where((x) => x.code.equals(c))).getSingle();
    await db.addPermissionToRole(role, p.id);
  }
  return db.createUser(username: 'pgrv_$name', password: 'pgrv-pw-$name-9',
      displayName: name, roleId: role);
}
