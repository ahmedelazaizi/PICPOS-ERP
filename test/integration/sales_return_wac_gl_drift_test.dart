// ═══════════════════════════════════════════════════════════════════════════
// OWNER DECISION (تثبيت تكلفة الصنف ضد أي مرتجع): a SALES return — invoice
// linked or quick — never touches the product's average cost.
// ═══════════════════════════════════════════════════════════════════════════
//
// History: this file used to PIN the opposite behaviour (a return re-blended
// the returned units into the WAC at the frozen sale-time cost so that
// valuation == GL). The owner decided the average cost must be completely
// untouched by any sales return, so those two tests were rewritten
// deliberately; do NOT restore the blend.
//
// What a sales return does now:
//   • restores the stock quantity (global + warehouse + batches);
//   • posts the COGS reversal / inventory debit at the FROZEN cost of the
//     original sale line (item.costPrice) so the journal stays consistent;
//   • does NOT call updateProductWAC and does NOT move products.cost_price
//     nor the per-warehouse inventory_balances.average_cost.
// Valuation consequence: after a return, qty × average cost may differ from
// the GL's inventory balance by qty × (average − frozen); that difference is
// intentionally left as is.
// PURCHASE returns (goods back to a supplier) are a different path and keep
// their existing accounting behaviour.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  late AppDatabase db;
  late ReturnsRepositoryImpl repo;
  late int warehouseId;
  late int userId;
  late int productId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();

    repo = ReturnsRepositoryImpl(
      db,
      AccountingService(
        DriftAccountingRepository(db),
        _StubPartiesRepo(),
        _StubTreasuryRepo(),
        _StubProductRepo(),
        _StubInventoryRepo(),
        _StubSettingsRepo(),
        _StubAuditRepo(),
      ),
    );

    final roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'كاشير', isSystemRole: const Value(false)),
        );
    await grantSalesFlowPermissions(db, roleId);
    userId = await db.createUser(
      username: 'wac_drift',
      password: 'test123',
      displayName: 'WAC Tester',
      roleId: roleId,
    );
    warehouseId = (await db.getDefaultWarehouse())!.id;

    productId = await db.insertProduct(
      ProductsCompanion.insert(
        code: 'WAC-01',
        name: 'منتج',
        salePrice: const Value(100.0),
        costPrice: const Value(0),
        currentStock: const Value(0),
        trackInventory: const Value(true),
      ),
    );

    // شرطٌ لازمٌ منذ مواصفة 2026-08-18 (ح‑١): مرتجعٌ يصرف نقداً يستلزم
    // ورديّةً مفتوحة. هذا الملفُّ يقيس انحرافَ التكلفة عن الأستاذ لا سلوكَ
    // الورديّات، فالورديّةُ هنا تهيئةٌ لا موضوعُ اختبار.
    await giveTill(db, userId);
    await db.openShift(userId, 0);
  });

  tearDown(() => db.close());

  /// Receive [qty] units at [unitCost], the same order the purchase DAO uses:
  /// WAC first (it reads the pre-receipt stock), then the stock move.
  Future<void> receive(double qty, double unitCost) async {
    await db.updateProductWAC(
      productId: productId,
      newQuantity: qty,
      newUnitCost: unitCost,
    );
    await db.adjustStock(
      productId: productId,
      warehouseId: warehouseId,
      quantity: qty,
      type: 'purchase',
      unitCost: unitCost,
      notes: 'seed receipt',
    );
  }

  Future<ProductEntity> productEntity() async {
    final p = await db.getProductById(productId);
    return ProductEntity(
      id: p!.id,
      name: p.name,
      code: p.code,
      salePrice: p.salePrice,
      costPrice: p.costPrice,
      currentStock: p.currentStock,
      minStock: p.minStock,
      trackInventory: p.trackInventory,
    );
  }

  Future<SalesInvoiceData> sell(double qty, double frozenCost) async {
    final id = await db.createSalesInvoice(
      invoiceNumber: 'INV-WAC-1',
      warehouseId: warehouseId,
      userId: userId,
      subtotal: qty * 100,
      discount: 0,
      tax: 0,
      total: qty * 100,
      paid: qty * 100,
      paymentMethod: 'cash',
      items: [
        SalesInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: productId,
          quantity: qty,
          unitPrice: 100,
          total: qty * 100,
          costPrice: Value(frozenCost),
        ),
      ],
    );
    return (db.select(db.salesInvoices)..where((s) => s.id.equals(id)))
        .getSingle();
  }


  Future<double> avg() async => (await db.getProductById(productId))!.costPrice;

  Future<double> whAvg() async => (await (db.select(db.inventoryBalances)
            ..where((b) =>
                b.productId.equals(productId) &
                b.warehouseId.equals(warehouseId)))
          .getSingle())
      .averageCost;

  Future<bool> returnUnits(SalesInvoiceData invoice, int itemId, double qty) async =>
      await repo.processSalesReturn(
        invoice: invoice,
        returnQuantities: {itemId: qty},
        productCache: {productId: await productEntity()},
        reason: 'اختبار',
        userId: userId,
        userName: 'WAC Tester',
      );

  /// (debit, credit) per account over all `sales_return` journal entries.
  Future<Map<int, List<double>>> returnJournal() async {
    final rows = await db.customSelect(
        'SELECT l.account_id a, SUM(l.debit) d, SUM(l.credit) c '
        'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id '
        "WHERE e.reference_type = 'sales_return' GROUP BY l.account_id").get();
    return {
      for (final r in rows)
        (r.data['a'] as num).toInt(): [
          (r.data['d'] as num).toDouble(),
          (r.data['c'] as num).toDouble()
        ]
    };
  }

  Future<void> expectAllJournalsBalanced() async {
    final r = await db
        .customSelect('SELECT COALESCE(SUM(debit),0) d, COALESCE(SUM(credit),0) c '
            'FROM journal_entry_lines')
        .getSingle();
    expect((r.data['d'] as num).toDouble(),
        closeTo((r.data['c'] as num).toDouble(), 0.005));
  }

  test('exact 12: avg moved by a purchase is not changed by a 1-unit return',
      () async {
    await receive(10, 10); // avg 10
    final invoice = await sell(5, 10); // stock 5 (sale row only; see sell())
    await receive(5, 14); // (5×10 + 5×14)/10 = 12
    expect(await avg(), closeTo(12, 1e-9));

    final items = await db.getSalesInvoiceItems(invoice.id);
    final whBefore = await whAvg();
    expect(await returnUnits(invoice, items.first.id, 1), isTrue);

    expect(await avg(), 12.0, reason: 'must remain EXACTLY 12 — a return at '
        'the frozen cost 10 must not blend it down');
    expect(await whAvg(), whBefore,
        reason: 'per-warehouse average layer untouched too');
  });

  test('partial and repeated returns never move the average; stock adds up',
      () async {
    await receive(10, 10);
    final invoice = await sell(5, 10);
    await receive(5, 14); // avg 12
    final stock0 = (await db.getProductById(productId))!.currentStock;
    final items = await db.getSalesInvoiceItems(invoice.id);

    for (final q in [1.0, 2.0, 1.0]) {
      expect(await returnUnits(invoice, items.first.id, q), isTrue);
      expect(await avg(), 12.0);
    }
    expect((await db.getProductById(productId))!.currentStock,
        closeTo(stock0 + 4, 1e-9));
    await expectAllJournalsBalanced();
  });

  test('COGS reversal equals the FROZEN cost, journal balanced, avg untouched',
      () async {
    await receive(10, 10);
    final invoice = await sell(5, 10); // frozen 10
    await receive(5, 14); // avg 12
    final items = await db.getSalesInvoiceItems(invoice.id);
    expect(await returnUnits(invoice, items.first.id, 2), isTrue);

    final je = await returnJournal();
    final inventory = ((await db.customSelect("SELECT id FROM accounts WHERE code = '1136'").getSingle()).data['id'] as num).toInt();
    final inv = je[inventory]!;
    expect(inv[0], closeTo(20, 1e-9),
        reason: 'inventory debited with 2 × frozen cost 10, not 2 × avg 12');
    await expectAllJournalsBalanced();
    expect(await avg(), 12.0);
  });

  test('return after the cost moved up and then down: still untouched',
      () async {
    await receive(10, 10);
    final invoice = await sell(5, 10);
    await receive(10, 20); // avg 16.6667
    final moved = await avg();
    final items = await db.getSalesInvoiceItems(invoice.id);
    expect(await returnUnits(invoice, items.first.id, 5), isTrue);
    expect(await avg(), moved,
        reason: 'was re-blended to 15 before the owner decision (see header)');
    expect((await db.getProductById(productId))!.currentStock, closeTo(20, 1e-9));
  });
}

// ── Collaborator stubs ──────────────────────────────────────────────────────

class _StubPartiesRepo implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('Stub: ${inv.memberName}');
}

class _StubTreasuryRepo implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
          String referenceType, int referenceId) async =>
      [];
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('Stub: ${inv.memberName}');
}

class _StubProductRepo implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('Stub: ${inv.memberName}');
}

class _StubInventoryRepo implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('Stub: ${inv.memberName}');
}

class _StubSettingsRepo implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('Stub: ${inv.memberName}');
}

class _StubAuditRepo implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('Stub: ${inv.memberName}');
}
