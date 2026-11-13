// إلغاء مرتجع مشتريات معتمَد (PurchaseReturnCancelService) + قراءة تفاصيل المرتجع الصافية.
// بلاغ المختبِر: «مرتجع الشراء لا يمكن عرضه أو حذفه».
//







import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/purchases_repository_impl.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/purchase_return_cancel_service.dart';

void main() {
  late AppDatabase db;
  late PurchasesRepositoryImpl repo;
  late int branchId;
  late int warehouseId;
  late int supplierId;
  late int productId;
  late int cashSafeId;

  setUp(() async {
    db = AppDatabase.forTesting();
    final accRepo = DriftAccountingRepository(db);
    final svc = AccountingService(
      accRepo,
      _ThrowingPartiesRepo(),
      _ThrowingTreasuryRepo(),
      _ThrowingProductRepo(),
      _ThrowingInventoryRepo(),
      _ThrowingSettingsRepo(),
      _ThrowingAuditRepo(),
    );
    repo = PurchasesRepositoryImpl(db, svc);

    // Branch + warehouse + supplier + product (minimal world).
    branchId = await db.into(db.branches).insert(
          BranchesCompanion.insert(
            name: 'main',
            globalId: const Value('gid-br-edit'),
          ),
        );
    warehouseId = await db.into(db.warehouses).insert(
          WarehousesCompanion.insert(
            name: 'wh-edit',
            branchId: Value(branchId),
            globalId: const Value('gid-wh-edit'),
          ),
        );
    supplierId = await db.into(db.parties).insert(
          PartiesCompanion.insert(
            name: 'مورد التعديل',
            isSupplier: const Value(true),
            isCustomer: const Value(false),
            globalId: const Value('gid-supplier-edit'),
          ),
        );
    productId = await db.insertProduct(
      ProductsCompanion.insert(
        code: 'EDIT-01',
        name: 'منتج التعديل',
        salePrice: const Value(150.0),
        costPrice: const Value(100.0),
        currentStock: const Value(0),
        trackInventory: const Value(true),
      ),
    );

    // The DB seeder already creates a default cash safe (`صندوق الكاشير`).
    // Reuse it instead of inserting a second default — `getDefaultSafeByType`
    // does `limit(1)` and would silently pick the seeded one if we added a
    // duplicate, leaving our balance updates pointing at the wrong row.
    final seededCashSafe = await db.getDefaultSafeByType('cash');
    cashSafeId = seededCashSafe!.id;
    await db.updateSafeBalance(cashSafeId, 10000);
  });

  tearDown(() async => db.close());

  /// Posts a credit purchase invoice for [qty] units of [productId] at [unitCost].
  /// Returns the invoice row so tests can drive editPurchaseReturn against it.
  Future<PurchaseInvoiceData> seedCreditPurchase({
    required double qty,
    required double unitCost,
    DateTime? date,
  }) async {
    final total = qty * unitCost;
    final invoiceId = await db.into(db.purchaseInvoices).insert(
          PurchaseInvoicesCompanion.insert(
            invoiceNumber: 'P-EDIT-${DateTime.now().microsecondsSinceEpoch}',
            supplierId: supplierId,
            warehouseId: warehouseId,
            invoiceDate: date ?? DateTime(2026, 5, 1),
            subtotal: Value(total),
            tax: const Value(0),
            total: Value(total),
            paid: const Value(0),
            paymentMethod: const Value('credit'),
            status: const Value('completed'),
          ),
        );
    await db.into(db.purchaseInvoiceItems).insert(
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: invoiceId,
            productId: productId,
            quantity: qty,
            unitCost: unitCost,
            total: total,
          ),
        );
    // Bring the supplier balance to mirror what createPurchaseInvoice would do
    // (we owe them the full amount on a credit purchase).
    await db.adjustPartyBalance(supplierId, total);
    // Reflect the stock-in so reverseProductWAC has a non-zero stock to work
    // against during the return + edit cycle.
    await db.adjustStock(
      productId: productId,
      warehouseId: warehouseId,
      quantity: qty,
      type: 'purchase',
      referenceType: 'purchase_invoice',
      referenceId: invoiceId,
      unitCost: unitCost,
    );
    final invoice = await db.getPurchaseInvoiceById(invoiceId);
    return invoice!;
  }

  PurchaseReturnItem item(double qty, {double orig = 10}) => PurchaseReturnItem(
        itemId: 0,
        productId: productId,
        returnQuantity: qty,
        unitCost: 100,
        taxAmount: 0,
        originalQuantity: orig,
      );

  PurchaseReturnCancelService svc() => PurchaseReturnCancelService(db, repo);

  test('cancel reverses stock, supplier balance, document, JE and logs', () async {
    final invoice = await seedCreditPurchase(qty: 10, unitCost: 100);
    await repo.processPurchaseReturn(invoice: invoice, returnItems: [item(4)]);
    expect(await _supplierBalance(db, supplierId), 600);
    expect((await db.getProductById(productId))!.currentStock, 6);
    expect(
      await (db.select(db.purchaseReturns)
            ..where((r) => r.isDeleted.equals(false)))
          .get(),
      hasLength(1),
      reason: 'the return document is saved',
    );
    expect(await db.getPurchaseReturnItemDetails(invoice.id), hasLength(1));

    await svc().cancel(
        invoiceId: invoice.id, reason: 'خطأ إدخال', userId: null, userName: 't');

    expect(await _supplierBalance(db, supplierId), 1000);
    expect((await db.getProductById(productId))!.currentStock, 10);
    expect(
      await (db.select(db.purchaseReturns)
            ..where((r) => r.isDeleted.equals(false)))
          .get(),
      isEmpty,
      reason: 'document voided so it leaves the active list',
    );
    expect(await db.getPurchaseReturnItemDetails(invoice.id), isEmpty,
        reason: 'a cancelled return must not be viewable as live');
    expect((await db.getPurchaseInvoiceById(invoice.id))!.status, 'none');
    final jes = await (db.select(db.journalEntries)
          ..where((e) => e.referenceType.equals('purchase_return')))
        .get();
    expect(jes.where((e) => e.isAutoPosted), isEmpty);
    var dr = 0.0, cr = 0.0;
    for (final e in jes) {
      final ls = await (db.select(db.journalEntryLines)
            ..where((l) => l.entryId.equals(e.id)))
          .get();
      for (final l in ls) {
        dr += l.debit;
        cr += l.credit;
      }
    }
    expect(dr, cr);
    final logs = await (db.select(db.activityLogs)
          ..where((a) => a.action.equals('cancel_purchase_return')))
        .get();
    expect(logs, hasLength(1));
    expect(logs.single.description, contains('خطأ إدخال'));
  });

  test('cancelling twice is refused', () async {
    final invoice = await seedCreditPurchase(qty: 10, unitCost: 100);
    await repo.processPurchaseReturn(invoice: invoice, returnItems: [item(4)]);
    await svc().cancel(invoiceId: invoice.id, reason: 'x', userId: null);
    await expectLater(
      svc().cancel(invoiceId: invoice.id, reason: 'x', userId: null),
      throwsA(isA<PurchaseReturnCancelException>()),
    );
    expect(await _supplierBalance(db, supplierId), 1000);
  });

  test('reason is mandatory', () async {
    final invoice = await seedCreditPurchase(qty: 10, unitCost: 100);
    await repo.processPurchaseReturn(invoice: invoice, returnItems: [item(4)]);
    await expectLater(
      svc().cancel(invoiceId: invoice.id, reason: '  ', userId: null),
      throwsA(isA<PurchaseReturnCancelException>()),
    );
    expect(await _supplierBalance(db, supplierId), 600);
  });

  test('closed period refuses cancel and changes nothing', () async {
    await db.into(db.fiscalYears).insert(FiscalYearsCompanion.insert(
        name: 'FY2025',
        startDate: DateTime(2025, 1, 1),
        endDate: DateTime(2025, 12, 31)));
    final invoice = await seedCreditPurchase(
        qty: 10, unitCost: 100, date: DateTime(2025, 6, 15));
    await repo.processPurchaseReturn(invoice: invoice, returnItems: [item(5)]);
    await (db.update(db.fiscalYears)..where((y) => y.name.equals('FY2025')))
        .write(FiscalYearsCompanion(
            isClosed: const Value(true), closedAt: Value(DateTime.now())));
    await expectLater(
      svc().cancel(invoiceId: invoice.id, reason: 'x', userId: null),
      throwsA(predicate((e) => e.toString().contains('الفترة المحاسبية'))),
    );
    expect(await _supplierBalance(db, supplierId), 500);
    expect((await db.getProductById(productId))!.currentStock, 5);
  });

  test('details view shows the NET after an edit (no stale duplicate rows)',
      () async {
    final invoice = await seedCreditPurchase(qty: 10, unitCost: 100);
    await repo.processPurchaseReturn(invoice: invoice, returnItems: [item(5)]);
    await repo.editPurchaseReturn(invoice: invoice, newReturnItems: [item(3)]);
    final d = await db.getPurchaseReturnItemDetails(invoice.id);
    final qty = d.fold<double>(0, (s, r) => s + (r['returned_qty'] as num));
    expect(qty, closeTo(3, 0.0001));
  });

  test('saved return is listed (records stream) and leaves it when cancelled',
      () async {
    final invoice = await seedCreditPurchase(
        qty: 10, unitCost: 100, date: DateTime(2024, 1, 5));
    await repo.processPurchaseReturn(invoice: invoice, returnItems: [item(2)]);
    final now = DateTime.now();
    final listed = await db
        .watchPurchaseReturnRecords(
            from: DateTime(now.year, now.month, now.day),
            to: DateTime(now.year, now.month, now.day, 23, 59, 59),
            branchIds: {branchId})
        .first;
    expect(listed, hasLength(1),
        reason: 'return date (today) drives the list, not the old invoice date');
    expect(listed.single.originalInvoiceId, invoice.id);
    await svc().cancel(invoiceId: invoice.id, reason: 'x', userId: null);
    final after = await db
        .watchPurchaseReturnRecords(
            from: DateTime(now.year, now.month, now.day),
            to: DateTime(now.year, now.month, now.day, 23, 59, 59))
        .first;
    expect(after, isEmpty);
  });

  // ── AUTHZ: الخدمة تفرض `purchases_return_delete` (لا الزرّ وحده) ────────
  Future<int> userWith({required bool granted}) async {
    final tag = granted ? 'yes' : 'no';
    final roleId = await db.insertRole(name: 'r-$tag');
    if (granted) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(PermissionCodes.purchasesReturnDelete)))
          .getSingle();
      await db.addPermissionToRole(roleId, p.id);
    }
    return db.into(db.users).insert(UsersCompanion.insert(
          username: 'u-$tag',
          passwordHash: 'x',
          displayName: 'u',
          roleId: Value(roleId),
        ));
  }

  test('denied actor: PermissionDeniedException and no side effects', () async {
    final invoice = await seedCreditPurchase(qty: 10, unitCost: 100);
    await repo.processPurchaseReturn(invoice: invoice, returnItems: [item(4)]);
    final uid = await userWith(granted: false);
    await expectLater(
      svc().cancel(invoiceId: invoice.id, reason: 'x', userId: uid),
      throwsA(isA<PermissionDeniedException>().having(
          (e) => e.code, 'code', PermissionCodes.purchasesReturnDelete)),
    );
    expect(await _supplierBalance(db, supplierId), 600);
    expect((await db.getProductById(productId))!.currentStock, 6);
    final logs = await (db.select(db.activityLogs)
          ..where((a) => a.action.equals('cancel_purchase_return')))
        .get();
    expect(logs, isEmpty);
  });

  test('actor holding purchases_return_delete can cancel', () async {
    final invoice = await seedCreditPurchase(qty: 10, unitCost: 100);
    await repo.processPurchaseReturn(invoice: invoice, returnItems: [item(4)]);
    final uid = await userWith(granted: true);
    await svc().cancel(invoiceId: invoice.id, reason: 'x', userId: uid);
    expect(await _supplierBalance(db, supplierId), 1000);
  });

  test('admin bypasses the check', () async {
    final invoice = await seedCreditPurchase(qty: 10, unitCost: 100);
    await repo.processPurchaseReturn(invoice: invoice, returnItems: [item(4)]);
    await svc().cancel(invoiceId: invoice.id, reason: 'x', userId: 1);
    expect(await _supplierBalance(db, supplierId), 1000);
  });
}

