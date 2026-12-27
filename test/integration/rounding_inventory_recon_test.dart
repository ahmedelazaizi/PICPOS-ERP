// ═══════════════════════════════════════════════════════════════════════════
// جرد التقريب (ح-5 الخطوة أ) — مطابقة المخزون (ش12 / DEFECT-182).
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/rounding_inventory_report.md §مطابقة المخزون.
// قبل ب-4: (1) «متزنة» إن كان |الفرق| < 0.01؛ (2) عمياء لفجوة دفتر الحركات.
// ب-4 (DEFECT-216/182 مُصلَحان): `isBalanced` = صفر تام بالوحدات الصغرى لفرقَي
// (الأستاذ ↔ التقييم الدائم) و(دفتر الحركات ↔ الأستاذ) وبلا نوع حركة غير قابل
// للقياس؛ و`delta` القديم لم يتغيّر. الجدول: .agents/qa/rounding_fix_b4_report.md.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';

import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/rounding_inventory_stubs.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  late AppDatabase db;
  late int wh;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    wh = (await db.getDefaultWarehouse())!.id;
  });
  tearDown(() => db.close());

  /// يقيّد على حساب المخزون مبلغاً بالوحدات الصغرى (مدين مخزون / دائن نقدية).
  Future<void> postInventoryMinor(int minor) async {
    final inv = (await db.getLeafAccountByPurpose('inventory'))!;
    final cash = (await db.getLeafAccountByPurpose('cash'))!;
    final v = FinancialUtils.fromMinorUnits(minor);
    await db.createJournalEntry(
      description: 'قيد جرد المطابقة',
      date: DateTime.now(),
      lines: [
        JournalLine(accountId: inv.id, debit: v),
        JournalLine(accountId: cash.id, credit: v),
      ],
      referenceType: 'test_je',
    );
  }

  Future<double> movementsValue() async {
    final r = await db
        .customSelect('SELECT COALESCE(SUM(quantity*unit_cost),0) v FROM stock_movements')
        .getSingle();
    return (r.data['v'] as num).toDouble();
  }

  group('R: مطابقة المخزون بالوحدات الصغرى (DEFECT-216/182 مُصلَحان في ب-4)', () {
    test('قاعدة فارغة: متزنة وكل الأرقام صفر', () async {
      final r = (await db.getInventoryGlReconciliation())!;
      expect(r.delta, 0);
      expect(r.isBalanced, isTrue);
    });

    // (حُذفت حالة «فرق 9 وحدات متزن» الملزِمة: تصف DEFECT-216 نفسه وتغطيها
    //  تماماً مواصفة «أي فرق ≠ 0 ... (0.009)» أدناه بنفس المدخل.)

    test('فرق 11 وحدة صغرى (0.011) يُعدّ غير متزن', () async {
      await postInventoryMinor(11);
      final r = (await db.getInventoryGlReconciliation())!;
      expect(r.isBalanced, isFalse);
    });

    test('فجوة دفتر الحركات 50.000 تُرى الآن (DEFECT-182) و`delta` القديم 0', () async {
      final supplier = await db.insertParty(PartiesCompanion.insert(
          name: 'مورد المطابقة',
          isCustomer: const Value(false),
          isSupplier: const Value(true)));
      final pid = await db.insertProduct(ProductsCompanion.insert(
        code: 'REC-1',
        name: 'صنف المطابقة',
        salePrice: const Value(20),
        costPrice: const Value(0),
        trackInventory: const Value(true),
      ));
      await db.createPurchaseInvoice(
        supplierId: supplier,
        warehouseId: wh,
        paid: 0,
        paymentMethod: 'credit',
        items: [
          PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: pid, quantity: 10, unitCost: 10, total: 100),
        ],
      );
      final before = (await db.getInventoryGlReconciliation())!;
      expect(before.isBalanced, isTrue, reason: 'خط الأساس: الدفتر والأستاذ 100');
      // حركة 5×10 تدخل دفتر الحركات وحده (لا products ولا inventory_balances ولا قيد).
      await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
            productId: pid,
            warehouseId: wh,
            movementType: 'adjustment',
            quantity: 5,
            unitCost: const Value(10),
            balanceAfter: 15,
          ));
      final r = (await db.getInventoryGlReconciliation())!;
      final gap = FinancialUtils.round(await movementsValue() - r.glBalance);
      // ignore: avoid_print
      print('[ROUNDING-INV] R blind: movements=${await movementsValue()} '
          'gl=${r.glBalance} gap=$gap delta=${r.delta} isBalanced=${r.isBalanced}');
      expect(gap, 50.0, reason: 'الفجوة الفعلية بين دفتر الحركات والأستاذ');
      expect(r.delta, 0.0, reason: 'delta القديم لم يتغيّر (لا يقرأ الحركات)');
      expect(r.movementBookValue, 150.0);
      expect(r.movementVsGlDeltaMinor, 50000);
      expect(r.isBalanced, isFalse,
          reason: 'DEFECT-182: فجوة 50.000 بين دفتر الحركات والأستاذ');
    });
  });

  group('R: المواصفة بعد الإصلاح (تُفعَّل مع ح-5 البند 4 وإصلاح DEFECT-182)', () {
    test('أي فرق ≠ 0 بالوحدات الصغرى (0.009) ⇒ غير متزنة', () async {
      await postInventoryMinor(9);
      final r = (await db.getInventoryGlReconciliation())!;
      expect(FinancialUtils.toMinorUnits(r.delta), -9);
      expect(r.ledgerVsValuationDeltaMinor, -9);
      expect(r.isBalanced, isFalse,
          reason: 'صفر تام 0.000: 9 وحدات صغرى فرق غير معالَج');
    });

    test('فجوة دفتر الحركات 50.000 ⇒ غير متزنة (تقارن الحركات بالأستاذ)', () async {
      final supplier = await db.insertParty(PartiesCompanion.insert(
          name: 'مورد المطابقة 2',
          isCustomer: const Value(false),
          isSupplier: const Value(true)));
      final pid = await db.insertProduct(ProductsCompanion.insert(
        code: 'REC-2',
        name: 'صنف المطابقة 2',
        salePrice: const Value(20),
        costPrice: const Value(0),
        trackInventory: const Value(true),
      ));
      await db.createPurchaseInvoice(
        supplierId: supplier,
        warehouseId: wh,
        paid: 0,
        paymentMethod: 'credit',
        items: [
          PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: pid, quantity: 10, unitCost: 10, total: 100),
        ],
      );
      await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
            productId: pid,
            warehouseId: wh,
            movementType: 'adjustment',
            quantity: 5,
            unitCost: const Value(10),
            balanceAfter: 15,
          ));
      final r = (await db.getInventoryGlReconciliation())!;
      expect(FinancialUtils.round(await movementsValue() - r.glBalance), 50.0);
      expect(r.isBalanced, isFalse,
          reason: 'بعد إصلاح العمى: صفر تام بين دفتر الحركات والأستاذ');
    });
  });

  group('ب-4: الأقسام الثلاثة (الأستاذ · التقييم الدائم · دفتر الحركات)', () {
    late int pid;

    /// شراء 10×10 ثم بيع 4 ثم مرتجع 1 (مسارات حقيقية): الأستاذ والتقييم والدفتر = 70.
    Future<void> cleanCycle() async {
      final roleId = await db.into(db.roles).insert(RolesCompanion.insert(
          name: 'كاشير ب4', isSystemRole: const Value(false)));
      final uid = await db.createUser(
          username: 'b4_user', password: 'test123', displayName: 'B4', roleId: roleId);
      await grantSalesFlowPermissions(db, roleId);
      await giveTill(db, uid);
      await db.openShift(uid, 0);
      final supplier = await db.insertParty(PartiesCompanion.insert(
          name: 'مورد ب4',
          isCustomer: const Value(false),
          isSupplier: const Value(true)));
      pid = await db.insertProduct(ProductsCompanion.insert(
        code: 'B4-1',
        name: 'صنف ب4',
        salePrice: const Value(20),
        costPrice: const Value(0),
        trackInventory: const Value(true),
      ));
      await db.createPurchaseInvoice(
        supplierId: supplier,
        warehouseId: wh,
        paid: 0,
        paymentMethod: 'credit',
        items: [
          PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: pid, quantity: 10, unitCost: 10, total: 100),
        ],
      );
      final saleId = await db.createSalesInvoice(
        invoiceNumber: 'B4-S-1',
        warehouseId: wh,
        userId: uid,
        subtotal: 80,
        discount: 0,
        tax: 0,
        total: 80,
        paid: 80,
        paymentMethod: 'cash',
        items: [
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: pid,
            quantity: 4,
            unitPrice: 20,
            total: 80,
            costPrice: const Value(10),
          ),
        ],
      );
      final inv = await (db.select(db.salesInvoices)
            ..where((s) => s.id.equals(saleId)))
          .getSingle();
      final items = await db.getSalesInvoiceItems(saleId);
      final p = (await db.getProductById(pid))!;
      await ReturnsRepositoryImpl(db, buildRoundingAccountingService(db))
          .processSalesReturn(
        invoice: inv,
        returnQuantities: {items.single.id: 1},
        productCache: {
          pid: ProductEntity(
              id: p.id, name: p.name, code: p.code, salePrice: p.salePrice,
              costPrice: p.costPrice, currentStock: p.currentStock,
              minStock: p.minStock, trackInventory: p.trackInventory),
        },
        reason: 'ب4',
        userId: uid,
        userName: 'B4',
      );
    }

    Future<void> insertMovement(String type, double qty, double cost) => db
        .into(db.stockMovements)
        .insert(StockMovementsCompanion.insert(
          productId: pid,
          warehouseId: wh,
          movementType: type,
          quantity: qty,
          unitCost: Value(cost),
          balanceAfter: 0,
        ));

    test('شراء ثم بيع ثم مرتجع: الأقسام الثلاثة 70.000 وصفر تام ⇒ متزنة', () async {
      await cleanCycle();
      final r = (await db.getInventoryGlReconciliation())!;
      // ignore: avoid_print
      print('[ROUNDING-INV] B4 clean: gl=${r.glBalance} report=${r.reportValue} '
          'book=${r.movementBookValue} dMinor=${r.ledgerVsValuationDeltaMinor} '
          'mMinor=${r.movementVsGlDeltaMinor} unmeasurable=${r.unmeasurableMovementTypes}');
      expect(FinancialUtils.writerMinorUnits(r.glBalance), 70000);
      expect(FinancialUtils.writerMinorUnits(r.reportValue), 70000);
      expect(FinancialUtils.writerMinorUnits(r.movementBookValue), 70000);
      expect(r.ledgerVsValuationDeltaMinor, 0);
      expect(r.movementVsGlDeltaMinor, 0);
      expect(r.unmeasurableMovementTypes, isEmpty);
      expect(r.isBalanced, isTrue);
    });

    test('حركات bin_move بصافي صفر لا تُفقد الاتزان ولا تُعدّ غير قابلة للقياس', () async {
      await cleanCycle();
      await insertMovement('bin_move', 3, 0);
      await insertMovement('bin_move', -3, 0);
      final r = (await db.getInventoryGlReconciliation())!;
      expect(r.unmeasurableMovementTypes, isEmpty);
      expect(r.isBalanced, isTrue);
    });

    test('فجوة وحدة صغرى واحدة في الأستاذ ⇒ غير متزنة بقسمَين معاً', () async {
      await cleanCycle();
      await postInventoryMinor(1);
      final r = (await db.getInventoryGlReconciliation())!;
      expect(r.ledgerVsValuationDeltaMinor, -1);
      expect(r.movementVsGlDeltaMinor, -1);
      expect(r.isBalanced, isFalse);
    });

    test('فجوة وحدة صغرى واحدة في دفتر الحركات وحده ⇒ غير متزنة و`delta` القديم 0', () async {
      await cleanCycle();
      await insertMovement('adjustment', 0.001, 1); // 0.001 = وحدة صغرى
      final r = (await db.getInventoryGlReconciliation())!;
      expect(r.movementVsGlDeltaMinor, 1);
      expect(r.ledgerVsValuationDeltaMinor, 0);
      expect(r.delta.abs() < 1e-9, isTrue);
      expect(r.isBalanced, isFalse);
    });

    test('نوع حركة غير قابل للقياس ⇒ غير متزنة ويُسجَّل نوعه (لا اتزان صامت)', () async {
      await cleanCycle();
      await insertMovement('sale_finished_refund', 1, 0);
      await insertMovement('type_from_the_future', 0, 0);
      final r = (await db.getInventoryGlReconciliation())!;
      expect(r.unmeasurableMovementTypes,
          ['sale_finished_refund', 'type_from_the_future']);
      expect(r.ledgerVsValuationDeltaMinor, 0);
      expect(r.movementVsGlDeltaMinor, 0, reason: 'القيمة لم تتأثر؛ العلّة في القياس');
      expect(r.isBalanced, isFalse);
    });

    test('انحدار: `delta` القديم يساوي Σ(المخزون×التكلفة) − الأستاذ لنفس المدخلات', () async {
      await cleanCycle();
      await postInventoryMinor(9);
      final r = (await db.getInventoryGlReconciliation())!;
      final report = (await db
              .customSelect('SELECT COALESCE(SUM(current_stock*cost_price),0) v '
                  'FROM products WHERE track_inventory = 1')
              .getSingle())
          .data['v'] as num;
      expect(r.reportValue, report.toDouble());
      expect(r.delta, r.reportValue - r.glBalance);
      expect(FinancialUtils.writerMinorUnits(r.delta), -9);
      expect(r.glBalance, closeTo(70.009, 1e-9));
    });
  });
}
