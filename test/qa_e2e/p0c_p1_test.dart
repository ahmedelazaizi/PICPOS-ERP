// P0-C — سيناريوهات P1 (مال/مخزون/حسابات/صلاحيات/ورديات/ائتمان/مرتجعات/مشتريات/
// تحويلات/ولاء/تصنيع) + سلاسل INT-006 · 007 · 013. الاسم = رقم السيناريو في
// .agents/qa/scenario_catalog.md. بالخدمات الحقيقية عبر QaWorld؛ SQL للتحقق فقط.
@Tags(['qa', 'p1'])
library;

import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';
import 'package:shelf/shelf.dart';

import 'qa_world.dart';

typedef _F = ({QaWorld q, QaCatalog cat, QaUser cashier, int shift});

Future<_F> _fresh({double stockA = 50, double stockB = 30}) async {
  final q = await QaWorld.create();
  await q.db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
  addTearDown(q.dispose);
  AuditLog.configure(ActivityLogger(q.db));
  final cat = await q.seedCatalog(stockA: stockA, stockB: stockB);
  final cashier = await q.user(QaRole.cashier);
  await q.grantReturns(cashier);
  await q.grant(cashier, PermissionCodes.posPaymentCredit);
  final shift = await q.openShift(cashier);
  return (q: q, cat: cat, cashier: cashier, shift: shift);
}

Future<Object?> _thrown(Future<Object?> Function() f) async {
  try {
    await f();
  } catch (e) {
    return e;
  }
  return null;
}

Future<void> _setClosed(QaWorld q, bool v) {
  final now = DateTime.now();
  return (q.db.update(q.db.accountingPeriods)
        ..where((p) => p.month.equals(now.month) & p.year.equals(now.year)))
      .write(AccountingPeriodsCompanion(isClosed: Value(v)));
}

Future<int> _count(QaWorld q, String sql) async =>
    ((await q.db.customSelect(sql).getSingle()).data.values.first as num).toInt();

Future<int> _loyaltyBalance(QaWorld q, int customer) async =>
    (await (q.db.select(q.db.customerLoyaltyPoints)..where((c) => c.customerId.equals(customer))).get())
        .fold<int>(0, (s, r) => s + r.currentBalance);

Future<int> _program(QaWorld q, {double rate = 0.1}) => q.db.into(q.db.loyaltyPrograms).insert(
    LoyaltyProgramsCompanion.insert(
        name: 'p1', pointsPerUnit: rate, redemptionRate: 0.05, isActive: const Value(true)));

