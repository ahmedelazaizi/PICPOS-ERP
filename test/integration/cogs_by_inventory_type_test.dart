// DEFECT-096 / DEFECT-028 المرحلة B — قيد تكلفة المبيعات ومرتجع الشراء يقيّدان
// كل صنف على حساب مخزون **نوعه** (خام 1131، تام 1134، بضاعة 1136) بدل 1136 لكل
// الأنواع؛ والثابت R11: رصيد كل حساب مخزون = Σ(الكمية × التكلفة) لأصناف نوعه.
//
// قرار المحاسب: لا إعادة ترحيل تاريخي ولا مساس بالفترات المغلقة — القيود
// المرحَّلة سابقاً لا تُعدَّل (أداة نقل الرصيد اختيارية: انظر
// inventory_reclassification_service_test.dart).
//
// الأرقام بثلاث خانات عشرية عمداً (3.250 / 5.125 / 2.250).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/purchases_repository_impl.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';

import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  late AppDatabase db;
  late ReturnsRepositoryImpl returnsRepo;
  late PurchasesRepositoryImpl purchasesRepo;
  late int warehouseId;
  late int userId;
  late int roleId;
  late int supplierId;
  final ids = <String, int>{};
  final costs = <String, double>{
    'raw_material': 3.250,
    'finished_goods': 5.125,
    'general': 2.250,
  };

  AccountingService svc() => AccountingService(
        DriftAccountingRepository(db),
        _Stub1(),
        _Stub2(),
        _Stub3(),
        _Stub4(),
        _Stub5(),
        _Stub6(),
      );

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.setSetting('invoice_edit_policy', 'open'); // P3-أ: الاختبار يغطي منطق الـDAO لا سياسة القفل
    await db.syncDefaultAccounts();
    returnsRepo = ReturnsRepositoryImpl(db, svc());
    purchasesRepo = PurchasesRepositoryImpl(db, svc());
    roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'كاشير', isSystemRole: const Value(false)),
        );
    await grantSalesFlowPermissions(db, roleId);
    userId = await db.createUser(
      username: 'cogs_type',
      password: 'test123',
      displayName: 'COGS Type',
      roleId: roleId,
    );
    await giveTill(db, userId);
    await db.openShift(userId, 0);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    supplierId = await db.insertParty(PartiesCompanion.insert(
      name: 'مورد',
      isCustomer: const Value(false),
      isSupplier: const Value(true),
    ));
    for (final e in costs.entries) {
      ids[e.key] = await db.insertProduct(ProductsCompanion.insert(
        code: 'T-${e.key}',
        name: 'P-${e.key}',
        salePrice: const Value(100),
        costPrice: const Value(0),
        trackInventory: const Value(true),
        productType: Value(e.key),
      ));
    }
  });

  tearDown(() => db.close());

  Future<int> buy(String type, double qty) => db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        userId: userId,
        paid: 0,
        paymentMethod: 'credit',
        invoiceDate: DateTime.now(),
        items: [
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: ids[type]!,
            quantity: qty,
            unitCost: costs[type]!,
            total: qty * costs[type]!,
          ),
        ],
      );

  Future<SalesInvoiceData> sell(Map<String, double> qtyByType) async {
    final total = qtyByType.values.fold<double>(0, (a, q) => a + q * 100);
    final id = await db.createSalesInvoice(
      invoiceNumber: 'INV-T-${DateTime.now().microsecondsSinceEpoch}',
      warehouseId: warehouseId,
      userId: userId,
      subtotal: total,
      discount: 0,
      tax: 0,
      total: total,
      paid: total,
      paymentMethod: 'cash',
      items: [
        for (final e in qtyByType.entries)
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: ids[e.key]!,
            quantity: e.value,
            unitPrice: 100,
            total: e.value * 100,
            costPrice: Value(costs[e.key]!),
          ),
      ],
    );
    return (db.select(db.salesInvoices)..where((s) => s.id.equals(id)))
        .getSingle();
  }

  Future<double> net(String code) async {
    final acc = (await db.getAccountByCode(code))!;
    final r = await db.customSelect(
      'SELECT COALESCE(SUM(l.debit),0) AS d, COALESCE(SUM(l.credit),0) AS c '
      'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id '
      'WHERE l.account_id = ? AND e.is_deleted = 0',
      variables: [Variable.withInt(acc.id)],
    ).getSingle();
    return (r.data['d'] as num).toDouble() - (r.data['c'] as num).toDouble();
  }

  /// (debit, credit) per account code over the entries of [referenceType].
  Future<Map<String, List<double>>> lines(String referenceType) async {
    final rows = await db.customSelect(
      'SELECT a.code AS code, SUM(l.debit) AS d, SUM(l.credit) AS c '
      'FROM journal_entry_lines l '
      'JOIN journal_entries e ON e.id = l.entry_id '
      'JOIN accounts a ON a.id = l.account_id '
      'WHERE e.reference_type = ? AND e.is_deleted = 0 GROUP BY a.code',
      variables: [Variable.withString(referenceType)],
    ).get();
    return {
      for (final r in rows)
        r.data['code'] as String: [
          (r.data['d'] as num).toDouble(),
          (r.data['c'] as num).toDouble(),
        ],
    };
  }

  Future<void> expectBalanced(Map<String, List<double>> l) async {
    final d = l.values.fold<double>(0, (a, v) => a + v[0]);
    final c = l.values.fold<double>(0, (a, v) => a + v[1]);
    expect(d, closeTo(c, 0.0005));
  }

  /// R11: كل حساب مخزون = Σ(الكمية × التكلفة) لأصناف نوعه.
  Future<void> expectR11() async {
    const codeByType = {
      'raw_material': '1131',
      'finished_goods': '1134',
      'general': '1136',
    };
    for (final e in codeByType.entries) {
      final rows = await (db.select(db.products)
            ..where((p) => p.productType.equals(e.key)))
          .get();
      final value =
          rows.fold<double>(0, (a, p) => a + p.currentStock * p.costPrice);
      expect(await net(e.value), closeTo(value, 0.001),
          reason: 'R11: account ${e.value} must equal the value of ${e.key}');
    }
  }

  setUpStocks() async {
    await buy('raw_material', 10); // 1131 = 32.500
    await buy('finished_goods', 10); // 1134 = 51.250
    await buy('general', 10); // 1136 = 22.500
  }

  test('بيع صنف خام: يدائن 1131 لا 1136', () async {
    await setUpStocks();
    await sell({'raw_material': 4}); // 4 × 3.250 = 13.000
    final l = await lines('sale');
    expect(l['5211']![0], closeTo(13.000, 0.0005));
    expect(l['1131']![1], closeTo(13.000, 0.0005));
    expect(l.containsKey('1136') && l['1136']![1] > 0, isFalse);
    expect(l.containsKey('1134'), isFalse);
    await expectBalanced(l);
    expect(await net('1131'), closeTo(19.500, 0.0005));
    await expectR11();
  });

  test('بيع صنف تام: يدائن 1134 لا 1136', () async {
    await setUpStocks();
    await sell({'finished_goods': 4}); // 4 × 5.125 = 20.500
    final l = await lines('sale');
    expect(l['5211']![0], closeTo(20.500, 0.0005));
    expect(l['1134']![1], closeTo(20.500, 0.0005));
    expect(l.containsKey('1136') && l['1136']![1] > 0, isFalse);
    await expectBalanced(l);
    expect(await net('1134'), closeTo(30.750, 0.0005));
    expect(await net('1136'), closeTo(22.500, 0.0005));
    await expectR11();
  });

  test('بيع بضاعة: يدائن 1136', () async {
    await setUpStocks();
    await sell({'general': 6}); // 6 × 2.250 = 13.500
    final l = await lines('sale');
    expect(l['5211']![0], closeTo(13.500, 0.0005));
    expect(l['1136']![1], closeTo(13.500, 0.0005));
    await expectBalanced(l);
    await expectR11();
  });

  test('بيع مختلط في فاتورة واحدة: ساق لكل نوع ومدين COGS بالمجموع 47.000', () async {
    await setUpStocks();
    await sell({'raw_material': 4, 'finished_goods': 4, 'general': 6});
    final l = await lines('sale');
    expect(l['5211']![0], closeTo(47.000, 0.0005));
    expect(l['1131']![1], closeTo(13.000, 0.0005));
    expect(l['1134']![1], closeTo(20.500, 0.0005));
    expect(l['1136']![1], closeTo(13.500, 0.0005));
    await expectBalanced(l);
    await expectR11();
  });

  Future<Map<String, ProductEntity>> cache() async {
    final out = <String, ProductEntity>{};
    for (final e in ids.entries) {
      final p = (await db.getProductById(e.value))!;
      out[e.key] = ProductEntity(
        id: p.id,
        name: p.name,
        code: p.code,
        salePrice: p.salePrice,
        costPrice: p.costPrice,
        currentStock: p.currentStock,
        minStock: p.minStock,
        trackInventory: p.trackInventory,
        productType: p.productType,
      );
    }
    return out;
  }

  test('مرتجع بيع مختلط: مدين كل حساب نوع ودائن COGS بالمجموع 20.250', () async {
    await setUpStocks();
    final inv = await sell({'raw_material': 4, 'finished_goods': 4, 'general': 6});
    final items = await db.getSalesInvoiceItems(inv.id);
    final c = await cache();
    final qty = {
      ids['raw_material']!: 1.0, // 3.250
      ids['finished_goods']!: 2.0, // 10.250
      ids['general']!: 3.0, // 6.750
    };
    final ok = await returnsRepo.processSalesReturn(
      invoice: inv,
      returnQuantities: {for (final i in items) i.id: qty[i.productId]!},
      productCache: {for (final e in c.entries) ids[e.key]!: e.value},
      reason: 'اختبار',
      userId: userId,
      userName: 'COGS Type',
    );
    expect(ok, isTrue);
    final l = await lines('sales_return');
    expect(l['1131']![0], closeTo(3.250, 0.0005));
    expect(l['1134']![0], closeTo(10.250, 0.0005));
    expect(l['1136']![0], closeTo(6.750, 0.0005));
    expect(l['5211']![1], closeTo(20.250, 0.0005));
    await expectBalanced(l);
    await expectR11();
  });

  test('إلغاء/تعديل البيع: القيد العكسي يعيد كل صنف إلى حساب نوعه (R11 = قبل البيع)', () async {
    final vp = await (db.select(db.permissions)
          ..where((x) => x.code.equals('void_paid_invoice'))
          ..limit(1))
        .getSingleOrNull();
    if (vp != null) await db.addPermissionToRole(roleId, vp.id);
    await setUpStocks();
    final inv = await sell({'raw_material': 4, 'finished_goods': 4, 'general': 6});
    await db.voidSalesInvoice(inv.id, reason: 'إلغاء اختبار', deletedBy: userId);
    expect(await net('1131'), closeTo(32.500, 0.0005));
    expect(await net('1134'), closeTo(51.250, 0.0005));
    expect(await net('1136'), closeTo(22.500, 0.0005));
    expect(await net('5211'), closeTo(0, 0.0005));
    await expectR11();
  });

  test('تعديل البيع: يُعاد القيد على حساب نوع كل صنف في الفاتورة الجديدة', () async {
    final p = await (db.select(db.permissions)
          ..where((x) => x.code.equals('modify_locked_invoice'))
          ..limit(1))
        .getSingleOrNull();
    if (p != null) await db.addPermissionToRole(roleId, p.id);
    await setUpStocks();
    final inv = await sell({'raw_material': 4, 'general': 6});
    await db.updateSalesInvoice(
      invoiceId: inv.id,
      subtotal: 600,
      discount: 0,
      tax: 0,
      total: 600,
      paid: 600,
      paymentMethod: 'cash',
      userId: userId,
      items: [
        for (final e in {'raw_material': 2.0, 'finished_goods': 3.0, 'general': 1.0}.entries)
          SalesInvoiceItemsCompanion.insert(
            invoiceId: inv.id,
            productId: ids[e.key]!,
            quantity: e.value,
            unitPrice: 100,
            total: e.value * 100,
            costPrice: Value(costs[e.key]!),
          ),
      ],
    );
    // net effect = only the NEW lines: 2×3.250 / 3×5.125 / 1×2.250
    expect(await net('1131'), closeTo(32.500 - 6.500, 0.0005));
    expect(await net('1134'), closeTo(51.250 - 15.375, 0.0005));
    expect(await net('1136'), closeTo(22.500 - 2.250, 0.0005));
    expect(await net('5211'), closeTo(6.500 + 15.375 + 2.250, 0.0005));
  });

  test('مرتجع شراء مختلط: دائن كل نوع بقيمة أصنافه (لا 1136 للكل)', () async {
    final inv = await db.createPurchaseInvoice(
      supplierId: supplierId,
      warehouseId: warehouseId,
      userId: userId,
      paid: 0,
      paymentMethod: 'credit',
      invoiceDate: DateTime.now(),
      items: [
        for (final t in costs.keys)
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: ids[t]!,
            quantity: 10,
            unitCost: costs[t]!,
            total: 10 * costs[t]!,
          ),
      ],
    );
    final invoice = (await db.getPurchaseInvoiceById(inv))!;
    await purchasesRepo.processPurchaseReturn(
      invoice: invoice,
      returnItems: [
        for (final t in costs.keys)
          PurchaseReturnItem(
            itemId: 0,
            productId: ids[t]!,
            returnQuantity: 2,
            unitCost: costs[t]!,
            taxAmount: 0,
            originalQuantity: 10,
          ),
      ],
    );
    final l = await lines('purchase_return');
    expect(l['1131']![1], closeTo(6.500, 0.0005)); // 2 × 3.250
    expect(l['1134']![1], closeTo(10.250, 0.0005)); // 2 × 5.125
    expect(l['1136']![1], closeTo(4.500, 0.0005)); // 2 × 2.250
    await expectBalanced(l);
    await expectR11();
  });

  test('R11 عبر مسار كامل: شراء خام ← إنتاج تام ← بيع التام ← مرتجع البيع', () async {
    await buy('raw_material', 100); // 1131 = 325.000
    final bomId = await db.createBOM(
      finishedProductId: ids['finished_goods']!,
      bomCode: 'BOM-R11',
      expectedQuantity: 1,
      components: [
        {
          'rawMaterialId': ids['raw_material']!,
          'quantity': 5.0,
          'unit': 'قطعة',
          'quantityInBase': 1.0,
          'wastagePercent': 0.0,
        },
      ],
    );
    final orderId = await db.createManufacturingOrder(
      bomId: bomId,
      orderedQty: 10,
      warehouseId: warehouseId,
      startDate: DateTime.now(),
    );
    await db.startProduction(orderId); // يستهلك 50 × 3.250 = 162.500
    await db.completeProduction(orderId); // 10 تام × 16.250
    expect(await net('1131'), closeTo(162.500, 0.001));
    expect(await net('1134'), closeTo(162.500, 0.001));
    await expectR11();

    // بيع 4 تام بتكلفة المتوسط 16.250 = 65.000 على 1134
    costs['finished_goods'] = 16.250;
    final inv = await sell({'finished_goods': 4});
    final l = await lines('sale');
    expect(l['1134']![1], closeTo(65.000, 0.001));
    expect(l.containsKey('1136') && l['1136']![1] > 0, isFalse);
    expect(await net('1134'), closeTo(97.500, 0.001));
    await expectR11();

    final items = await db.getSalesInvoiceItems(inv.id);
    final c = await cache();
    await returnsRepo.processSalesReturn(
      invoice: inv,
      returnQuantities: {items.first.id: 1},
      productCache: {for (final e in c.entries) ids[e.key]!: e.value},
      reason: 'اختبار',
      userId: userId,
      userName: 'COGS Type',
    );
    expect(await net('1134'), closeTo(113.750, 0.001));
    await expectR11();
    expect(await net('1136'), closeTo(0, 0.001));
    costs['finished_goods'] = 5.125;
  });
}

// ── Collaborator stubs ──────────────────────────────────────────────────────

class _Stub1 implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('Stub: ${inv.memberName}');
}

class _Stub2 implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
          String referenceType, int referenceId) async =>
      [];
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('Stub: ${inv.memberName}');
}

class _Stub3 implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('Stub: ${inv.memberName}');
}

class _Stub4 implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('Stub: ${inv.memberName}');
}

class _Stub5 implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('Stub: ${inv.memberName}');
}

class _Stub6 implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('Stub: ${inv.memberName}');
}
