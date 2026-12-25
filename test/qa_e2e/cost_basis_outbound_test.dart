// DEFECT-028 المرحلة A — مُحلِّل تكلفة واحد للصوادر المخزنية (CostBasisResolver)
// واختبارات انحدار المتوسط المرجّح (R1–R9 من .agents/qa/defect_028_design.md §5).
// الأرقام بثلاث خانات (JOD) من حساب يدوي بصيغ updateProductWAC/reverseProductWAC.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/cost_basis_resolver.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sale_cost_resolver.dart' show SaleCostResolver;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';

import 'qa_world.dart';

String _f3(num v) => v.toStringAsFixed(3);

void main() {
  late QaWorld q;
  late QaUser acct;
  late QaUser cashier;
  late int sup;

  setUp(() async {
    DiagnosticLogger.enableTestMode();
    q = await QaWorld.create();
    acct = await q.user(QaRole.accountant);
    cashier = await q.user(QaRole.cashier);
    await q.grantReturns(cashier);
    sup = await q.addSupplier('مورد التكلفة');
    await q.grant(acct, PermissionCodes.purchasesCostEdit);
  });
  tearDown(() => q.dispose());

  Future<int> newProduct(String code, {double cost = 0}) => q.db.insertProduct(
      ProductsCompanion.insert(
          code: code,
          name: 'صنف $code',
          salePrice: const Value(100),
          costPrice: Value(cost),
          trackInventory: const Value(true)));

  Future<int> issue(int pid, double qty) =>
      q.w.container.read(inventoryServiceProvider).createIssueBond(
          items: [InventoryBondItemsCompanion.insert(bondId: 0, productId: pid, quantity: qty)],
          warehouseId: q.warehouseId,
          userId: cashier.id);

  Future<double> lastBondOutCost() async => ((await q.db.customSelect(
              "select unit_cost c from stock_movements where movement_type='bond_out' order by id desc limit 1")
          .getSingle())
      .data['c'] as num)
      .toDouble();

  /// صافي حسابات المخزون (113x) مدين−دائن.
  Future<double> inventoryLedger() async => ((await q.db.customSelect(
              "select coalesce(sum(l.debit - l.credit),0) n from journal_entry_lines l "
              "join journal_entries e on e.id = l.entry_id join accounts a on a.id = l.account_id "
              "where e.is_deleted = 0 and a.code like '113%'")
          .getSingle())
      .data['n'] as num)
      .toDouble();

  Future<double> subledger() async => ((await q.db.customSelect(
              'select coalesce(sum(current_stock * cost_price),0) n from products where track_inventory = 1')
          .getSingle())
      .data['n'] as num)
      .toDouble();

  Future<int> count(String table) async =>
      (await q.db.customSelect('select count(*) c from $table').getSingle()).data['c'] as int;

  /// 50@60 ← شراء 10@70 ← تحويل 5 إلى مستودع 2 ← شراء 4@55 (مثال DEFECT-028).
  Future<QaCatalog> defectSetup() async {
    final cat = await q.seedCatalog();
    final w2 = await q.w.addWarehouse('W2');
    await q.purchase(acct, sup, {cat.a: (qty: 10, cost: 70)});
    await q.transferLegacy(q.warehouseId, w2, {cat.a: 5});
    await q.purchase(acct, sup, {cat.a: (qty: 4, cost: 55)});
    return cat;
  }

  group('DEFECT-028: سند الإخراج بتكلفة الصنف', () {
    test('الوحدة تُقيَّد 61.250 لا 61.215، والأستاذ = الدفتر المساعد بلا فرق دائم', () async {
      final cat = await defectSetup();
      final wh = await (q.db.select(q.db.inventoryBalances)
            ..where((b) => b.productId.equals(cat.a) & b.warehouseId.equals(q.warehouseId)))
          .getSingle();
      expect(_f3(wh.averageCost), '61.215', reason: 'متوسط المستودع يتباعد عمداً (الشرط المسبق للعيب)');
      expect(_f3(await q.productCost(cat.a)), '61.250');

      final bondId = await issue(cat.a, 1);

      expect(_f3(await lastBondOutCost()), '61.250');
      expect(_f3(await q.productCost(cat.a)), '61.250', reason: 'الصادر لا يغيّر المتوسط (R8)');
      final je = await q.db.customSelect(
          "select l.debit d, l.credit c from journal_entry_lines l join journal_entries e on e.id = l.entry_id "
          "where e.reference_type='inventory_bond' and e.reference_id = $bondId").get();
      expect(je.map((r) => _f3((r.data['d'] as num) + (r.data['c'] as num))).toSet(), {'61.250'});
      // الأستاذ: 3000+700+220−61.250 (A) + 1500 (B) ، والدفتر المساعد 63×61.250 + 30×50
      expect(_f3(await inventoryLedger()), '5358.750');
      expect((await inventoryLedger() - await subledger()).abs(), lessThan(0.001));
    });

    test('recalculateProductWAC لا يتلوث بحركات الإخراج', () async {
      final cat = await defectSetup();
      await issue(cat.a, 20);
      await q.db.recalculateProductWAC(cat.a);
      expect(_f3(await q.productCost(cat.a)), '61.250');
      expect((await q.productCost(cat.a) - 61.25).abs(), lessThan(1e-6));
    });
  });

  group('سياسة التكلفة الصفرية للصرف (zero_cost_policy)', () {
    Future<int> zeroCostProduct(String code) async {
      final pid = await newProduct(code);
      await q.db.adjustStock(productId: pid, warehouseId: q.warehouseId, quantity: 5, type: 'adjustment');
      return pid;
    }

    int zeroLogs() => DiagnosticLogger.testLog.where((l) => l.contains('ZERO-COST') && l.contains('outbound')).length;

    test('warn (صريحة): يُحفظ بتكلفة صفر بلا قيد مع سجل تشخيصي واحد', () async {
      final pid = await zeroCostProduct('Z1');
      await q.db.setSetting('zero_cost_policy', 'warn');
      final je = await count('journal_entries');
      final logs0 = zeroLogs();
      await issue(pid, 1);
      expect(await lastBondOutCost(), 0);
      expect(await q.stockOf(pid), 4);
      expect(await count('journal_entries'), je, reason: 'لا قيد بتكلفة صفرية');
      expect(zeroLogs(), logs0 + 1);
    });

    test('block: يُرفض برسالة عربية ولا يبقى سند ولا حركة ولا قيد', () async {
      final pid = await zeroCostProduct('Z2');
      await q.db.setSetting('zero_cost_policy', 'block');
      final before = [await count('inventory_bonds'), await count('stock_movements'), await count('journal_entries')];
      await expectLater(
          issue(pid, 1),
          throwsA(isA<OutboundCostRequiredException>().having((e) => e.toString(), 'message',
              allOf(contains('تعذّر الصرف'), contains('فاتورة شراء'), contains('تسوية جردية'),
                  contains('السماح بالبيع بالتكلفة الصفرية')))));
      expect([await count('inventory_bonds'), await count('stock_movements'), await count('journal_entries')],
          before);
      expect(await q.stockOf(pid), 5);
    });

    test('block ثم فاتورة شراء تحدّد التكلفة: يصرف بتكلفة الصنف', () async {
      final pid = await zeroCostProduct('Z3');
      await q.db.setSetting('zero_cost_policy', 'block');
      await q.purchase(acct, sup, {pid: (qty: 4, cost: 3)}); // (5×0 + 4×3)/9 = 1.333
      final cost = await q.productCost(pid);
      expect(_f3(cost), '1.333');
      await issue(pid, 1);
      expect(await lastBondOutCost(), closeTo(cost, 1e-9));
    });

    test('block ثم تسوية جردية بتكلفة: يصرف بمتوسط المستودع (حارس الصفر)', () async {
      final pid = await zeroCostProduct('Z4');
      await q.db.setSetting('zero_cost_policy', 'block');
      await q.db.adjustStock(
          productId: pid, warehouseId: q.warehouseId, quantity: 5, type: 'adjustment', unitCost: 4);
      expect(await q.productCost(pid), 0, reason: 'التسوية لا تحدّث cost_price');
      await issue(pid, 1);
      expect(_f3(await lastBondOutCost()), '2.000', reason: '(5×0 + 5×4)/10 متوسط المستودع');
    });

    test('allow: يُحفظ صامتاً بلا سجل', () async {
      final pid = await zeroCostProduct('Z5');
      await q.db.setSetting('zero_cost_policy', 'allow');
      final logs0 = zeroLogs();
      await issue(pid, 1);
      expect(await lastBondOutCost(), 0);
      expect(zeroLogs(), logs0);
    });
  });

  group('المُحلِّل: السلسلة والحالات الحدّية', () {
    test('cost_price ← متوسط المستودع ← متوسط الشراء ← لا شيء', () async {
      final pid = await newProduct('CH', cost: 7);
      final r = CostBasisResolver(q.db);
      Future<ResolvedCostBasis> go() async =>
          r.resolveOutbound(product: (await q.db.getProductById(pid))!, warehouseId: q.warehouseId);

      var res = await go();
      expect([_f3(res.cost), res.source], ['7.000', CostBasisSource.productWac]);

      await q.db.adjustStock(
          productId: pid, warehouseId: q.warehouseId, quantity: 3, type: 'purchase', unitCost: 9);
      await q.db.customStatement('UPDATE products SET cost_price = 0 WHERE id = $pid');
      res = await go();
      expect([_f3(res.cost), res.source], ['9.000', CostBasisSource.warehouseAverage]);

      await q.db.customStatement('UPDATE inventory_balances SET average_cost = 0 WHERE product_id = $pid');
      expect((await go()).source, CostBasisSource.none);

      await q.purchase(acct, sup, {pid: (qty: 2, cost: 5)});
      await q.db.customStatement('UPDATE products SET cost_price = 0 WHERE id = $pid');
      await q.db.customStatement('UPDATE inventory_balances SET average_cost = 0 WHERE product_id = $pid');
      res = await go();
      expect([_f3(res.cost), res.source], ['5.000', CostBasisSource.purchaseAverage]);
    });

    test('منتج متعدد الوحدات: متوسط الشراء بوحدة الأساس (2 كرتونة × 12 بسعر 6.000 = 0.500)', () async {
      final pid = await newProduct('UOM');
      await q.w.container.read(purchasesRepositoryProvider).createInvoice(CreatePurchaseInvoiceParams(
            supplierId: sup,
            warehouseId: q.warehouseId,
            paid: 0,
            paymentMethod: 'credit',
            userId: acct.id,
            items: [
              PurchaseItemParams(
                  productId: pid, quantity: 2, unitCost: 6, salePrice: 0, taxRate: 0, taxAmount: 0,
                  unitName: 'كرتونة', quantityInBase: 12),
            ],
          ));
      final item = await q.db.customSelect(
          'select quantity qy, unit_cost c, quantity_in_base f from purchase_invoice_items').getSingle();
      expect([item.data['qy'], _f3(item.data['c'] as num), item.data['f']], [24, '0.500', 12],
          reason: 'الكمية مخزّنة بوحدة الأساس والتكلفة لوحدة الأساس');
      expect(_f3(await q.productCost(pid)), '0.500');

      expect(_f3(await SaleCostResolver(q.db).purchaseAverageCost(pid)), '0.500');

      // cost_price وحارس المستودع صفر ⇒ يصل المسار الثالث ويُصرف بـ0.500
      await q.db.customStatement('UPDATE products SET cost_price = 0 WHERE id = $pid');
      await q.db.customStatement('UPDATE inventory_balances SET average_cost = 0 WHERE product_id = $pid');
      await issue(pid, 6);
      expect(_f3(await lastBondOutCost()), '0.500');
    });

    test('مخزون صفري: يبقى cost_price والسند يرفض الكمية؛ سالب: المُحلِّل يقرأ cost_price', () async {
      final pid = await newProduct('ZS', cost: 5);
      final r = CostBasisResolver(q.db);
      await expectLater(issue(pid, 1), throwsA(isA<StateError>()));
      expect(await count('inventory_bonds'), 0);

      await q.db.customStatement('UPDATE products SET current_stock = -2 WHERE id = $pid');
      final res = await r.resolveOutbound(
          product: (await q.db.getProductById(pid))!, warehouseId: q.warehouseId);
      expect([_f3(res.cost), res.source], ['5.000', CostBasisSource.productWac]);
    });

    test('أول معاملة: صنف جديد، شراء 3@2.000 ثم صرف 1 بتكلفة 2.000', () async {
      final pid = await newProduct('FIRST');
      await q.purchase(acct, sup, {pid: (qty: 3, cost: 2)});
      expect(_f3(await q.productCost(pid)), '2.000');
      await issue(pid, 1);
      expect(_f3(await lastBondOutCost()), '2.000');
      expect(_f3(await q.productCost(pid)), '2.000');
    });
  });

  group('انحدار المتوسط المرجّح (11 حالة R1–R10 + مرتجع الشراء)', () {
    /// R1: 10@1.250 ثم 5@1.400 ⇒ 19.500 ÷ 15 = 1.300 (يعيد الفاتورة الثانية).
    Future<({int pid, int inv2})> blended() async {
      final pid = await newProduct('WAC');
      await q.openShift(cashier);
      await q.purchase(acct, sup, {pid: (qty: 10, cost: 1.25)});
      final inv2 = await q.purchase(acct, sup, {pid: (qty: 5, cost: 1.4)});
      return (pid: pid, inv2: inv2);
    }

    test('R1: شراء 10@1.250 ثم 5@1.400 = 1.300', () async {
      final s = await blended();
      expect(_f3(await q.productCost(s.pid)), '1.300');
      expect(await q.stockOf(s.pid), 15);
    });

    test('R2: بيع 6 يبقي المتوسط 1.300 وتكلفة المبيعات 7.800 والباقي 11.700', () async {
      final s = await blended();
      final saleId = await q.sell(cashier, [q.line(s.pid, 6, 100)]);
      expect(_f3(await q.productCost(s.pid)), '1.300');
      final item = (await q.db.getSalesInvoiceItems(saleId)).single;
      expect(_f3(item.quantity * item.costPrice), '7.800');
      expect(_f3(await q.stockOf(s.pid) * await q.productCost(s.pid)), '11.700');
    });

    test('R3: مرتجع بيع 2 لا يمسّ المتوسط (قرار المالك): 1.300 والرصيد 11 بقيمة 14.300', () async {
      final s = await blended();
      final saleId = await q.sell(cashier, [q.line(s.pid, 6, 100)]);
      expect(await q.returnInvoice(cashier, saleId, {s.pid: 2}), isTrue);
      expect(_f3(await q.productCost(s.pid)), '1.300');
      expect(await q.stockOf(s.pid), 11);
      expect(_f3(await q.stockOf(s.pid) * await q.productCost(s.pid)), '14.300');
    });

    test('R4: مرتجع شراء 5@1.400 من 11 يعكس المتوسط = 1.217 والقيمة 7.300', () async {
      final s = await blended();
      final saleId = await q.sell(cashier, [q.line(s.pid, 6, 100)]);
      await q.returnInvoice(cashier, saleId, {s.pid: 2});
      await q.purchaseReturn(s.inv2, {s.pid: 5}); // (14.300 − 7.000) ÷ 6
      expect(_f3(await q.productCost(s.pid)), '1.217');
      expect(await q.stockOf(s.pid), 6);
      expect(_f3(await q.stockOf(s.pid) * await q.productCost(s.pid)), '7.300');
    });

    test('مرتجع الشراء يعكس أثره على المتوسط (قرار المحاسب): 10@100 ثم 10@120 ثم مرتجع الثانية = 100', () async {
      final pid = await newProduct('PRET');
      await q.purchase(acct, sup, {pid: (qty: 10, cost: 100)});
      final second = await q.purchase(acct, sup, {pid: (qty: 10, cost: 120)});
      expect(_f3(await q.productCost(pid)), '110.000');
      await q.purchaseReturn(second, {pid: 10});
      expect(_f3(await q.productCost(pid)), '100.000');
      expect(await q.stockOf(pid), 10);
    });

    test('R5: مخزون صفر ثم شراء 3@2.000 = 2.000', () async {
      final pid = await newProduct('R5');
      await q.purchase(acct, sup, {pid: (qty: 3, cost: 2)});
      expect(_f3(await q.productCost(pid)), '2.000');
    });

    test('R6: رصيد سالب (−2 @1.300) ثم شراء 5@1.500 = 1.633', () async {
      final pid = await newProduct('R6');
      await q.openShift(cashier);
      await q.db.setSetting('enable_negative_sales', 'true');
      await q.purchase(acct, sup, {pid: (qty: 10, cost: 1.3)});
      await q.sell(cashier, [q.line(pid, 12, 100)]);
      expect(await q.stockOf(pid), -2);
      expect(_f3(await q.productCost(pid)), '1.300');
      await q.purchase(acct, sup, {pid: (qty: 5, cost: 1.5)});
      expect(_f3(await q.productCost(pid)), '1.633'); // (−2.600 + 7.500) ÷ 3
      expect(await q.stockOf(pid), 3);
    });

    test('R7: وحدات — كرتونتان من 12 بسعر 6.000 ثم بيع كرتونة (12 قطعة): تكلفة 6.000', () async {
      final pid = await newProduct('R7');
      await q.openShift(cashier);
      await q.w.container.read(purchasesRepositoryProvider).createInvoice(CreatePurchaseInvoiceParams(
            supplierId: sup,
            warehouseId: q.warehouseId,
            paid: 0,
            paymentMethod: 'credit',
            userId: acct.id,
            items: [
              PurchaseItemParams(
                  productId: pid, quantity: 2, unitCost: 6, salePrice: 0, taxRate: 0, taxAmount: 0,
                  unitName: 'كرتونة', quantityInBase: 12),
            ],
          ));
      expect(_f3(await q.productCost(pid)), '0.500');
      final saleId = await q.sell(cashier, [q.line(pid, 12, 100)]);
      final it = (await q.db.getSalesInvoiceItems(saleId)).single;
      expect(_f3(it.quantity * it.costPrice), '6.000');
      expect(_f3(await q.productCost(pid)), '0.500');
    });

    test('R8: الصادر غير البيعي (سند إخراج، تالف، تسوية) لا يغيّر cost_price أبداً', () async {
      final s = await blended();
      await issue(s.pid, 3);
      expect(_f3(await q.productCost(s.pid)), '1.300');
      await q.db.adjustStock(
          productId: s.pid, warehouseId: q.warehouseId, quantity: -2, type: 'damage');
      expect(_f3(await q.productCost(s.pid)), '1.300');
      await q.db.adjustStock(
          productId: s.pid, warehouseId: q.warehouseId, quantity: -1, type: 'adjustment');
      expect(_f3(await q.productCost(s.pid)), '1.300');
      expect(await q.stockOf(s.pid), 9);
    });

    test('R9: تقريب قيمة السطر لا الوحدة: 7 × 61.214689 = 428.503', () async {
      final pid = await newProduct('R9', cost: 61.214689);
      await q.db.adjustStock(
          productId: pid, warehouseId: q.warehouseId, quantity: 10, type: 'purchase', unitCost: 61.214689);
      final bondId = await issue(pid, 7);
      final lines = await q.db.customSelect(
          "select l.debit d, l.credit c from journal_entry_lines l join journal_entries e on e.id = l.entry_id "
          "where e.reference_type='inventory_bond' and e.reference_id = $bondId").get();
      final debit = lines.fold<double>(0, (s, r) => s + (r.data['d'] as num));
      final credit = lines.fold<double>(0, (s, r) => s + (r.data['c'] as num));
      expect(_f3(debit), '428.503');
      expect(_f3(credit), '428.503', reason: 'القيد متوازن');
    });

    test('R10: الأستاذ = الدفتر المساعد بعد شراء وتحويل وسند إخراج وبيع (فرق < 0.001)', () async {
      final cat = await defectSetup();
      await q.openShift(cashier);
      await issue(cat.a, 3);
      await q.sell(cashier, [q.line(cat.a, 5, 100)]);
      await issue(cat.a, 2);
      expect((await inventoryLedger() - await subledger()).abs(), lessThan(0.001));
    });
  });
}