void main() {
  // ───────────────────────── SAL-016 ─────────────────────────
  group('[SAL-016] ضغط «دفع» مرتين بسرعة (المسار الخادمي بالمفتاح نفسه)', () {
    test('إعادة الإرسال بنفس globalId/المفتاح ⇒ فاتورة واحدة ومخزون وخزنة مرة واحدة', () async {
      final f = await _fresh();
      final q = f.q;
      final body = jsonEncode({
        'invoiceNumber': 'QA-DBL-1',
        'globalId': 'qa-dbl-gid',
        'subtotal': 200,
        'discount': 0,
        'tax': 0,
        'total': 200,
        'paid': 200,
        'paymentMethod': 'cash',
        'warehouseId': f.cat.warehouseId,
        'userId': f.cashier.id,
        'items': [
          {'productId': f.cat.a, 'quantity': 2, 'unitPrice': 100, 'discount': 0, 'total': 200, 'costPrice': 60}
        ],
      });
      Future<Response> post() => ApiSalesHandler(q.db, {}).postSale(Request(
            'POST',
            Uri.parse('http://localhost/api/sales'),
            body: body,
            headers: {'content-type': 'application/json', 'X-Idempotency-Key': 'qa-dbl-key'},
            context: {ApiUserCtx.userIdKey: f.cashier.id},
          ));
      final r1 = await post();
      expect(r1.statusCode, 200, reason: await r1.readAsString());
      final after1 = await q.snapshot();
      final r2 = await post();
      expect(r2.statusCode, 200);
      await q.expectNoEffect(after1, why: 'ضغطة دفع ثانية');
      expect(await _count(q, 'select count(*) from sales_invoices'), 1);
      expect(await q.stockOf(f.cat.a), closeTo(48, kEps));
      expect(await q.safeBalance(), closeTo(200, kEps));
    });
  });

  // ───────────────────────── RET-014 ─────────────────────────
  group('[RET-014] (ممنوع) مرتجع في فترة مقفلة', () {
    test('يُرفض بلا أثر؛ وبعد إعادة الفتح ينجح', () async {
      final f = await _fresh();
      final q = f.q;
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 3, 100)]);
      await _setClosed(q, true);
      final before = await q.snapshot();
      Object? r;
      try {
        r = await q.returnInvoice(f.cashier, inv, {f.cat.a: 1});
      } catch (e) {
        r = e;
      }
      expect(r == false || r is Exception || r is Error, isTrue, reason: 'مرتجع في فترة مقفلة نُفِّذ: $r');
      await q.expectNoEffect(before, why: 'مرتجع في فترة مقفلة');
      await _setClosed(q, false);
      expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 1}), isTrue);
      expect(await q.stockOf(f.cat.a), closeTo(48, kEps));
      await q.journalBalanced();
    });
  });

  // ───────────────────────── RET-015 ─────────────────────────
  group('[RET-015] مرتجع لفاتورة بها ضريبة وخصم', () {
    test('الضريبة والخصم يُعكسان بالنسبة (1 من 2 بعد خصم 10% وضريبة 14%)', () async {
      final f = await _fresh();
      final q = f.q;
      await q.grant(f.cashier, PermissionCodes.posDiscount);
      // 2A @100 −10% = 180 ؛ ضريبة 14% = 25.2 ؛ الإجمالي 205.2
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 2, 100, discountPercent: 10)], tax: true);
      expect(await q.safeBalance(), closeTo(205.2, 0.02));
      expect((await q.refLines('sales_invoice', inv, '2121')).credit, closeTo(25.2, 0.02));
      expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 1}), isTrue);
      // المرتجع: 90 + ضريبة 12.6 = 102.6 يخرج من الدرج
      expect(await q.safeBalance(), closeTo(205.2 - 102.6, 0.02), reason: 'المرتجع يردّ الصافي + نسبة الضريبة');
      expect((await q.refLines('sales_return', inv, '2121')).debit, closeTo(12.6, 0.02), reason: 'نصف الضريبة يُعكس');
      expect(await q.accountBalance('2121'), closeTo(-12.6, 0.02), reason: 'ضريبة المخرجات المتبقية = 12.6');
      expect(await q.stockOf(f.cat.a), closeTo(49, kEps));
      await q.journalBalanced();
    });
  });

  // ───────────────────────── RET-017 ─────────────────────────
  group('[RET-017] مرتجع ونقاط الولاء', () {
    test('النقاط تُخصم بنسبة المرتجع والرصيد لا يهبط تحت الصفر', () async {
      final f = await _fresh();
      final q = f.q;
      await _program(q);
      final c = await q.addCustomer('عميل RET-017');
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 4, 100)], customerId: c);
      expect(await _loyaltyBalance(q, c), 40);
      expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 1}), isTrue);
      expect(await _loyaltyBalance(q, c), 30, reason: 'مرتجع 25% يخصم 10 نقاط');
      expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 3}, full: true), isTrue);
      expect(await _loyaltyBalance(q, c), 0);
    });
  });

  // ───────────────────────── PTY-007 ─────────────────────────
  group('[PTY-007] حد ائتمان = 0 يعني «بلا حد»', () {
    test('بيع آجل كبير لعميل حدّه 0 يمرّ (السلوك الموثَّق: الصفر = غير مفعّل)', () async {
      final f = await _fresh();
      final q = f.q;
      final c = await q.addCustomer('عميل بلا حد', creditLimit: 0);
      await q.sell(f.cashier, [q.line(f.cat.a, 30, 100)], method: 'credit', customerId: c, paid: 0);
      expect(await q.customerBalance(c), closeTo(3000, kEps));
      final limited = await q.addCustomer('عميل بحد', creditLimit: 100);
      final before = await q.snapshot();
      final r = await q.sellRaw(f.cashier, [q.line(f.cat.a, 2, 100)], method: 'credit', customerId: limited, paid: 0);
      expect(r.isFailure, isTrue, reason: 'الحد 100 يمنع آجل 200');
      await q.expectNoEffect(before);
    });
  });

  // ───────────────────────── PTY-010 / PRD-005 ─────────────────────────
  group('[PTY-010] (ممنوع) حذف عميل له حركات', () {
    test('يُرفض بلا أثر، ويُحذف (يُعطَّل) عميل بلا حركات', () async {
      final f = await _fresh();
      final q = f.q;
      final used = await q.addCustomer('عميل بحركات');
      await q.sell(f.cashier, [q.line(f.cat.a, 1, 100)], method: 'credit', customerId: used, paid: 0);
      final before = await q.snapshot();
      expect(await _thrown(() => q.db.deleteParty(used)), isNotNull);
      await q.expectNoEffect(before);
      final row = await (q.db.select(q.db.parties)..where((p) => p.id.equals(used))).getSingle();
      expect(row.isActive, isTrue, reason: 'بقي فعّالاً');
      final free = await q.addCustomer('عميل بلا حركات');
      await q.db.deleteParty(free);
      expect((await (q.db.select(q.db.parties)..where((p) => p.id.equals(free))).getSingle()).isActive, isFalse);
    });
  });

  group('[PRD-005] (ممنوع) حذف صنف له حركات', () {
    test('يُرفض ويبقى فعّالاً؛ وصنف بلا حركات يُحذف', () async {
      final f = await _fresh();
      final q = f.q;
      await q.sell(f.cashier, [q.line(f.cat.a, 1, 100)]);
      expect(await _thrown(() => q.db.deleteProduct(f.cat.a)), isNotNull);
      final p = (await q.db.getProductById(f.cat.a))!;
      expect(p.isActive, isTrue);
      expect(p.deletedAt, isNull);
      final free = await q.db.insertProduct(ProductsCompanion.insert(
          code: 'FREE', name: 'بلا حركات', salePrice: const Value(5), costPrice: const Value(1)));
      await q.db.deleteProduct(free);
      expect((await q.db.getProductById(free))?.deletedAt, isNotNull);
    });
  });

  // ───────────────────────── TRS-003 ─────────────────────────
  group('[TRS-003] (استثنائي) سند قبض أكبر من رصيد العميل', () {
    test('إما يُرفض بلا أثر أو يُسجَّل دفعة مقدمة — لا دفتر غير متوازن ولا خزنة ≠ أستاذ', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      final c = await q.addCustomer('عميل TRS-003');
      await q.sell(f.cashier, [q.line(f.cat.a, 2, 100)], method: 'credit', customerId: c, paid: 0);
      final before = await q.snapshot();
      final err = await _thrown(() => q.receiptFromCustomer(acct, c, 500));
      if (err != null) {
        await q.expectNoEffect(before, why: 'قبض فوق الرصيد رُفض');
        expect(await q.customerBalance(c), closeTo(200, kEps));
      } else {
        expect(await q.customerBalance(c), closeTo(-300, kEps), reason: 'الزائد دفعة مقدمة على العميل');
        expect(await q.safeBalance(), closeTo(500, kEps));
      }
      await q.journalBalanced();
      expect(await q.db.getPartyBalanceMismatches(), isEmpty);
    });
  });

  // ───────────────────────── PUR-006 ─────────────────────────
  group('[PUR-006] شراء آجل يتجاوز حد ائتمان المورد', () {
    test('يُرفض بلا أثر؛ وبـoverride_credit_limit يمرّ', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      final sup = await q.addSupplier('مورد بحد');
      await (q.db.update(q.db.parties)..where((p) => p.id.equals(sup)))
          .write(const PartiesCompanion(creditLimit: Value(500)));
      final before = await q.snapshot();
      expect(await _thrown(() => q.purchase(acct, sup, {f.cat.a: (qty: 10, cost: 60)})), isNotNull,
          reason: 'آجل 600 فوق حد 500');
      await q.expectNoEffect(before, why: 'شراء فوق حد المورد');
      await q.purchase(acct, sup, {f.cat.a: (qty: 5, cost: 60)}); // 300 ضمن الحد
      expect(await q.supplierBalance(sup), closeTo(300, kEps));
      await q.journalBalanced();
    });

    test('[PUR-006] [DEFECT-029] مستخدم يملك override_credit_limit يتجاوز حد المورد ويُسجَّل credit_limit_override',
        () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      await q.grant(acct, PermissionCodes.overrideCreditLimit);
      final sup = await q.addSupplier('مورد تجاوز');
      await (q.db.update(q.db.parties)..where((p) => p.id.equals(sup)))
          .write(const PartiesCompanion(creditLimit: Value(500)));
      await q.purchase(acct, sup, {f.cat.a: (qty: 10, cost: 60)}); // 600 > 500 بتجاوز مأذون
      expect(await q.supplierBalance(sup), closeTo(600, kEps));
      expect(await q.auditLogHas('credit_limit_override'), isTrue);
      await q.journalBalanced();
    });
  });

  // ───────────────────────── PRR-007 / PRR-008 ─────────────────────────
  group('[PRR-007] (استثنائي) مرتجع شراء لصنف نفد رصيده', () {
    test('سياسة المنع: المرتجع فوق المتاح يُرفض بلا أثر (لا رصيد سالب)', () async {
      final q = await QaWorld.create();
      await q.db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
      addTearDown(q.dispose);
      await q.db.setSetting('stock_shortage_policy', 'block');
      StockShortagePolicyService.resetCacheForTest();
      addTearDown(StockShortagePolicyService.resetCacheForTest);
      final cat = await q.seedCatalog(stockA: 1, stockB: 1);
      final cashier = await q.user(QaRole.cashier);
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      await q.openShift(cashier);
      final sup = await q.addSupplier('مورد PRR-007');
      final pinv = await q.purchase(acct, sup, {cat.a: (qty: 5, cost: 60)});
      await q.sell(cashier, [q.line(cat.a, 6, 100)]); // نفد الرصيد
      expect(await q.stockOf(cat.a), closeTo(0, kEps));
      final before = await q.snapshot();
      final err = await _thrown(() => q.purchaseReturn(pinv, {cat.a: 3}));
      expect(err, isNotNull, reason: 'مرتجع 3 من رصيد صفر تحت سياسة المنع');
      await q.expectNoEffect(before, why: 'مرتجع شراء بلا رصيد');
      expect(await q.stockOf(cat.a), greaterThanOrEqualTo(0));
    });
  });

  group('[PRR-008] مرتجع شراء بضريبة مدخلات', () {
    test('1141 يُعكس بالنسبة والمورد ينقص بالإجمالي شاملاً الضريبة', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      final sup = await q.addSupplier('مورد PRR-008');
      final pinv = await q.purchase(acct, sup, {f.cat.a: (qty: 10, cost: 60)}, taxRate: 14);
      expect(await q.supplierBalance(sup), closeTo(684, kEps), reason: '600 + 14% ضريبة مدخلات');
      expect(await q.accountBalance('1141'), closeTo(84, kEps));
      await q.purchaseReturn(pinv, {f.cat.a: 4});
      // 4×60 = 240 + ضريبة 33.6
      expect(await q.accountBalance('1141'), closeTo(84 - 33.6, 0.05), reason: 'ضريبة المدخلات تُعكس بنسبة الكمية');
      expect(await q.supplierBalance(sup), closeTo(684 - 273.6, 0.05), reason: 'الذمة تنقص بالإجمالي شاملاً الضريبة');
      await q.journalBalanced();
    });
  });

  // ───────────────────────── TRF-008 ─────────────────────────
  group('[TRF-008] إلغاء تحويل قبل/بعد الإرسال', () {
    test('قبل الإرسال: بلا أثر؛ بعد الإرسال: يُرفض (المخزون بالطريق) أو يعكس — والمجموع محفوظ', () async {
      final q = await QaWorld.create();
      await q.db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
      addTearDown(q.dispose);
      final keeper = await q.user(QaRole.warehouseKeeper);
      final sup = await q.user(QaRole.warehouseSupervisor);
      final setup = await q.stagedTransferSetup([keeper, sup]);
      final p = await q.db.insertProduct(ProductsCompanion.insert(
          code: 'TRF8', name: 'صنف تحويل', costPrice: const Value(10), trackInventory: const Value(true)));
      await q.db.adjustStock(productId: p, warehouseId: setup.w1, quantity: 20, type: 'purchase', unitCost: 10);
      // قبل الإرسال
      await q.deskRequest(keeper, 'trf8-before-dispatch', from: setup.w1, to: setup.w2, product: p, qty: 5);
      await q.deskAct(sup, 'trf8-before-dispatch', 'approve');
      final before = await q.snapshot();
      expect((await q.deskAct(keeper, 'trf8-before-dispatch', 'cancel'))['state'], 'cancelled');
      await q.expectNoEffect(before, why: 'إلغاء قبل الإرسال');
      expect(await q.accountBalance('1138'), closeTo(0, kEps));
      // بعد الإرسال
      await q.deskRequest(keeper, 'trf8-after-dispatch', from: setup.w1, to: setup.w2, product: p, qty: 8);
      await q.deskAct(sup, 'trf8-after-dispatch', 'approve');
      await q.deskAct(keeper, 'trf8-after-dispatch', 'dispatch');
      expect(await q.stockOf(p, warehouse: setup.w1), closeTo(12, kEps));
      expect(await q.accountBalance('1138'), closeTo(80, kEps));
      final err = await _thrown(() => q.deskAct(keeper, 'trf8-after-dispatch', 'cancel'));
      final w1 = await q.stockOf(p, warehouse: setup.w1);
      final git = await q.accountBalance('1138');
      if (err != null) {
        expect(w1, closeTo(12, kEps), reason: 'رُفض الإلغاء فالمخزون بالطريق كما هو');
        expect(git, closeTo(80, kEps));
      } else {
        expect(w1, closeTo(20, kEps), reason: 'الإلغاء بعد الإرسال يعيد المخزون للمصدر');
        expect(git, closeTo(0, kEps));
      }
      expect(await q.stockOf(p), closeTo(20 - (err != null ? 8 : 0), kEps), reason: 'لا فقد ولا ازدواج');
      await q.journalBalanced();
    });
  });

  // ───────────────────────── MFG ─────────────────────────
  group('[MFG-004] (استثنائي) بدء أمر بخامات غير كافية', () {
    test('يُرفض بلا أثر؛ حالة الأمر مسودة', () async {
      final m = await _mfgWorld();
      final o = await m.order(10 * 10); // يحتاج 200 R والرصيد 100
      final before = await m.q.snapshot();
      expect(await _thrown(() => m.q.db.startProduction(o)), isNotNull);
      await m.q.expectNoEffect(before, why: 'بدء بخامات غير كافية');
      expect(await m.status(o), 'draft');
    });
  });

  group('[MFG-007] (ممنوع) تعديل أمر غير مسودة', () {
    test('بعد البدء ترفض updateManufacturingOrder ويبقى الأمر كما هو', () async {
      final m = await _mfgWorld();
      final o = await m.order(5);
      await m.q.db.startProduction(o);
      final err = await _thrown(() => m.q.db.updateManufacturingOrder(orderId: o, orderedQty: 99));
      expect(err, isNotNull);
      final row = await (m.q.db.select(m.q.db.manufacturingOrders)..where((x) => x.id.equals(o))).getSingle();
      expect(row.orderedQty, closeTo(5, kEps));
      expect(row.status, 'in_progress');
    });
  });

  group('[MFG-005] [INT-006] تصنيع بتكلفة إضافية ← بيع المنتج التام ← إلغاء أمر آخر قيد التنفيذ', () {
    test('خامات −20/ −10 ؛ P +10 بتكلفة (خامات+إضافي)/10 ؛ بيع P بالتكلفة المتوسطة؛ إلغاء in_progress يعكس', () async {
      final m = await _mfgWorld();
      final q = m.q;
      final v0 = await m.inventoryLedger();
      final o = await m.order(10);
      await q.db.addMfgOrderCost(orderId: o, costType: 'labor', description: 'عمالة', amount: 50);
      await q.db.startProduction(o);
      expect(await q.stockOf(m.raw), closeTo(80, kEps), reason: '10 وحدات × 2 R');
      expect(await m.status(o), 'in_progress');
      await q.db.completeProduction(o, actualProducedQty: 10);
      expect(await q.stockOf(m.fin), closeTo(10, kEps));
      // خامات 20×10 = 200 + عمالة 50 = 250 ⇒ 25/وحدة
      expect(await q.productCost(m.fin), closeTo(25, 0.01), reason: '(خامات 200 + إضافي 50)/10');
      expect(await q.accountBalance('1133'), closeTo(0, 0.01), reason: 'تحت التشغيل يُصفَّر');
      expect(await m.inventoryLedger(), closeTo(v0 - 200 + 250, 0.05), reason: 'قيمة المخزون: −خامات +تام');
      await q.journalBalanced();

      // بيع 4 من P: تكلفة البيع = 4×25
      final cashier = await q.user(QaRole.cashier);
      await q.openShift(cashier);
      final cogs0 = await q.accountBalance('5211');
      await q.sell(cashier, [q.line(m.fin, 4, 90)]);
      expect(await q.accountBalance('5211') - cogs0, closeTo(100, 0.05), reason: 'COGS = 4 × تكلفة P المتوسطة');
      expect(await q.stockOf(m.fin), closeTo(6, kEps));

      // أمر آخر ← بدء ← إلغاء/عكس
      final o2 = await m.order(5);
      final rawBefore = await q.stockOf(m.raw);
      await q.db.startProduction(o2);
      expect(await q.stockOf(m.raw), closeTo(rawBefore - 10, kEps));
      await q.db.reverseManufacturingOrder(o2);
      expect(await m.status(o2), 'cancelled');
      expect(await q.stockOf(m.raw), closeTo(rawBefore, kEps), reason: 'العكس يعيد الخامات');
      expect(await q.accountBalance('1133'), closeTo(0, 0.01));
      expect(await q.stockOf(m.fin), closeTo(6, kEps), reason: 'التام لم يتأثر');
      await q.journalBalanced();
    });
  });

  // ───────────────────────── INT-007 ─────────────────────────
  group('[INT-007] ولاء: بيع 460 ← مرتجع 100 ← إلغاء فاتورة أخرى', () {
    test('منح 46؛ مرتجع 100 يخصم 10؛ إلغاء فاتورة يعكس نقاطها (خطوة الاستبدال في POS غير مفعّلة بقرار المالك)', () async {
      final f = await _fresh();
      final q = f.q;
      await _program(q);
      final admin = await q.user(QaRole.admin);
      await q.grant(admin, PermissionCodes.voidPaidInvoice);
      final c = await q.addCustomer('عميل INT-007');
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 3, 100), q.line(f.cat.b, 2, 80)], customerId: c); // 460
      expect(await _loyaltyBalance(q, c), 46);
      expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 1}), isTrue); // 100
      expect(await _loyaltyBalance(q, c), 36, reason: 'مرتجع 100 من 460 يخصم 10 نقاط');
      final inv2 = await q.sell(f.cashier, [q.line(f.cat.a, 2, 100)], customerId: c); // +20
      expect(await _loyaltyBalance(q, c), 56);
      await q.db.voidSalesInvoice(inv2, deletedBy: admin.id);
      expect(await _loyaltyBalance(q, c), 36, reason: 'الإلغاء يعكس نقاط الفاتورة');
      final earned = await q.db.customSelect(
          "select coalesce(sum(points),0) n from loyalty_transactions where customer_id = $c").getSingle();
      expect(earned.data['n'], 36, reason: 'Σ الحركات = الرصيد');
      await q.journalBalanced();
    });
  });

  // ───────────────────────── INT-013 ─────────────────────────
  group('[INT-013] صلاحيات عبر الأقسام: سحب sales_return_create/pos_return', () {
    test('الكود مسحوب من الدور ⇒ خدمة المرتجع ترفض وAPI المرتجع 403، بلا أثر', () async {
      final f = await _fresh();
      final q = f.q;
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 2, 100)]);
      await q.revoke(f.cashier, PermissionCodes.posReturn);
      await q.revoke(f.cashier, PermissionCodes.posExchange);
      await q.revoke(f.cashier, PermissionCodes.salesReturnCreate);
      expect(await q.can(f.cashier, PermissionCodes.salesReturnCreate), isFalse);
      final before = await q.snapshot();
      Object? r;
      try {
        r = await q.returnInvoice(f.cashier, inv, {f.cat.a: 1});
      } catch (e) {
        r = e;
      }
      expect(r == false || r is Exception || r is Error, isTrue, reason: 'الخدمة نفّذت مرتجعاً بلا صلاحية: $r');
      final api = await ApiSalesHandler(q.db, {}).postSalesReturn(Request(
        'POST',
        Uri.parse('http://localhost/api/sales/return'),
        body: jsonEncode({'invoiceId': inv, 'items': []}),
        headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: f.cashier.id},
      ));
      expect(api.statusCode, 403, reason: await api.readAsString());
      await q.expectNoEffect(before, why: 'مرتجع بلا صلاحية');
      await q.grant(f.cashier, PermissionCodes.posReturn);
      await q.grant(f.cashier, PermissionCodes.salesReturnCreate);
      expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 1}), isTrue);
    });
  });
}

