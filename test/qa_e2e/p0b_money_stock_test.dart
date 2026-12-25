// P0-B — سيناريوهات P0 التي لا اختبار آلي لها (أو جزئية): المال/المخزون/
// الضرائب/التقارير. الاسم = رقم السيناريو في .agents/qa/scenario_catalog.md.
// الكتابة دائماً بالخدمات الحقيقية عبر QaWorld؛ SQL للتحقق فقط.
@Tags(['qa', 'p0'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';

import 'qa_world.dart';

DateTime get _from => DateTime.now().subtract(const Duration(days: 1));
DateTime get _to => DateTime.now().add(const Duration(days: 1));

/// يشغّل [f] ويعيد ما رماه (أو null) — لتأكيد الرفض دون افتراض نوع الاستثناء.
Future<Object?> _thrown(Future<Object?> Function() f) async {
  try {
    await f();
  } catch (e) {
    return e;
  }
  return null;
}

/// البيع «رُفض» إن رمى استثناءً أو أعاد فشلاً.
Future<bool> _saleRejected(Future<SaleResult> f) async {
  try {
    return (await f).isFailure;
  } catch (_) {
    return true;
  }
}

typedef _F = ({QaWorld q, QaCatalog cat, QaUser cashier, int shift});

Future<_F> _fresh({double stockA = 50, double stockB = 30, double opening = 0}) async {
  final q = await QaWorld.create();
  addTearDown(q.dispose);
  final cat = await q.seedCatalog(stockA: stockA, stockB: stockB);
  final cashier = await q.user(QaRole.cashier);
  await q.grantReturns(cashier);
  final shift = await q.openShift(cashier, opening: opening);
  return (q: q, cat: cat, cashier: cashier, shift: shift);
}

Future<double> _bankBalance(QaWorld q) async =>
    q.safeBalance((await q.db.getDefaultSafeByType('bank'))!.id);

void main() {
  // ───────────────────────── SAL-004 ─────────────────────────
  group('[SAL-004] دفع متعدد (نقدي 200 + بطاقة 160)', () {
    test('قيدان على خزنتين وتقسيم صحيح في الوردية والتقارير', () async {
      final f = await _fresh();
      final q = f.q, cat = f.cat;
      final cash0 = await q.safeBalance();
      final bank0 = await _bankBalance(q);
      final inv = await q.sell(
          f.cashier, [q.line(cat.a, 2, 100), q.line(cat.b, 2, 80)],
          method: 'mixed', cash: 200, bank: 160);
      expect(await q.safeBalance(), closeTo(cash0 + 200, kEps), reason: 'خزنة النقد +200');
      expect(await _bankBalance(q), closeTo(bank0 + 160, kEps), reason: 'خزنة البنك +160');
      expect((await q.refLines('sales_invoice', inv, '4121')).credit, closeTo(360, kEps));
      final dr = (await q.refLines('sales_invoice', inv, '111')).debit +
          (await q.refLines('sales_invoice', inv, '112')).debit;
      expect(dr, closeTo(360, kEps), reason: 'المدين = نقدية + بنك = 360');
      final agg = await q.shiftTotals(f.shift, forUser: f.cashier);
      expect(agg.salesCash, closeTo(200, kEps));
      expect(agg.salesBank, closeTo(160, kEps));
      expect(await q.stockOf(cat.a), closeTo(48, kEps));
      expect(await q.stockOf(cat.b), closeTo(28, kEps));
      expect((await q.reportTotals()).salesTotal, closeTo(360, kEps));
      await q.journalBalanced();
    });

    test('[SAL-004] [DEFECT-010] (استثنائي) دفع ناقص في «مختلط» بلا عميل يجب أن يُرفض بلا أثر', () async {
      final f = await _fresh();
      final q = f.q;
      final before = await q.snapshot();
      expect(await _saleRejected(q.sellRaw(f.cashier, [q.line(f.cat.a, 2, 100)],
              method: 'mixed', cash: 100, bank: 50, paid: 150)), isTrue,
          reason: 'دفع 150 من 200 بلا عميل يجب أن يُرفض (لا ذمة بلا طرف)');
      await q.expectNoEffect(before, why: 'دفع ناقص بلا عميل');
    });

    test('[SAL-004] [DEFECT-010] بيع آجل بلا عميل يجب أن يُرفض (لا ذمة بلا طرف)', () async {
      final f = await _fresh();
      final q = f.q;
      final before = await q.snapshot();
      expect(await _saleRejected(q.sellRaw(f.cashier, [q.line(f.cat.a, 1, 100)], method: 'credit', paid: 0)), isTrue);
      await q.expectNoEffect(before, why: 'آجل بلا عميل');
    });
  });

  // ───────────────────────── SAL-006 ─────────────────────────
  group('[SAL-006] بيع كمية > الرصيد مع سياسة منع السالب ثم مع السماح', () {
    Future<void> setPolicy(QaWorld q, String wire) async {
      await q.db.setSetting('stock_shortage_policy', wire);
      StockShortagePolicyService.resetCacheForTest();
    }

    test('سياسة «منع»: يُرفض بلا أثر على المخزون/القيود/الخزنة', () async {
      final f = await _fresh(stockA: 5);
      final q = f.q;
      await setPolicy(q, 'block');
      addTearDown(StockShortagePolicyService.resetCacheForTest);
      final before = await q.snapshot();
      expect(await _saleRejected(q.sellRaw(f.cashier, [q.line(f.cat.a, 8, 100)])), isTrue,
          reason: 'بيع 8 من رصيد 5 مع سياسة المنع يجب أن يُرفض');
      await q.expectNoEffect(before, why: 'بيع فوق الرصيد (منع)');
    });

    test('سياسة «سماح بالسالب»: يُقبل والرصيد −3 والقيود متوازنة', () async {
      final f = await _fresh(stockA: 5);
      final q = f.q;
      await setPolicy(q, 'allow_negative');
      addTearDown(StockShortagePolicyService.resetCacheForTest);
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 8, 100)]);
      expect(await q.stockOf(f.cat.a), closeTo(-3, kEps));
      expect(await q.safeBalance(), closeTo(800, kEps));
      expect((await q.refLines('sales_invoice', inv, '4121')).credit, closeTo(800, kEps));
      await q.journalBalanced();
    });
  });

  // ───────────────────────── SAL-007 ─────────────────────────
  group('[SAL-007] خصم سطر وخصم فاتورة ضمن الصلاحية ثم خارجها', () {
    test('ضمن الصلاحية: خصم 10% يُحتسب صافياً في الفاتورة والخزنة والتقرير', () async {
      final f = await _fresh();
      final q = f.q;
      await q.grant(f.cashier, PermissionCodes.posDiscount);
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 2, 100, discountPercent: 10)]);
      expect(await q.safeBalance(), closeTo(180, kEps));
      expect(await q.stockOf(f.cat.a), closeTo(48, kEps));
      final gross = (await q.refLines('sales_invoice', inv, '4121')).credit;
      final disc = (await q.refLines('sales_invoice', inv, '4212')).debit;
      expect(gross - disc, closeTo(180, kEps), reason: 'صافي الإيراد = 200 − خصم 20 (4212 أو صافٍ)');
      expect((await q.reportTotals()).salesTotal, closeTo(180, kEps));
      await q.journalBalanced();
    });

    test('خارج الصلاحية: كاشير بلا pos_discount يُرفض خصمه بلا أثر', () async {
      final f = await _fresh();
      final q = f.q;
      expect(await q.can(f.cashier, PermissionCodes.posDiscount), isFalse);
      final before = await q.snapshot();
      expect(await _saleRejected(q.sellRaw(f.cashier, [q.line(f.cat.a, 1, 100, discountPercent: 30)])), isTrue,
          reason: 'خصم بلا صلاحية يجب أن يُرفض');
      await q.expectNoEffect(before, why: 'خصم بلا صلاحية');
    });
  });

  // ───────────────────────── PTY-003 ─────────────────────────
  group('[PTY-003] بيع آجل يتجاوز الحد من POS بدفع جزئي', () {
    test('الجزء الآجل فقط يُحتسب: ضمن الحد يمرّ، وفوقه يُرفض برسالة الحد بلا أثر', () async {
      final f = await _fresh();
      final q = f.q;
      final cust = await q.addCustomer('عميل حد', creditLimit: 1000);
      await q.grant(f.cashier, PermissionCodes.posPaymentCredit);
      // 1500 إجمالي، مدفوع 700 ⇒ آجل 800 ≤ 1000
      final inv1 = await q.sell(f.cashier, [q.line(f.cat.a, 15, 100)],
          method: 'credit', customerId: cust, paid: 700, cash: 700);
      expect(await q.customerBalance(cust), closeTo(800, kEps));
      expect(await q.safeBalance(), closeTo(700, kEps));
      expect((await q.refLines('sales_invoice', inv1, '4121')).credit, closeTo(1500, kEps));
      // آجل جديد 300 ⇒ 1100 > 1000 ⇒ رفض
      final before = await q.snapshot();
      final r = await q.sellRaw(f.cashier, [q.line(f.cat.a, 4, 100)],
          method: 'credit', customerId: cust, paid: 100, cash: 100);
      expect(r.isFailure, isTrue, reason: 'آجل 300 فوق الحد (800+300>1000)');
      expect(r.errorMessage, contains('الحد الائتماني'));
      await q.expectNoEffect(before, why: 'تجاوز الحد');
      await q.journalBalanced();
    });

    test('override_credit_limit يسمح ويُسجَّل credit_limit_override', () async {
      final f = await _fresh();
      final q = f.q;
      final cust = await q.addCustomer('عميل حد2', creditLimit: 500);
      await q.grant(f.cashier, PermissionCodes.posPaymentCredit);
      await q.grant(f.cashier, PermissionCodes.overrideCreditLimit);
      await q.sell(f.cashier, [q.line(f.cat.a, 8, 100)],
          method: 'credit', customerId: cust, paid: 0);
      expect(await q.customerBalance(cust), closeTo(800, kEps));
      expect(await q.auditLogHas('credit_limit_override'), isTrue);
      await q.journalBalanced();
    });

    test('سياسة warn: يُسمح ويُسجَّل credit_limit_warning', () async {
      final f = await _fresh();
      final q = f.q;
      await q.db.setSetting('credit_limit_policy', 'warn');
      final cust = await q.addCustomer('عميل حد3', creditLimit: 500);
      await q.grant(f.cashier, PermissionCodes.posPaymentCredit);
      await q.sell(f.cashier, [q.line(f.cat.a, 6, 100)],
          method: 'credit', customerId: cust, paid: 0);
      expect(await q.customerBalance(cust), closeTo(600, kEps));
      expect(await q.auditLogHas('credit_limit_warning'), isTrue);
    });
  });

  // ───────────────────────── PUR-004 / RPT-005 ─────────────────────────
  group('[PUR-004] شراء بضريبة مدخلات', () {
    test('1141 مدين بالضريبة و1136 بالصافي والمورد بالإجمالي وتقرير الضرائب يعكسها', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      final sup = await q.addSupplier('مورد ضريبي');
      final inv = await q.purchase(acct, sup, {f.cat.a: (qty: 10, cost: 60)}, taxRate: 14);
      expect((await q.refLines('purchase_invoice', inv, '1141')).debit, closeTo(84, kEps),
          reason: 'ضريبة المدخلات 14% × 600');
      expect((await q.refLines('purchase_invoice', inv, '1136')).debit, closeTo(600, kEps));
      expect(await q.supplierBalance(sup), closeTo(684, kEps));
      expect(await q.accountBalance('1141'), closeTo(84, kEps));
      expect(await q.stockOf(f.cat.a), closeTo(60, kEps));
      expect(await q.productCost(f.cat.a), closeTo(60, 0.01), reason: 'الضريبة لا تدخل التكلفة');
      final tax = await q.db.getTaxReport(_from, _to);
      expect(tax['purchaseTax'] as num, closeTo(84, kEps));
      expect(tax['purchaseTotalExclTax'] as num, closeTo(600, kEps));
      await q.journalBalanced();
    });
  });

  group('[RPT-005] تقرير الضرائب = حركة 2121 − 1141', () {
    test('بيع بضريبة + شراء بضريبة + مرتجع: netTax = −(رصيد 2121) − رصيد 1141', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      final sup = await q.addSupplier('مورد RPT5');
      final sale = await q.sell(f.cashier, [q.line(f.cat.a, 4, 100)], tax: true); // 56
      await q.purchase(acct, sup, {f.cat.b: (qty: 10, cost: 50)}, taxRate: 14); // 70
      expect(await q.returnInvoice(f.cashier, sale, {f.cat.a: 1}), isTrue); // -14
      final out = -(await q.accountBalance('2121'));
      final inp = await q.accountBalance('1141');
      expect(out, closeTo(42, kEps));
      expect(inp, closeTo(70, kEps));
      final tax = await q.db.getTaxReport(_from, _to);
      expect(tax['salesTax'] as num, closeTo(out, kEps));
      expect(tax['purchaseTax'] as num, closeTo(inp, kEps));
      expect(tax['netTax'] as num, closeTo(out - inp, kEps));
      expect(tax['netTax'] as num, closeTo(-28, kEps), reason: '42 − 70');
      await q.journalBalanced();
    });
  });

  // ───────────────────────── RPT-003 / INV-004 ─────────────────────────
  group('[RPT-003] تقرير المخزون (كمية وقيمة) = بطاقات الأصناف = 1136', () {
    test('بعد شراء وبيع ومرتجع: قيمة التقرير = Σ(رصيد×تكلفة) = رصيد 1136', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      final sup = await q.addSupplier('مورد RPT3');
      await q.purchase(acct, sup, {f.cat.a: (qty: 10, cost: 72)});
      final sale = await q.sell(f.cashier, [q.line(f.cat.a, 5, 100), q.line(f.cat.b, 3, 80)]);
      expect(await q.returnInvoice(f.cashier, sale, {f.cat.b: 1}), isTrue);
      final rep = await q.db.getInventoryReportAnalytics();
      final qa = await q.stockOf(f.cat.a), qb = await q.stockOf(f.cat.b);
      final expectedValue = qa * await q.productCost(f.cat.a) + qb * await q.productCost(f.cat.b);
      expect(rep.itemsCount, closeTo(qa + qb, kEps), reason: 'كمية التقرير = مجموع الأرصدة');
      expect(rep.totalCostValue, closeTo(expectedValue, 0.01));
      expect(rep.totalCostValue, closeTo(await q.accountBalance('1136'), 0.1),
          reason: 'قيمة تقرير المخزون = رصيد 1136 في الأستاذ');
      // بطاقة الصنف: آخر رصيد جارٍ = رصيد الصنف
      for (final p in [f.cat.a, f.cat.b]) {
        final card = await q.stockCard(p);
        expect(card.last.balance, closeTo(await q.stockOf(p), kEps), reason: 'بطاقة الصنف $p');
      }
    });
  });

  group('[INV-004] بطاقة الصنف بعد شراء/بيع/مرتجع/تحويل', () {
    test('كل الحركات بالترتيب والرصيد الجاري صحيح', () async {
      final f = await _fresh(stockA: 20);
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      final sup = await q.addSupplier('مورد INV4');
      final wh2 = await q.w.addWarehouse('مستودع ثانٍ');
      await q.purchase(acct, sup, {f.cat.a: (qty: 10, cost: 60)}); // 30
      final sale = await q.sell(f.cashier, [q.line(f.cat.a, 5, 100)]); // 25
      expect(await q.returnInvoice(f.cashier, sale, {f.cat.a: 2}), isTrue); // 27
      await q.transferLegacy(q.warehouseId, wh2, {f.cat.a: 4});
      final card = await q.stockCard(f.cat.a);
      // ignore: avoid_print
      print('[INV-004] card=${card.map((c) => '${c.type}:${c.qty}:${c.balance}').toList()}');
      expect(card.length, greaterThanOrEqualTo(5), reason: 'افتتاحي+شراء+بيع+مرتجع+تحويل');
      expect(card.first.qty.abs(), closeTo(20, kEps));
      expect(card.first.balance, closeTo(20, kEps));
      // الإجمالي الكلي للصنف لا يتغير بالتحويل الداخلي
      expect(await q.stockOf(f.cat.a), closeTo(27, kEps));
      expect(await q.stockOf(f.cat.a, warehouse: q.warehouseId), closeTo(23, kEps));
      expect(await q.stockOf(f.cat.a, warehouse: wh2), closeTo(4, kEps));
      final types = card.map((c) => c.type).toList();
      expect(types.indexWhere((t) => t.contains('purchase')), lessThan(types.indexWhere((t) => t.contains('sale'))),
          reason: 'ترتيب: الشراء قبل البيع');
    });
  });

  // ───────────────────────── INV-003 ─────────────────────────
  group('[INV-003] (ممنوع) سند إخراج أكبر من الرصيد', () {
    test('إخراج 100 من رصيد 50 يُرفض بلا أثر؛ وإخراج 5 ينقص المخزون والقيد', () async {
      final f = await _fresh();
      final q = f.q;
      final svc = q.w.container.read(inventoryServiceProvider);
      InventoryBondItemsCompanion item(double qty) =>
          InventoryBondItemsCompanion.insert(bondId: 0, productId: f.cat.a, quantity: qty);
      final before = await q.snapshot();
      final err = await _thrown(() =>
          svc.createIssueBond(items: [item(100)], warehouseId: q.warehouseId, userId: f.cashier.id));
      expect(err, isNotNull, reason: 'إخراج فوق الرصيد يجب أن يُرفض');
      await q.expectNoEffect(before, why: 'سند إخراج فوق الرصيد');

      final v0 = await q.accountBalance('1136');
      await svc.createIssueBond(items: [item(5)], warehouseId: q.warehouseId, userId: f.cashier.id);
      expect(await q.stockOf(f.cat.a), closeTo(45, kEps));
      expect(await q.accountBalance('1136'), closeTo(v0 - 5 * 60, 0.05), reason: 'قيمة المخزون تنقص بالتكلفة');
      await q.journalBalanced();
    });
  });

  // ───────────────────────── RET-004 ─────────────────────────
  group('[RET-004] (ممنوع) إرجاع أكثر من المتبقي بعد مرتجعات سابقة', () {
    test('السقف تراكمي: 3 ثم 3 من 5 يُرفض بلا أثر، ثم 2 تمرّ', () async {
      final f = await _fresh();
      final q = f.q;
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 5, 100)]);
      expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 3}), isTrue);
      expect(await q.stockOf(f.cat.a), closeTo(48, kEps));
      final before = await q.snapshot();
      final r = await _thrown(() async {
        final ok = await q.returnInvoice(f.cashier, inv, {f.cat.a: 3});
        if (!ok) throw StateError('rejected');
        return ok;
      });
      expect(r, isNotNull, reason: 'مرتجع 3 إضافية فوق المتبقي (2) يجب أن يُرفض');
      await q.expectNoEffect(before, why: 'تجاوز سقف المرتجع التراكمي');
      expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 2}), isTrue);
      expect(await q.stockOf(f.cat.a), closeTo(50, kEps));
      expect(await q.accountBalance('4211'), closeTo(500, kEps));
      await q.journalBalanced();
    });
  });

  // ───────────────────────── RET-006 ─────────────────────────
  group('[RET-006] مرتجع نقدي ثم ملخص المصروفات وإغلاق الوردية', () {
    test('يظهر تحت «مرتجعات» لا «مصروفات» والمصروف الحقيقي لا يتأثر', () async {
      final f = await _fresh();
      final q = f.q;
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 4, 100)]);
      final exp0 = await q.accountBalance('6');
      expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 1}), isTrue);
      final agg = await q.shiftTotals(f.shift, forUser: f.cashier);
      expect(agg.returnsCash, closeTo(100, kEps));
      expect(agg.expensesCash, closeTo(0, kEps), reason: 'المرتجع ليس مصروفاً');
      expect(await q.accountBalance('6'), closeTo(exp0, kEps), reason: 'مصروفات التشغيل (فئة 6) لم تتحرك');
      expect(agg.systemCash, closeTo(300, kEps), reason: '400 − 100');
      final s = await q.closeShift(f.shift, counted: 300);
      expect(s.variance, closeTo(0, kEps));
      // مصروف حقيقي لاحق (سند صرف) يظهر مصروفاً لا مرتجعاً
      await q.db.createPaymentVoucher(
          amount: 50, category: 'expense', safeId: q.cashSafeId, userId: f.cashier.id);
      expect(await q.accountBalance('6'), closeTo(exp0 + 50, kEps));
    });
  });

  // ───────────────────────── RET-011 ─────────────────────────
  group('[RET-011] استبدال بصنف أرخص (رد الفرق) ومع علامة «معيب»', () {
    test('أرخص: الفرق يُرد من الدرج والمخزون والقيود صحيحة', () async {
      final f = await _fresh();
      final q = f.q;
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 2, 100)]); // 200
      final cash0 = await q.safeBalance();
      final ex = await q.exchange(f.cashier, inv, back: {f.cat.a: 1}, out: [q.line(f.cat.b, 1, 80)]);
      expect(ex.saleInvoiceId, isPositive);
      expect(await q.safeBalance(), closeTo(cash0 - 20, kEps), reason: '100 مرتجع − 80 بيع = 20 تُرد');
      expect(await q.stockOf(f.cat.a), closeTo(49, kEps));
      expect(await q.stockOf(f.cat.b), closeTo(29, kEps));
      await q.journalBalanced();
    });

    test('معيب: لا يعود للمخزون القابل للبيع والفرق يُرد', () async {
      final f = await _fresh();
      final q = f.q;
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 2, 100)]);
      final cash0 = await q.safeBalance();
      await q.exchange(f.cashier, inv,
          back: {f.cat.a: 1}, out: [q.line(f.cat.b, 1, 80)], damagedProducts: {f.cat.a});
      expect(await q.stockOf(f.cat.a), closeTo(48, kEps), reason: 'المعيب لا يُضاف للقابل للبيع');
      expect(await q.stockOf(f.cat.b), closeTo(29, kEps));
      expect(await q.safeBalance(), closeTo(cash0 - 20, kEps));
      await q.journalBalanced();
    });
  });

  // ───────────────────────── TRS-004 ─────────────────────────
  group('[TRS-004] سند صرف لمورد/لمصروف', () {
    test('المورد: ينقص رصيده والخزنة ولا يظهر مصروفاً؛ المصروف: يظهر في المصروفات فقط', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      final sup = await q.addSupplier('مورد TRS4');
      await q.sell(f.cashier, [q.line(f.cat.a, 10, 100)]); // خزنة 1000
      await q.purchase(acct, sup, {f.cat.a: (qty: 5, cost: 60)}); // مورد 300
      final exp0 = await q.accountBalance('6');
      final cash0 = await q.safeBalance();
      await q.paymentToSupplier(acct, sup, 200);
      expect(await q.supplierBalance(sup), closeTo(100, kEps));
      expect(await q.safeBalance(), closeTo(cash0 - 200, kEps));
      expect(await q.accountBalance('6'), closeTo(exp0, kEps), reason: 'سداد مورد ليس مصروفاً');
      expect(await q.accountBalance('211'), closeTo(-100, kEps));
      await q.journalBalanced();

      await q.grant(acct, PermissionCodes.treasuryPaymentsCreate);
      await q.db.createPaymentVoucher(
          amount: 70, category: 'expense', safeId: q.cashSafeId, userId: acct.id);
      expect(await q.accountBalance('6'), closeTo(exp0 + 70, kEps), reason: 'مصروف حقيقي');
      expect(await q.safeBalance(), closeTo(cash0 - 270, kEps));
      expect(await q.supplierBalance(sup), closeTo(100, kEps), reason: 'لا يمسّ المورد');
      await q.journalBalanced();
    });

    test('(ممنوع) سند صرف بمبلغ صفر/سالب يُرفض بلا أثر', () async {
      final f = await _fresh();
      final q = f.q;
      final sup = await q.addSupplier('مورد TRS4b');
      final before = await q.snapshot();
      expect(await _thrown(() => q.paymentToSupplier(f.cashier, sup, 0)), isNotNull);
      expect(await _thrown(() => q.paymentToSupplier(f.cashier, sup, -5)), isNotNull);
      await q.expectNoEffect(before, why: 'سند صرف غير صالح');
    });
  });

  // ───────────────────────── RPT-004 ─────────────────────────
  group('[RPT-004] تقرير الورديات = ملخص الإغلاق', () {
    test('بعد بيع ومرتجع وإغلاق بعجز 20: expected/actual/variance متطابقة', () async {
      final f = await _fresh(opening: 100);
      final q = f.q;
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 5, 100)]);
      expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 1}), isTrue);
      final agg = await q.shiftTotals(f.shift, forUser: f.cashier);
      expect(agg.systemCash, closeTo(500 - 100 + 100, kEps), reason: 'افتتاحي 100 + 500 − 100');
      final s = await q.closeShift(f.shift, counted: agg.systemCash - 20);
      expect(s.variance, closeTo(-20, kEps));
      final rep = (await q.db.getShiftsReportPaginated(startDate: _from, endDate: _to))
          .singleWhere((x) => x.id == f.shift);
      expect(rep.status, 'closed');
      expect(rep.openingBalance, closeTo(100, kEps));
      expect(rep.expectedCash, closeTo(s.expectedCash!, kEps));
      expect(rep.actualCash, closeTo(s.actualCash!, kEps));
      expect(rep.variance, closeTo(-20, kEps));
      expect(await q.auditLogHas('shift_close') || await q.auditLogHas('close_shift'), isTrue,
          reason: 'الإغلاق مسجَّل في سجل النشاط');
      await q.journalBalanced();
    });
  });

  // ───────────────────────── RPT-001 ─────────────────────────
  group('[RPT-001] تقرير المبيعات اليومي بعد MST', () {
    test('إجمالي/مرتجعات/صافي = القيود (جزئي ومعيب وكلي)', () async {
      final f = await _fresh();
      final q = f.q;
      final inv1 = await q.sell(f.cashier, [q.line(f.cat.a, 4, 100)]);
      final inv2 = await q.sell(f.cashier, [q.line(f.cat.b, 3, 80)]);
      expect(await q.returnInvoice(f.cashier, inv1, {f.cat.a: 1}), isTrue);
      expect(await q.returnInvoice(f.cashier, inv2, {f.cat.b: 3}, full: true), isTrue);
      final r = await q.reportTotals();
      expect(r.returnsTotal, closeTo(100 + 240, kEps));
      expect(r.ledgerSalesReturns, closeTo(r.returnsTotal, kEps), reason: 'تقرير المرتجعات = 4211');
      expect(r.salesTotal - r.returnsTotal, closeTo(r.ledgerNetRevenue, kEps),
          reason: 'صافي = مبيعات − مرتجعات = إيراد الأستاذ');
      expect(r.grossProfit, closeTo(r.ledgerNetProfit, 0.05), reason: 'ربح التقرير = ربح الأستاذ');
      await q.journalBalanced();
    });
  });
}
