// ═══════════════════════════════════════════════════════════════════════════
// جرد التقريب (ح-5 الخطوة أ) — مطابقة المخزون (ش12 / DEFECT-182).
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/rounding_inventory_report.md §مطابقة المخزون.
// `getInventoryGlReconciliation` اليوم: (1) «متزنة» إن كان |الفرق| < 0.01
// (`accounting_reports_dao.dart:1828`)؛ (2) عمياء لفجوة دفتر الحركات لأنها تقارن
// `Σ current_stock × cost_price` بالأستاذ ولا تقرأ `stock_movements` إطلاقاً.
// السلوك الحالي ثُبّت باختبارات ملزِمة، والمطلوب بعد الإصلاح (صفر تام بعد إصلاح
// العمى) باختبارات مواصفة متخطّاة بأسبابها.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';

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

  group('R: مطابقة المخزون بحد 0.01 (السلوك الحالي، DEFECT-182)', () {
    test('قاعدة فارغة: متزنة وكل الأرقام صفر', () async {
      final r = (await db.getInventoryGlReconciliation())!;
      expect(r.delta, 0);
      expect(r.isBalanced, isTrue);
    });

    test('فرق 9 وحدات صغرى (0.009) يُعدّ «متزناً» اليوم (الحد 0.01)', () async {
      await postInventoryMinor(9);
      final r = (await db.getInventoryGlReconciliation())!;
      // ignore: avoid_print
      print('[ROUNDING-INV] R delta=${r.delta} isBalanced=${r.isBalanced}');
      expect(FinancialUtils.toMinorUnits(r.delta.abs()), 9);
      expect(r.isBalanced, isTrue,
          reason: 'writer_tolerance_baseline: |delta| < 0.01 ⇒ متزنة');
    });

    test('فرق 11 وحدة صغرى (0.011) يُعدّ غير متزن', () async {
      await postInventoryMinor(11);
      final r = (await db.getInventoryGlReconciliation())!;
      expect(r.isBalanced, isFalse);
    });

    test('عمى فجوة دفتر الحركات: حركة بلا قيد ولا رصيد ⇒ تبقى «متزنة»', () async {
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
      expect(r.isBalanced, isTrue,
          reason: 'DEFECT-182: الدالة لا تقرأ stock_movements فلا ترى الفجوة');
    });
  });

  group('R: المواصفة بعد الإصلاح (تُفعَّل مع ح-5 البند 4 وإصلاح DEFECT-182)', () {
    test('أي فرق ≠ 0 بالوحدات الصغرى (0.009) ⇒ غير متزنة', () async {
      await postInventoryMinor(9);
      final r = (await db.getInventoryGlReconciliation())!;
      expect(FinancialUtils.toMinorUnits(r.delta), isNot(0));
      expect(r.isBalanced, isFalse,
          reason: 'صفر تام 0.000: 9 وحدات صغرى فرق غير معالَج');
    }, skip: 'DEFECT-182/DEFECT-216: المطابقة: باقٍ 9 وحدات صغرى تُعدّ «متزنة» '
        'بحد < 0.01 (accounting_reports_dao.dart:1828)؛ المطلوب صفر تام');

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
    }, skip: 'DEFECT-182: المطابقة عمياء لفجوة دفتر الحركات: فجوة 50.000 '
        '(50000 وحدة صغرى) بين Σ stock_movements والأستاذ ولا تظهر في isBalanced');
  });
}
