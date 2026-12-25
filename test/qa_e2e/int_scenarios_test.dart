// INT-001…015 — سيناريوهات التكامل عبر الأقسام (الكتالوج §التكامل).
// المنفَّذ هنا: INT-001 · 002 · 003 · 004 · 008 · 010. بقية المعرّفات (005/006/
// 007/009/011/012/013/014/015) إمّا مغطّاة بملفات قائمة (مذكورة في README) أو
// تحتاج حزمة عمل مستقلة — انظر test/qa_e2e/README.md.
@Tags(['qa', 'p0'])
library;

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_http.dart';

import 'qa_world.dart';

Future<WhError> _refused(Future<Object?> f) async {
  try {
    await f;
  } on WhError catch (e) {
    return e;
  }
  fail('expected a WhError');
}

DateTime get _from => DateTime.now().subtract(const Duration(days: 1));
DateTime get _to => DateTime.now().add(const Duration(days: 1));

void main() {
  // ───────────────────────── INT-001 ─────────────────────────
  group('[INT-001] بيع ← مرتجع ← استبدال ← إغلاق ← تقارير ← مطابقة (ضريبة 14%)', () {
    test('ضريبة المرتجع تُعكس من 2121 وتقرير الضرائب = رصيد 2121 والوردية متطابقة', () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final cat = await q.seedCatalog();
      final cashier = await q.user(QaRole.cashier);
      final shift = await q.openShift(cashier, opening: 100);
      await q.grantReturns(cashier);

      // بيع 4A بضريبة 14%: 400 + 56 = 456
      final inv = await q.sell(cashier, [q.line(cat.a, 4, 100)], tax: true);
      expect((await q.refLines('sales_invoice', inv, '2121')).credit, closeTo(56, kEps));
      expect((await q.refLines('sales_invoice', inv, '111')).debit, closeTo(456, kEps));
      expect(await q.accountBalance('2121'), closeTo(-56, kEps));
      await q.journalBalanced();

      // مرتجع جزئي 1A: يعكس ضريبة 14 من 2121 ويُرجع 114 نقداً
      final cash0 = await q.safeBalance();
      expect(await q.returnInvoice(cashier, inv, {cat.a: 1}), isTrue);
      expect(await q.accountBalance('2121'), closeTo(-42, kEps), reason: 'الضريبة المحصّلة تنخفض 14');
      expect(await q.accountBalance('4211'), closeTo(100, kEps));
      expect(await q.safeBalance(), closeTo(cash0 - 114, kEps), reason: 'يُردّ الصنف مع ضريبته');
      await q.journalBalanced();

      // استبدال 1A بـ1B (80 + 11.2): مرتجع 114 وبيع 91.2
      final ex = await q.exchange(cashier, inv,
          back: {cat.a: 1}, out: [q.line(cat.b, 1, 80)], tax: true);
      expect(ex.saleInvoiceId, isPositive);
      expect(await q.accountBalance('2121'), closeTo(-(56 - 14 - 14 + 11.2), kEps),
          reason: 'ضريبة = 56 − 14 (مرتجع) − 14 (مرتجع الاستبدال) + 11.2 (بيع الاستبدال)');
      await q.journalBalanced();

      // تقرير الضرائب = رصيد 2121 في الأستاذ
      final tax = await q.db.getTaxReport(_from, _to);
      expect(tax['salesTax'] as num, closeTo(-(await q.accountBalance('2121')), kEps),
          reason: 'تقرير الضرائب ≠ رصيد 2121');
      expect(tax['netTax'] as num, closeTo(39.2, kEps));

      // إغلاق الوردية بالعدّ = المتوقع؛ الملخص = تقرير الورديات
      final agg = await q.shiftTotals(shift, forUser: cashier);
      final s = await q.closeShift(shift, counted: agg.systemCash);
      expect(s.variance, closeTo(0, kEps));
      expect(s.expectedCash, closeTo(agg.systemCash, kEps));
      final rep = (await q.db.getShiftsReportPaginated(startDate: _from, endDate: _to))
          .singleWhere((x) => x.id == shift);
      expect(rep.expectedCash, closeTo(s.expectedCash!, kEps));
      // خزائن نقدية = 111 في الأستاذ بعد الإغلاق
      final cashSafes = (await q.db
              .customSelect("select coalesce(sum(balance),0) s from safes where safe_type = 'cash'")
              .getSingle())
          .data['s'] as num;
      expect(cashSafes.toDouble(), closeTo(await q.accountBalance('111'), kEps));
      await q.journalBalanced();
    });
  });

  // ───────────────────────── INT-002 ─────────────────────────
  group('[INT-002] شراء آجل ← تكلفة متوسطة ← بيع ← هامش', () {
    test('WAC=(48×60+10×72)/58=62.07؛ تكلفة البيع 5×62.07؛ الربح = الأستاذ؛ بطاقة الصنف', () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final cat = await q.seedCatalog(stockA: 48);
      final accountant = await q.user(QaRole.accountant);
      final cashier = await q.user(QaRole.cashier);
      final supplier = await q.addSupplier('مورد INT-002');
      await q.openShift(cashier);

      await q.grant(accountant, PermissionCodes.purchasesCostEdit);
      final pinv = await q.purchase(accountant, supplier, {cat.a: (qty: 10, cost: 72)});
      const wac = (48 * 60 + 10 * 72) / 58;
      expect(await q.productCost(cat.a), closeTo(wac, 0.01));
      expect(await q.stockOf(cat.a), closeTo(58, kEps));
      expect(await q.supplierBalance(supplier), closeTo(720, kEps));
      expect((await q.refLines('purchase_invoice', pinv, '1136')).debit, closeTo(720, kEps));
      final card = await q.stockCard(cat.a);
      expect(card.last.type, anyOf('purchase', 'in'));
      expect(card.last.cost, closeTo(72, 0.01), reason: 'حركة الشراء بتكلفة الشراء الفعلية');

      await q.sell(cashier, [q.line(cat.a, 5, 100)]);
      final cogs = await q.accountBalance('5211');
      expect(cogs, closeTo(5 * wac, 0.05), reason: 'تكلفة البيع بالمتوسط الجديد');
      final r = await q.reportTotals();
      expect(r.salesTotal, closeTo(500, kEps));
      expect(r.cogs, closeTo(cogs, 0.05), reason: 'تقرير المبيعات: تكلفة = الأستاذ');
      expect(r.grossProfit, closeTo(500 - cogs, 0.05));
      expect(r.ledgerNetProfit, closeTo(r.grossProfit, 0.05), reason: 'ربح التقرير = ربح الأستاذ');
      expect(await q.accountBalance('1136'), closeTo(48 * 60 + 30 * 50 + 720 - cogs, 0.05));
      await q.journalBalanced();
    });
  });

  // ───────────────────────── INT-003 ─────────────────────────
  group('[INT-003] تحويل مرحلي: طلب ← اعتماد ← إرسال ← استلام ← إغلاق', () {
    test('قبل الإرسال لا أثر؛ الإرسال 1138؛ الاستلام يعكسها؛ بلا صلاحية اعتماد يُرفض', () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final keeper = await q.user(QaRole.warehouseKeeper);
      final sup = await q.user(QaRole.warehouseSupervisor);
      final sup2 = await q.user(QaRole.warehouseSupervisor);
      final setup = await q.stagedTransferSetup([keeper, sup, sup2]);
      final p = await q.db.insertProduct(ProductsCompanion.insert(
          code: 'TRF-1', name: 'صنف تحويل', costPrice: const Value(10), trackInventory: const Value(true)));
      await q.db.adjustStock(productId: p, warehouseId: setup.w1, quantity: 10, type: 'purchase', unitCost: 10);
      const gid = 'int-003-doc';

      expect((await q.deskRequest(keeper, gid, from: setup.w1, to: setup.w2, product: p, qty: 10))['state'],
          'requested');
      expect(await q.stockOf(p, warehouse: setup.w1), 10, reason: 'الطلب لا يحرّك شيئاً');
      expect(await q.accountBalance('1138'), closeTo(0, kEps));

      // مخزني بلا stock_adjust_approve لا يعتمد
      expect((await _refused(q.deskAct(keeper, gid, 'approve'))).code, 'permission_denied');
      expect((await q.deskAct(sup, gid, 'approve'))['state'], 'approved');
      expect(await q.stockOf(p, warehouse: setup.w1), 10, reason: 'الاعتماد لا يحرّك شيئاً');

      expect((await q.deskAct(keeper, gid, 'dispatch'))['state'], 'in_transit');
      expect(await q.stockOf(p, warehouse: setup.w1), 0);
      expect(await q.stockOf(p, warehouse: setup.w2), 0, reason: 'بالطريق: لا في المصدر ولا في الوجهة');
      expect(await q.accountBalance('1138'), closeTo(100, kEps), reason: 'مدين بضاعة بالطريق');

      // استلام ناقص: 8 سليم + 1 تالف ← 1 ناقص
      final rec = await q.deskAct(sup2, gid, 'receive', body: q.deskReceiveBody(gid, 8, damaged: 1));
      // ignore: avoid_print
      print('[INT-003] after partial receive: state=${rec['state']} w2=${await q.stockOf(p, warehouse: setup.w2)} '
          'git=${await q.accountBalance('1138')} shortage6216=${await q.accountBalance('6216')}');
      expect(rec['state'], 'received_short');
      expect(await q.stockOf(p, warehouse: setup.w2), closeTo(9, kEps),
          reason: '8 سليم + 1 تالف في الوجهة حتى يُعتمد سند التالف (wh_transfer_damaged_receive_test)');
      expect(await q.accountBalance('1138'), closeTo(10, kEps),
          reason: 'الوحدة الناقصة (1×10) تبقى بالطريق حتى التسوية');      await q.journalBalanced();
    });

    test('استلام كامل: الوجهة +10 و1138 تعود صفراً ثم إغلاق، والحركات مرتبطة بالمستند', () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final keeper = await q.user(QaRole.warehouseKeeper);
      final sup = await q.user(QaRole.warehouseSupervisor);
      final sup2 = await q.user(QaRole.warehouseSupervisor);
      final setup = await q.stagedTransferSetup([keeper, sup, sup2]);
      final p = await q.db.insertProduct(ProductsCompanion.insert(
          code: 'TRF-2', name: 'صنف تحويل 2', costPrice: const Value(10), trackInventory: const Value(true)));
      await q.db.adjustStock(productId: p, warehouseId: setup.w1, quantity: 10, type: 'purchase', unitCost: 10);
      const gid = 'int-003-full';
      await q.deskRequest(keeper, gid, from: setup.w1, to: setup.w2, product: p, qty: 10);
      await q.deskAct(sup, gid, 'approve');
      await q.deskAct(keeper, gid, 'dispatch');
      expect((await q.deskAct(sup2, gid, 'receive', body: q.deskReceiveBody(gid, 10)))['state'], 'received');
      expect(await q.stockOf(p, warehouse: setup.w2), closeTo(10, kEps));
      expect(await q.accountBalance('1138'), closeTo(0, kEps));
      expect((await q.deskAct(keeper, gid, 'close'))['state'], 'closed');
      expect(await q.auditLogHas('wh_transfer:receive'), isTrue);
      await q.journalBalanced();
    });
  });

  // ───────────────────────── INT-004 ─────────────────────────
  group('[INT-004] سلسلة حد الائتمان', () {
    test('آجل 800 ← 300 يُرفض ← قبض 200 ← 300 يُقبل ← مرتجع 100 ← حدّي 1000 ← +1 يُرفض ← تجاوز المدير',
        () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final cat = await q.seedCatalog();
      final cashier = await q.user(QaRole.cashier);
      await q.grantReturns(cashier);
      await q.grant(cashier, PermissionCodes.posPaymentCredit);
      final accountant = await q.user(QaRole.accountant);
      final manager = await q.user(QaRole.branchManager);
      await q.openShift(cashier);
      final c = await q.addCustomer('ع-حد', creditLimit: 1000);

      final inv800 = await q.sell(cashier, [q.line(cat.a, 8, 100)], method: 'credit', customerId: c);
      expect(await q.customerBalance(c), closeTo(800, kEps));

      var before = await q.snapshot();
      final r1 = await q.sellRaw(cashier, [q.line(cat.a, 3, 100)], method: 'credit', customerId: c);
      expect(r1.isFailure, isTrue, reason: '800 + 300 = 1100 > 1000');
      expect(r1.errorMessage, contains('الحد الائتماني'));
      await q.expectNoEffect(before, why: 'رفض تجاوز الحد');

      await q.receiptFromCustomer(accountant, c, 200);
      expect(await q.customerBalance(c), closeTo(600, kEps));
      await q.sell(cashier, [q.line(cat.a, 3, 100)], method: 'credit', customerId: c);
      expect(await q.customerBalance(c), closeTo(900, kEps));

      expect(await q.returnInvoice(cashier, inv800, {cat.a: 1}), isTrue);
      expect(await q.customerBalance(c), closeTo(800, kEps), reason: 'المرتجع لا يرفع التعرّض');

      await q.sell(cashier, [q.line(cat.a, 2, 100)], method: 'credit', customerId: c);
      expect(await q.customerBalance(c), closeTo(1000, kEps), reason: 'الحدّي مقبول');

      before = await q.snapshot();
      final r2 = await q.sellRaw(cashier, [q.line(cat.b, 1, 80)], method: 'credit', customerId: c);
      expect(r2.isFailure, isTrue, reason: '1000 + 80 > 1000');
      await q.expectNoEffect(before, why: 'رفض ما بعد الحدّي');

      // مدير بـoverride_credit_limit يتجاوز ويُسجَّل
      await q.grant(manager, PermissionCodes.overrideCreditLimit);
      final r3 = await q.sellRaw(manager, [q.line(cat.b, 1, 80)], method: 'credit', customerId: c);
      expect(r3.isSuccess, isTrue, reason: r3.errorMessage);
      expect(await q.customerBalance(c), closeTo(1080, kEps));
      expect(await q.auditLogHas('credit_limit_override', userId: manager.id), isTrue,
          reason: 'التجاوز يجب أن يُسجَّل CREDIT-OVERRIDE');
      await q.journalBalanced();
    });
  });

  // ───────────────────────── INT-008 ─────────────────────────
  group('[INT-008] إقفال فترة: كل المحاولات داخل الفترة المقفلة تُرفض بلا أثر', () {
    test('بيع/إلغاء/شراء/مرتجع/سند في شهر مقفل ← رفض؛ بعد إعادة الفتح يعمل البيع', () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final cat = await q.seedCatalog();
      final cashier = await q.user(QaRole.cashier);
      final accountant = await q.user(QaRole.accountant);
      final supplier = await q.addSupplier('مورد INT-008');
      await q.openShift(cashier);
      final inv = await q.sell(cashier, [q.line(cat.a, 2, 100)]);
      final pinv = await q.purchase(accountant, supplier, {cat.b: (qty: 5, cost: 50)});
      final now = DateTime.now();
      Future<void> setClosed(bool v) => (q.db.update(q.db.accountingPeriods)
            ..where((p) => p.month.equals(now.month) & p.year.equals(now.year)))
          .write(AccountingPeriodsCompanion(isClosed: Value(v)));
      await setClosed(true);

      final before = await q.snapshot();
      final sale = await q.sellRaw(cashier, [q.line(cat.a, 1, 100)]);
      expect(sale.isFailure, isTrue, reason: 'بيع داخل فترة مقفلة');
      expect(sale.errorMessage, contains('مغلقة'));
      await q.expectNoEffect(before, why: 'بيع في فترة مقفلة');

      await q.grant(cashier, PermissionCodes.voidPaidInvoice);
      await expectLater(q.db.voidSalesInvoice(inv, deletedBy: cashier.id), throwsA(anything));
      await q.expectNoEffect(before, why: 'إلغاء في فترة مقفلة');

      await expectLater(q.purchase(accountant, supplier, {cat.b: (qty: 1, cost: 50)}), throwsA(anything));
      await expectLater(q.purchaseReturn(pinv, {cat.b: 1}), throwsA(anything));
      await q.expectNoEffect(before, why: 'شراء/مرتجع شراء في فترة مقفلة');

      final dynamic ret = await _attempt(() => q.returnInvoice(cashier, inv, {cat.a: 1}));
      // ignore: avoid_print
      print('[INT-008] sales return in closed period -> $ret');
      expect(ret == false || ret is Exception || ret is Error, isTrue,
          reason: 'مرتجع مبيعات داخل فترة مقفلة نُفِّذ: $ret');
      await q.expectNoEffect(before, why: 'مرتجع مبيعات في فترة مقفلة');

      await setClosed(false);
      final ok = await q.sellRaw(cashier, [q.line(cat.a, 1, 100)]);
      expect(ok.isSuccess, isTrue, reason: ok.errorMessage);
      await q.journalBalanced();
    });
  });

  // ───────────────────────── INT-010 ─────────────────────────
  group('[INT-010] شراء ← مرتجع مشتريات نقدي ← إلغاء المرتجع', () {
    test('المخزون/المورد/الخزنة/القيود تعود كما كانت؛ الإلغاء الثاني مرفوض؛ يُسجَّل', () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final cat = await q.seedCatalog();
      final accountant = await q.user(QaRole.accountant);
      final cashier = await q.user(QaRole.cashier);
      final supplier = await q.addSupplier('مورد INT-010');
      await q.openShift(cashier);
      await q.sell(cashier, [q.line(cat.a, 10, 100)]); // تمويل الخزنة 1000
      await q.grant(accountant, PermissionCodes.purchasesCostEdit);
      // إلغاء مرتجع الشراء يتطلب purchases_return_delete (حارس الخدمة/الخادم).
      await q.grant(accountant, PermissionCodes.purchasesReturnDelete);
      final pinv = await q.purchase(accountant, supplier, {cat.a: (qty: 10, cost: 60)}, paid: 600);
      expect(await q.stockOf(cat.a), closeTo(50, kEps));
      final safe0 = await q.safeBalance();
      final stock0 = await q.stockOf(cat.a);
      final sup0 = await q.supplierBalance(supplier);

      final total = await q.purchaseReturn(pinv, {cat.a: 4});
      expect(total, closeTo(240, kEps));
      expect(await q.stockOf(cat.a), closeTo(stock0 - 4, kEps));
      await q.journalBalanced();

      await q.cancelPurchaseReturn(pinv, accountant, reason: 'خطأ إدخال');
      expect(await q.stockOf(cat.a), closeTo(stock0, kEps), reason: 'المخزون يعود');
      expect(await q.supplierBalance(supplier), closeTo(sup0, kEps), reason: 'المورد يعود');
      expect(await q.safeBalance(), closeTo(safe0, kEps), reason: 'الخزنة تعود');
      expect(await q.auditLogHas('cancel_purchase_return', userId: accountant.id), isTrue);
      await expectLater(q.cancelPurchaseReturn(pinv, accountant), throwsA(anything),
          reason: 'الإلغاء الثاني مرفوض');
      await q.journalBalanced();
    });
  });
}

Future<Object?> _attempt(Future<Object?> Function() f) async {
  try {
    return await f();
  } on Object catch (e) {
    return e;
  }
}


