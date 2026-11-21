// DEFECT-028 المرحلة C — التشفية وتكلفة الجرد.
//
// القرار (المالك والمحاسب): المتوسط المرجّح للمنشأة products.cost_price هو أساس كل
// صرف. الذبيحة تخرج بتكلفة CostBasisResolver لا بما يكتبه المستخدم؛ والنواتج
// تُمزج في cost_price عند الإدخال؛ وقيد التشفية بحساب نوع كل صنف؛ وزيادة الجرد
// تدخل بتكلفة وحدة وتُمزج في المتوسط. الأرقام بثلاث خانات عمداً.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sale_cost_resolver.dart' show CostRequiredException;

import '../helpers/grant_sales_flow_permissions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late int warehouseId;
  late int userId;
  late int supplierId;

  // خام 1131 · تام 1134 · بضاعة 1136 · عجز 6216 · فائض 4317
  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'كاشير', isSystemRole: const Value(false)),
        );
    await grantSalesFlowPermissions(db, roleId);
    userId = await db.createUser(
      username: 'bc_user',
      password: 'test123',
      displayName: 'BC',
      roleId: roleId,
    );
    warehouseId = (await db.getDefaultWarehouse())!.id;
    supplierId = await db.insertParty(PartiesCompanion.insert(
      name: 'مورد',
      isCustomer: const Value(false),
      isSupplier: const Value(true),
    ));
  });

  tearDown(() => db.close());

  Future<int> product(String code, String type,
      {double cost = 0, bool negative = false}) {
    return db.insertProduct(ProductsCompanion.insert(
      code: code,
      name: code,
      costPrice: Value(cost),
      salePrice: const Value(0),
      trackInventory: const Value(true),
      productType: Value(type),
      allowNegativeSale: Value(negative),
    ));
  }

  Future<void> buy(int productId, double qty, double unitCost) =>
      db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        userId: userId,
        paid: 0,
        paymentMethod: 'credit',
        invoiceDate: DateTime.now(),
        items: [
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productId,
            quantity: qty,
            unitCost: unitCost,
            total: qty * unitCost,
          ),
        ],
      ).then((_) {});

  Future<void> seed(int productId, double qty, {double cost = 0}) =>
      db.adjustStock(
        productId: productId,
        warehouseId: warehouseId,
        quantity: qty,
        type: 'initial',
        unitCost: cost,
      );

  Future<double> costOf(int id) async => (await db.getProductById(id))!.costPrice;
  Future<double> stockOf(int id) async =>
      (await db.getProductById(id))!.currentStock;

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

  Future<List<double>> entryTotals(String refType, int orderId) async {
    final r = await db.customSelect(
      'SELECT COALESCE(SUM(l.debit),0) AS d, COALESCE(SUM(l.credit),0) AS c, '
      'COUNT(DISTINCT e.id) AS n FROM journal_entry_lines l '
      'JOIN journal_entries e ON e.id = l.entry_id '
      'WHERE e.reference_type = ? AND e.reference_id = ?',
      variables: [Variable.withString(refType), Variable.withInt(orderId)],
    ).getSingle();
    return [
      (r.data['d'] as num).toDouble(),
      (r.data['c'] as num).toDouble(),
      (r.data['n'] as num).toDouble(),
    ];
  }

  Future<void> expectBalancedEntry(String refType, int orderId) async {
    final t = await entryTotals(refType, orderId);
    expect(t[2], 1, reason: 'one entry for $refType');
    expect(t[0], closeTo(t[1], 0.0005));
    expect(t[0], greaterThan(0));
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
          reason: 'R11: account ${e.value} must equal value of ${e.key}');
    }
  }

  Future<List<Map<String, dynamic>>> orderLines(int orderId) =>
      db.getButcheryOrderLines(orderId);

  /// أمر تشفية بالقالب والمخرجات. [outs] = (منتج، وزن، ثانوي، سعر تقييم).
  Future<int> order(
    int carcass,
    List<(int, double, bool, double)> outs, {
    required double weight,
    String method = 'by_weight',
    double qty = 1,
    double manualCost = 0,
  }) async {
    final t = await db.createButcheryTemplate(
        carcassProductId: carcass, name: 'T${outs.length}$weight$method',
        valuationMethod: method);
    for (final o in outs) {
      await db.addButcheryTemplateLine(
          templateId: t,
          outputProductId: o.$1,
          expectedYieldPercent: 0,
          isByProduct: o.$3,
          valuationPrice: o.$4);
    }
    return db.createButcheryOrder(
      carcassProductId: carcass,
      warehouseId: warehouseId,
      carcassQuantity: qty,
      carcassWeight: weight,
      carcassTotalCost: manualCost,
      templateId: t,
      outputs: [
        for (final o in outs)
          {
            'outputProductId': o.$1,
            'actualWeight': o.$2,
            'isByProduct': o.$3,
            'salePrice': o.$4,
          },
      ],
    );
  }

  group('التشفية: تكلفة الذبيحة من المتوسط المرجّح والتوزيع', () {
    test('ذبيحة بتكلفة معروفة 120.000: نواتج 80.000/40.000 وcost_price 8.000', () async {
      final carcass = await product('C-CAR', 'raw_material');
      final thigh = await product('C-TH', 'finished_goods');
      final bone = await product('C-BN', 'general');
      await buy(carcass, 1, 120); // cost_price 120.000، حساب 1131 = 120.000
      expect(await costOf(carcass), closeTo(120.000, 0.0005));

      // المستخدم كتب 999 خطأً: يُتجاهل لأن التكلفة معروفة.
      final id = await order(carcass,
          [(thigh, 10, false, 0), (bone, 5, false, 0)],
          weight: 15, manualCost: 999);
      final res = await db.postButcheryOrder(id);

      final lines = await orderLines(id);
      expect((lines[0]['allocated_cost'] as num).toDouble(), closeTo(80.000, 0.0005));
      expect((lines[1]['allocated_cost'] as num).toDouble(), closeTo(40.000, 0.0005));
      expect((lines[0]['unit_cost'] as num).toDouble(), closeTo(8.000, 0.0005));
      expect((lines[1]['unit_cost'] as num).toDouble(), closeTo(8.000, 0.0005));
      expect(await costOf(thigh), closeTo(8.000, 0.0005));
      expect(await costOf(bone), closeTo(8.000, 0.0005));
      expect(await costOf(carcass), closeTo(120.000, 0.0005),
          reason: 'الصادر لا يمسّ متوسط الذبيحة');
      expect(await stockOf(carcass), 0);
      expect(res['allocatedCost'], closeTo(120.000, 0.0005));
      final stored = await db.customSelect(
          'SELECT carcass_total_cost FROM butchery_orders WHERE id = ?',
          variables: [Variable.withInt(id)]).getSingle();
      expect((stored.data['carcass_total_cost'] as num).toDouble(), closeTo(120.000, 0.0005));

      // قيد بحساب النوع: دائن الخام 1131، مدين التام 1134 والبضاعة 1136.
      await expectBalancedEntry('butchery_order', id);
      expect(await net('1131'), closeTo(0, 0.0005));
      expect(await net('1134'), closeTo(80.000, 0.0005));
      expect(await net('1136'), closeTo(40.000, 0.0005));
      await expectR11();
    });

    test('هالك التشفية: وزن 20 ونواتج 15 ⇒ هالك 30.000 وتكلفة وحدة 6.000', () async {
      final carcass = await product('L-CAR', 'raw_material');
      final a = await product('L-A', 'finished_goods');
      final b = await product('L-B', 'finished_goods');
      await buy(carcass, 1, 120);
      final id = await order(carcass, [(a, 10, false, 0), (b, 5, false, 0)],
          weight: 20);
      final res = await db.postButcheryOrder(id);
      expect(res['lossWeight'], closeTo(5, 0.0001));
      expect(await costOf(a), closeTo(6.000, 0.0005));
      expect(await costOf(b), closeTo(6.000, 0.0005));
      expect(await net('6216'), closeTo(30.000, 0.0005), reason: 'الهالك على عجز المخزون');
      expect(await net('1134'), closeTo(90.000, 0.0005));
      expect(await net('1131'), closeTo(0, 0.0005));
      await expectBalancedEntry('butchery_order', id);
      await expectR11();
    });

    test('بقيمة البيع: ثانوي 10.000 ورئيسي 90.000 (11.250 للوحدة)', () async {
      final carcass = await product('V-CAR', 'raw_material');
      final main = await product('V-MAIN', 'finished_goods');
      final by = await product('V-BY', 'general');
      await buy(carcass, 1, 100);
      final id = await order(
          carcass, [(main, 8, false, 5), (by, 2, true, 5)],
          weight: 10, method: 'sales_value');
      await db.postButcheryOrder(id);
      expect(await costOf(main), closeTo(11.250, 0.0005));
      expect(await costOf(by), closeTo(5.000, 0.0005));
      await expectBalancedEntry('butchery_order', id);
      await expectR11();
    });

    test('الناتج بمخزون سابق: المتوسط المرجّح (10@5.000 + 10@8.000 = 6.500)', () async {
      final carcass = await product('W-CAR', 'raw_material');
      final out = await product('W-OUT', 'finished_goods');
      await buy(carcass, 1, 80);
      await buy(out, 10, 5); // cost_price 5.000
      final id = await order(carcass, [(out, 10, false, 0)], weight: 10);
      await db.postButcheryOrder(id);
      expect(await costOf(out), closeTo(6.500, 0.0005));
      expect(await stockOf(out), 20);
      await expectR11();
    });

    test('مخزون سالب للذبيحة (مسموح) ما زال يستعمل cost_price 120.000', () async {
      final carcass = await product('N-CAR', 'raw_material', cost: 120, negative: true);
      final out = await product('N-OUT', 'finished_goods');
      final id = await order(carcass, [(out, 15, false, 0)], weight: 15);
      await db.postButcheryOrder(id);
      expect(await stockOf(carcass), -1);
      expect(await costOf(out), closeTo(8.000, 0.0005));
    });

    test('العكس: يعيد المخزون والقيد ويبقى R11', () async {
      final carcass = await product('R-CAR', 'raw_material');
      final a = await product('R-A', 'finished_goods');
      final b = await product('R-B', 'general');
      await buy(carcass, 2, 60); // 120 للاثنتين
      final id = await order(carcass, [(a, 10, false, 0), (b, 5, false, 0)],
          weight: 15);
      await db.postButcheryOrder(id);
      await expectR11();
      await db.reverseButcheryOrder(id);
      expect(await stockOf(a), 0);
      expect(await stockOf(b), 0);
      expect(await stockOf(carcass), 2);
      expect(await net('1131'), closeTo(120.000, 0.0005));
      expect(await net('1134'), closeTo(0, 0.0005));
      expect(await net('1136'), closeTo(0, 0.0005));
      await expectR11();
    });

    test('R11 بعد دورة كاملة: شراء ثم أمران ثم عكس أحدهما', () async {
      final carcass = await product('Z-CAR', 'raw_material');
      final a = await product('Z-A', 'finished_goods');
      final b = await product('Z-B', 'general');
      await buy(carcass, 3, 40.125);
      await expectR11();
      final o1 = await order(carcass, [(a, 7, false, 0), (b, 3, false, 0)],
          weight: 11);
      await db.postButcheryOrder(o1);
      await expectR11();
      final o2 = await order(carcass, [(a, 6, false, 0), (b, 4, false, 0)],
          weight: 10);
      await db.postButcheryOrder(o2);
      await expectR11();
      await db.reverseButcheryOrder(o1);
      await expectR11();
    });
  });

  group('التشفية: ذبيحة بلا تكلفة معروفة تخضع للسياسة', () {
    test('block: تُمنع ولا يتغير شيء', () async {
      await db.setSetting('zero_cost_policy', 'block');
      final carcass = await product('B-CAR', 'raw_material');
      final out = await product('B-OUT', 'finished_goods');
      await seed(carcass, 1);
      final id = await order(carcass, [(out, 10, false, 0)], weight: 10);
      await expectLater(db.postButcheryOrder(id), throwsA(isA<CostRequiredException>()));
      expect(await stockOf(carcass), 1);
      expect(await stockOf(out), 0);
      expect((await entryTotals('butchery_order', id))[2], 0);
      final st = await db.customSelect('SELECT status FROM butchery_orders WHERE id = ?',
          variables: [Variable.withInt(id)]).getSingle();
      expect(st.data['status'], 'draft');
    });

    test('block مع تكلفة مدخلة 90.000 صراحةً: تُعتمد احتياطاً', () async {
      await db.setSetting('zero_cost_policy', 'block');
      final carcass = await product('M-CAR', 'raw_material');
      final out = await product('M-OUT', 'finished_goods');
      await seed(carcass, 1);
      final id = await order(carcass, [(out, 9, false, 0)],
          weight: 9, manualCost: 90);
      await db.postButcheryOrder(id);
      expect(await costOf(out), closeTo(10.000, 0.0005));
    });

    for (final policy in ['warn', 'allow']) {
      test('$policy: تُرحَّل بتكلفة صفرية بلا قيد ولا cost_price للناتج', () async {
        await db.setSetting('zero_cost_policy', policy);
        final carcass = await product('Q-CAR-$policy', 'raw_material');
        final out = await product('Q-OUT-$policy', 'finished_goods');
        await seed(carcass, 1);
        final id = await order(carcass, [(out, 10, false, 0)], weight: 10);
        await db.postButcheryOrder(id);
        expect(await costOf(out), 0);
        expect(await stockOf(out), 10);
        expect((await entryTotals('butchery_order', id))[2], 0,
            reason: 'لا قيد صفري صامت');
      });
    }
  });

  group('تسوية الجرد: زيادة بتكلفة وحدة تحدّث المتوسط', () {
    Future<int> makeTask() async {
      final planId = await db.createCycleCountPlan(
        name: 'خطة', warehouseId: warehouseId, frequency: 'monthly',
        productsPerTask: 50, createdBy: userId,
      );
      final taskId = await db.generateCycleCountTask(
        planId: planId, warehouseId: warehouseId, productsPerTask: 50,
        assignedTo: userId,
      );
      await db.startCycleCountTask(taskId);
      return taskId;
    }

    Future<void> count(int taskId, int productId, double qty) async {
      final item = (await db.getCycleCountItems(taskId))
          .firstWhere((i) => i.productId == productId);
      await db.submitCount(itemId: item.id, countedQty: qty);
    }

    test('تكلفة المستخدم 8.000 على زيادة 10 فوق 10@5.000 ⇒ 6.500 وقيد 80.000', () async {
      final p = await product('S-A', 'general', cost: 5);
      await seed(p, 10, cost: 5);
      final task = await makeTask();
      await count(task, p, 20);
      await db.finalizeCycleCountTask(task, surplusUnitCosts: {p: 8.0});
      expect(await costOf(p), closeTo(6.500, 0.0005));
      expect(await stockOf(p), 20);
      expect(await net('1136'), closeTo(80.000, 0.0005));
      expect(await net('4317'), closeTo(-80.000, 0.0005));
      await expectBalancedEntry('cycle_count', task);
    });

    test('بلا تكلفة مدخلة: cost_price الحالية 5.000 دون تغيير وقيد 25.000', () async {
      final p = await product('S-B', 'general', cost: 5);
      await seed(p, 10, cost: 5);
      final task = await makeTask();
      await count(task, p, 15);
      await db.finalizeCycleCountTask(task);
      expect(await costOf(p), closeTo(5.000, 0.0005));
      expect(await net('1136'), closeTo(25.000, 0.0005));
    });

    test('صنف cost_price=0 ومتوسط شراء 4.000: يُمزج 10@0 + 10@4 = 2.000', () async {
      final p = await product('S-C', 'general');
      await buy(p, 10, 4); // cost_price 4.000
      // صفّر يدوياً (حالة DEFECT-028: تكلفة مفقودة والشراء موجود).
      await db.customStatement('UPDATE products SET cost_price = 0 WHERE id = ?', [p]);
      final task = await makeTask();
      await count(task, p, 20);
      await db.finalizeCycleCountTask(task);
      // المتوسط المحلول 4.000 (متوسط الشراء) يُمزج مع 10@0.
      expect(await costOf(p), closeTo(2.000, 0.0005));
      expect(await net('4317'), closeTo(-40.000, 0.0005));
    });

    test('block: لا تتجاوز الحارس — زيادة بتكلفة صفرية تُمنع وتتراجع', () async {
      await db.setSetting('zero_cost_policy', 'block');
      final p = await product('S-D', 'general');
      await seed(p, 10);
      final task = await makeTask();
      await count(task, p, 15);
      await expectLater(db.finalizeCycleCountTask(task),
          throwsA(isA<CostRequiredException>()));
      expect(await stockOf(p), 10);
      final t = await db.customSelect('SELECT status FROM cycle_count_tasks WHERE id = ?',
          variables: [Variable.withInt(task)]).getSingle();
      expect(t.data['status'], isNot('completed'));
    });

    test('warn: الزيادة بتكلفة صفرية تُحفظ بلا قيد ولا cost_price', () async {
      await db.setSetting('zero_cost_policy', 'warn');
      final p = await product('S-E', 'general');
      await seed(p, 10);
      final task = await makeTask();
      await count(task, p, 15);
      await db.finalizeCycleCountTask(task);
      expect(await stockOf(p), 15);
      expect(await costOf(p), 0);
      expect((await entryTotals('cycle_count', task))[2], 0);
    });

    test('جرد المخزون الكامل (finalizeAudit) بتكلفة 8.000 ⇒ 6.500', () async {
      final p = await product('S-F', 'general', cost: 5);
      await seed(p, 10, cost: 5);
      final audit = await db.createStockAudit(userId: userId);
      await db.saveAuditItem(
          auditId: audit, productId: p, actualQuantity: 20, expectedQuantity: 10);
      await db.finalizeAudit(audit, surplusUnitCosts: {p: 8.0});
      expect(await costOf(p), closeTo(6.500, 0.0005));
      expect(await net('1136'), closeTo(80.000, 0.0005));
      await expectBalancedEntry('inventory_audit', audit);
    });
  });
}
