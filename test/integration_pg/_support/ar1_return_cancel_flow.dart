// AR-1: what is still open on an invoice, driven through the real sale, return
// and cancel services (no seeded rows). Runs on SQLite (test/integration) and
// PostgreSQL.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/extensions/return_memo_dedup_extension.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/data/repositories/treasury_repository_impl.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';

import 'ar1_open_balance_scenarios.dart';
import '../../helpers/shift_drawer_fixture.dart';

/// A 1000 invoice (10 × 100) and the services the screens call on it.
class ReturnCancelFlow {
  ReturnCancelFlow._(this.db, this.container, this.userId, this.warehouseId,
      this.safeId, this.productId);

  final AppDatabase db;
  final ProviderContainer container;
  final int userId, warehouseId, safeId, productId;

  static Future<ReturnCancelFlow> create(AppDatabase db) async {
    await db.syncDefaultAccounts();
    final container = ProviderContainer(overrides: [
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
    final roleId = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'ar1-flow', isSystemRole: const Value(false)));
    for (final code in [
      PermissionCodes.posReturn,
      PermissionCodes.salesReturnDelete,
      PermissionCodes.posPaymentCredit,
    ]) {
      final perm = await (db.select(db.permissions)
            ..where((p) => p.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(roleId, perm.id);
    }
    final userId = await db.createUser(
        username: 'ar1_flow',
        password: 'ar1-flow-pw',
        displayName: 'ar1',
        roleId: roleId);
    final warehouseId = (await db.getDefaultWarehouse())!.id;
    final safeId = (await db.getDefaultSafeByType('cash'))!.id;
    await giveTill(db, userId);
    await db.openShift(userId, 0);
    final productId = await db.insertProduct(ProductsCompanion.insert(
        code: 'AR1-FLOW',
        name: 'AR1 flow',
        salePrice: const Value(100),
        costPrice: const Value(60),
        trackInventory: const Value(true)));
    await db.adjustStock(
        productId: productId,
        warehouseId: warehouseId,
        quantity: 1000,
        type: 'in',
        unitCost: 60,
        notes: 'opening');
    return ReturnCancelFlow._(
        db, container, userId, warehouseId, safeId, productId);
  }

  /// Sells 1000 to a new customer, [paid] of it at the till.
  Future<OpenBalanceCase> sell(String customer, {double paid = 0}) async {
    final partyId = await db.insertParty(PartiesCompanion.insert(
        name: customer, isCustomer: const Value(true)));
    final result = await SalesTransactionOrchestrator(
            db, container.read(accountingServiceProvider))
        .completeSalesTransaction(SaleRequest(
      items: [
        CartItemEntity(
            productId: productId,
            productName: 'P',
            productCode: 'P',
            quantity: 10,
            unitPrice: 100),
      ],
      customerId: partyId,
      warehouseId: warehouseId,
      userId: userId,
      paymentMethod: paid >= 1000 ? 'cash' : 'credit',
      paidAmount: paid,
      taxEnabled: false,
      cashSafeId: safeId,
      invoiceDate: DateTime(2026, 9, 10),
    ));
    expect(result.isSuccess, isTrue, reason: result.errorMessage);
    return (
      partyId: partyId,
      invoiceId: result.invoiceId!,
      supplier: false,
      open: 1000 - paid,
      card: 1000 - paid,
    );
  }

  Future<SalesInvoiceData> invoice(OpenBalanceCase c) =>
      (db.select(db.salesInvoices)..where((i) => i.id.equals(c.invoiceId)))
          .getSingle();

  /// Returns [quantity] units (100 each) the way the returns screen does.
  Future<void> returnUnits(OpenBalanceCase c, double quantity) async {
    final line = (await db.getSalesInvoiceItems(c.invoiceId)).single;
    final p = (await db.getProductById(productId))!;
    final done =
        await container.read(returnsRepositoryProvider).processSalesReturn(
              invoice: (await db.getSalesInvoiceById(c.invoiceId))!,
              returnQuantities: {line.id: quantity},
              productCache: {
                productId: ProductEntity(
                    id: p.id,
                    name: p.name,
                    code: p.code,
                    salePrice: p.salePrice,
                    costPrice: p.costPrice,
                    currentStock: p.currentStock,
                    minStock: p.minStock,
                    trackInventory: p.trackInventory),
              },
              reason: 'ar1',
              userId: userId,
              userName: 'ar1',
              isFullReturn: quantity == 10,
            );
    expect(done, isTrue);
  }

  Future<void> cancelReturn(OpenBalanceCase c) async =>
      container.read(returnsRepositoryProvider).cancelSalesReturn(
          invoice: await invoice(c), userId: userId, userName: 'ar1');

  Future<void> allocate(OpenBalanceCase c, double amount) =>
      db.recordVoucherAllocations(
        paymentNumber: 'AR1-${c.invoiceId}-$amount',
        paymentDate: DateTime(2026, 9, 20),
        amount: amount,
        paymentMethod: 'cash',
        safeId: safeId,
        paymentType: 'receipt',
        partyId: c.partyId,
        allocations: [
          (invoiceType: 'sales', invoiceId: c.invoiceId, amount: amount),
        ],
      );

  /// Every invoice reader, the customer's card and the closing balance of the
  /// account statement agree on [open].
  Future<void> expectOpen(OpenBalanceCase c, double open, String step) async {
    final card = (await db.getPartyById(c.partyId))!.balance;
    final statement = await db.getPartyStatement(c.partyId);
    // The same total carried forward as the opening balance of a later period.
    final later = DateTime.now().add(const Duration(days: 3));
    final carried = await db.getPartyStatement(c.partyId,
        fromDate: later, toDate: later);
    final branch = (await db.getWarehouseById(warehouseId))!.branchId ?? -1;
    final shown = {
      ...await readOpenBalances(db, branchId: branch, (
        partyId: c.partyId,
        invoiceId: c.invoiceId,
        supplier: false,
        open: open,
        card: card,
      )),
      'party card': card,
      'account statement': statement.last.balance,
      'statement opening': carried.isEmpty ? 0.0 : carried.first.balance,
    };
    expect(shown, shown.map((reader, _) => MapEntry(reader, open)),
        reason: step);
  }

  /// Puts the database in the state an older version left behind: the return
  /// was cancelled and nothing says so on the invoice's open balance.
  Future<void> forgetReversalRows() => db.customStatement(
      "DELETE FROM safe_transactions WHERE reference_type = 'sales_return_reverse'");
}

/// Same scenarios on both engines; [open] boots a clean database.
void returnCancelTests(Future<AppDatabase> Function() open) {
  late ReturnCancelFlow f;

  setUp(() async {
    f = await ReturnCancelFlow.create(await open());
  });
  tearDown(() => f.container.dispose());

  test('cancelling a partial return reopens the whole debt', () async {
    final c = await f.sell('partial');
    await f.expectOpen(c, 1000, 'sold');
    await f.returnUnits(c, 4);
    await f.expectOpen(c, 600, 'returned 400');
    await f.cancelReturn(c);
    await f.expectOpen(c, 1000, 'cancelled');

    await expectLater(f.allocate(c, 1000.01), throwsStateError);
    await f.allocate(c, 600);
    expect((await f.invoice(c)).status, 'partial');
    await f.allocate(c, 400);
    expect((await f.invoice(c)).status, 'paid');
  });

  test('cancelling a full return reopens the whole debt', () async {
    final c = await f.sell('full');
    await f.returnUnits(c, 10);
    await f.expectOpen(c, 0, 'returned in full');
    await f.cancelReturn(c);
    await f.expectOpen(c, 1000, 'cancelled');
    await f.returnUnits(c, 10);
    await f.expectOpen(c, 0, 'returned in full again');
    expect((await f.invoice(c)).status, 'returned');
  });

  test('a second return after a cancel counts alone', () async {
    for (final first in [4.0, 10.0]) {
      final c = await f.sell('second after $first');
      await f.returnUnits(c, first);
      await f.cancelReturn(c);
      await f.returnUnits(c, 3);
      await f.expectOpen(c, 700, 'returned 300 after cancelling $first');
      await expectLater(f.allocate(c, 701), throwsStateError);
      await f.allocate(c, 700);
      expect(await f.db.getInvoiceOpenRemaining(c.invoiceId, supplier: false),
          0);
      expect((await f.invoice(c)).status, 'partial_return');
    }
  });

  test('two partial returns cancelled together, and a cash share', () async {
    final two = await f.sell('two returns');
    await f.returnUnits(two, 2);
    await f.returnUnits(two, 3);
    await f.expectOpen(two, 500, 'two returns');
    await f.cancelReturn(two);
    await f.expectOpen(two, 1000, 'both cancelled');

    // 300 owed, 500 returned: 300 off the debt and 200 out of the drawer.
    final mixed = await f.sell('mixed', paid: 700);
    await f.returnUnits(mixed, 5);
    await f.expectOpen(mixed, 0, 'returned more than the debt');
    await f.cancelReturn(mixed);
    await f.expectOpen(mixed, 300, 'mixed cancelled');
  });

  test('cancels made by an older version are repaired once', () async {
    final cancelled = await f.sell('old cancel');
    await f.returnUnits(cancelled, 4);
    await f.cancelReturn(cancelled);
    final again = await f.sell('old cancel, new return');
    await f.returnUnits(again, 4);
    await f.cancelReturn(again);
    await f.returnUnits(again, 3);
    final live = await f.sell('never cancelled');
    await f.returnUnits(live, 2);
    await f.forgetReversalRows();
    expect(
        await f.db
            .getInvoiceOpenRemaining(cancelled.invoiceId, supplier: false),
        600);

    expect(await f.db.backfillCancelledSalesReturns(), 2);
    expect(await f.db.backfillCancelledSalesReturns(), 0);
    await f.expectOpen(cancelled, 1000, 'old cancel');
    await f.expectOpen(again, 700, 'old cancel, new return');
    await f.expectOpen(live, 800, 'never cancelled');
  });

  test('an old cancel whose entries carry no derived id is still found',
      () async {
    final c = await f.sell('older ids');
    await f.returnUnits(c, 4);
    await f.cancelReturn(c);
    await f.forgetReversalRows();
    await f.db.customStatement(
        "UPDATE journal_entries SET global_id = 'old-' || id "
        "WHERE reference_type IN ('sales_return', 'return_cancel')");
    expect(await f.db.backfillCancelledSalesReturns(), 1);
    await f.expectOpen(c, 1000, 'older ids');
  });

  test('the startup memo clean-up keeps every return of an invoice', () async {
    final two = await f.sell('restart, two returns');
    await f.returnUnits(two, 2);
    await f.returnUnits(two, 3);
    final again = await f.sell('restart, second return');
    await f.returnUnits(again, 4);
    await f.cancelReturn(again);
    await f.returnUnits(again, 3);

    expect(await f.db.dryRunDuplicateReturnMemos(), 0);
    expect(await f.db.mergeDuplicateReturnMemos(), 0);
    expect(await f.db.backfillCancelledSalesReturns(), 0);
    await f.expectOpen(two, 500, 'two returns');
    await f.expectOpen(again, 700, 'second return');
  });
}