/// Read the parties.balance column for assertions. The repo wires
/// adjustPartyBalance through this same column.
Future<double> _supplierBalance(AppDatabase db, int partyId) async {
  final row = await (db.select(db.parties)..where((p) => p.id.equals(partyId)))
      .getSingle();
  return row.balance;
}

// ═══════════════════════════════════════════════════════════════════════════
// Throwing stubs — only IAccountingRepository is exercised by this suite.
// ═══════════════════════════════════════════════════════════════════════════

class _ThrowingPartiesRepo implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError(
      'Stub: ${inv.memberName} not expected in purchase-return-edit tests');
}

class _ThrowingTreasuryRepo implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
          String referenceType, int referenceId) async =>
      [];
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError(
      'Stub: ${inv.memberName} not expected in purchase-return-edit tests');
}

class _ThrowingProductRepo implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError(
      'Stub: ${inv.memberName} not expected in purchase-return-edit tests');
}

class _ThrowingInventoryRepo implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError(
      'Stub: ${inv.memberName} not expected in purchase-return-edit tests');
}

class _ThrowingSettingsRepo implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError(
      'Stub: ${inv.memberName} not expected in purchase-return-edit tests');
}

class _ThrowingAuditRepo implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError(
      'Stub: ${inv.memberName} not expected in purchase-return-edit tests');
}