// ───────────────────────── عالم التصنيع ─────────────────────────
class _Mfg {
  _Mfg(this.q, this.raw, this.fin, this.bomId);
  final QaWorld q;
  final int raw, fin, bomId;

  Future<int> order(double qty) => q.db.createManufacturingOrder(
      bomId: bomId, orderedQty: qty, warehouseId: q.warehouseId, startDate: DateTime.now());

  Future<String> status(int id) async =>
      (await (q.db.select(q.db.manufacturingOrders)..where((o) => o.id.equals(id))).getSingle()).status;

  Future<double> inventoryLedger() async => ((await q.db.customSelect(
              "select coalesce(sum(l.debit - l.credit),0) n from journal_entry_lines l "
              "join journal_entries e on e.id = l.entry_id join accounts a on a.id = l.account_id "
              "where e.is_deleted = 0 and a.code like '113%'")
          .getSingle())
      .data['n'] as num)
      .toDouble();
}

Future<_Mfg> _mfgWorld() async {
  final q = await QaWorld.create();
  await q.db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
  addTearDown(q.dispose);
  final raw = await q.db.insertProduct(ProductsCompanion.insert(
      code: 'R', name: 'خامة', costPrice: const Value(10), trackInventory: const Value(true)));
  final fin = await q.db.insertProduct(ProductsCompanion.insert(
      code: 'P',
      name: 'تام',
      barcode: const Value('QA-P'),
      salePrice: const Value(90),
      costPrice: const Value(0),
      trackInventory: const Value(true)));
  final user = await q.user(QaRole.admin);
  await q.w.container.read(inventoryServiceProvider).createOpeningBalanceBond(
    warehouseId: q.warehouseId,
    userId: user.id,
    items: [InventoryBondItemsCompanion.insert(bondId: 0, productId: raw, quantity: 100, unitCost: const Value(10))],
  );
  final bom = await q.db.createBOM(
    finishedProductId: fin,
    bomCode: 'P1-BOM',
    expectedQuantity: 1,
    overheadPercent: 0,
    profitPercent: 0,
    components: [
      {'rawMaterialId': raw, 'quantity': 2.0, 'quantityInBase': 1.0, 'unit': 'قطعة'},
    ],
  );
  return _Mfg(q, raw, fin, bom);
}
