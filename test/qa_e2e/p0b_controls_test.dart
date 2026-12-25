// P0-B — الضوابط: صلاحيات/قيود يدوية/ورديات/تحويلات/مرتجع شراء/أسعار/أطراف.
// الاسم = رقم السيناريو في .agents/qa/scenario_catalog.md.
@Tags(['qa', 'p0'])
library;

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/daos/customer_picker_dao.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_http.dart';
import 'package:picpos_erp/services/api/party_phone_dedupe.dart';

import 'qa_world.dart';

Future<Object?> _thrown(Future<Object?> Function() f) async {
  try {
    await f();
  } catch (e) {
    return e;
  }
  return null;
}

Future<WhError> _refused(Future<Object?> f) async {
  try {
    await f;
  } on WhError catch (e) {
    return e;
  }
  fail('expected a WhError');
}

typedef _F = ({QaWorld q, QaCatalog cat, QaUser cashier, int shift});

Future<_F> _fresh({double stockA = 50, double stockB = 30}) async {
  final q = await QaWorld.create();
  addTearDown(q.dispose);
  final cat = await q.seedCatalog(stockA: stockA, stockB: stockB);
  final cashier = await q.user(QaRole.cashier);
  await q.grantReturns(cashier);
  final shift = await q.openShift(cashier);
  return (q: q, cat: cat, cashier: cashier, shift: shift);
}

Future<int> _acc(QaWorld q, String code) async => (await q.db.getAccountByCode(code))!.id;

void main() {
  // ───────────────────────── ACC-002 / ACC-003 ─────────────────────────
  group('[ACC-002] قيد يدوي بصلاحية accounting_journal ودونها', () {
    test('بلا الصلاحية يُرفض بلا أثر؛ بعد المنح يُحفظ ويحرّك الأرصدة بالاتجاه الصحيح', () async {
      final f = await _fresh();
      final q = f.q;
      final repo = q.w.container.read(accountingRepositoryProvider);
      expect(await q.can(f.cashier, PermissionCodes.accountingJournal), isFalse);
      final exp = await _acc(q, '6214'), cash = await _acc(q, '1111');
      final before = await q.snapshot();
      final err = await _thrown(() => repo.createJournalEntry(
            description: 'قيد يدوي QA',
            date: DateTime.now(),
            createdBy: f.cashier.id,
            lines: [JournalLine(accountId: exp, debit: 100), JournalLine(accountId: cash, credit: 100)],
          ));
      expect(err, isNotNull, reason: 'كاشير بلا accounting_journal');
      await q.expectNoEffect(before, why: 'قيد يدوي بلا صلاحية');

      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.accountingJournal);
      final e0 = await q.accountBalance('6214');
      final id = await repo.createJournalEntry(
        description: 'قيد يدوي QA',
        date: DateTime.now(),
        createdBy: acct.id,
        lines: [JournalLine(accountId: exp, debit: 100), JournalLine(accountId: cash, credit: 100)],
      );
      expect(id, isPositive);
      expect(await q.accountBalance('6214'), closeTo(e0 + 100, kEps));
      await q.journalBalanced();
    });
  });

  group('[ACC-003] (ممنوع) قيد غير متوازن', () {
    test('مدين 100 / دائن 90 يُرفض بلا أثر', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.accountingJournal);
      final repo = q.w.container.read(accountingRepositoryProvider);
      final exp = await _acc(q, '6214'), cash = await _acc(q, '1111');
      final before = await q.snapshot();
      final err = await _thrown(() => repo.createJournalEntry(
            description: 'قيد غير متوازن',
            date: DateTime.now(),
            createdBy: acct.id,
            lines: [JournalLine(accountId: exp, debit: 100), JournalLine(accountId: cash, credit: 90)],
          ));
      expect(err, isNotNull, reason: 'قيد 100 مدين / 90 دائن يجب أن يُرفض');
      await q.expectNoEffect(before, why: 'قيد غير متوازن');
      await q.journalBalanced();
    });

    test('قيد بسطر واحد أو مبلغ صفري يُرفض بلا أثر', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.accountingJournal);
      final repo = q.w.container.read(accountingRepositoryProvider);
      final exp = await _acc(q, '6214');
      final before = await q.snapshot();
      final err = await _thrown(() => repo.createJournalEntry(
            description: 'سطر وحيد',
            date: DateTime.now(),
            createdBy: acct.id,
            lines: [JournalLine(accountId: exp, debit: 50)],
          ));
      expect(err, isNotNull, reason: 'قيد بسطر مدين فقط غير متوازن');
      await q.expectNoEffect(before, why: 'قيد بسطر واحد');
    });
  });

  // ───────────────────────── SHF-006 ─────────────────────────
  group('[SHF-006] (ممنوع) ورديتان مفتوحتان لنفس المستخدم/الدرج', () {
    test('الكشف عن المفتوحة (أساس حوار التعارض) والفصل بين مستخدمين', () async {
      final f = await _fresh();
      final q = f.q;
      final other = await q.user(QaRole.cashier);
      final cur = await q.db.getCurrentOpenShift(f.cashier.id);
      expect(cur, isNotNull);
      expect(cur!.id, f.shift, reason: 'الكاشير لديه وردية مفتوحة ⇒ حوار التعارض يُعرض');
      expect(await q.db.getCurrentOpenShift(other.id), isNull, reason: 'مستخدم آخر بلا وردية');
      expect(await q.auditLogHas('shift_open', userId: f.cashier.id), isTrue);
      // مستخدم آخر يفتح ورديته ⇒ لا تداخل
      final s2 = await q.openShift(other, opening: 10);
      expect((await q.db.getCurrentOpenShift(f.cashier.id))!.id, f.shift);
      expect((await q.db.getCurrentOpenShift(other.id))!.id, s2);
      expect((await q.db.getOpenShiftsForBranch()).length, 2);
      // بيع كاشير 1 لا يظهر في ملخص كاشير 2
      await q.sell(f.cashier, [q.line(f.cat.a, 1, 100)]);
      final agg2 = await q.shiftTotals(s2, forUser: other);
      expect(agg2.salesCash, closeTo(0, kEps));
    });

    test('إغلاق الوردية ثم فتح جديدة: لا تبقى مفتوحتان؛ وبيع بلا وردية يُرفض', () async {
      final f = await _fresh();
      final q = f.q;
      await q.closeShift(f.shift, counted: 0);
      expect(await q.db.getCurrentOpenShift(f.cashier.id), isNull);
      final before = await q.snapshot();
      expect(await _thrown(() => q.sellRaw(f.cashier, [q.line(f.cat.a, 1, 100)])), isNotNull);
      await q.expectNoEffect(before, why: 'بيع بلا وردية');
      final s2 = await q.openShift(f.cashier);
      expect((await q.db.getOpenShiftsForBranch()).map((s) => s.id), [s2]);
    });
  });

  // ───────────────────────── SEC-002 ─────────────────────────
  group('[SEC-002] سحب صلاحية من دور ← تأثير فوري', () {
    test('سحب pos_return: المرتجع يُرفض فوراً بلا أثر، وإعادة المنح تعيده', () async {
      final f = await _fresh();
      final q = f.q;
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 3, 100)]);
      expect(await q.can(f.cashier, 'pos_return'), isTrue);
      await q.revoke(f.cashier, 'pos_return');
      expect(await q.can(f.cashier, 'pos_return'), isFalse, reason: 'سحب فوري بلا إعادة دخول');
      final before = await q.snapshot();
      final r = await _thrown(() async {
        final ok = await q.returnInvoice(f.cashier, inv, {f.cat.a: 1});
        if (!ok) throw StateError('rejected');
        return ok;
      });
      expect(r, isNotNull, reason: 'المسار الخادمي/الخدمي يرفض بعد السحب');
      await q.expectNoEffect(before, why: 'مرتجع بعد سحب الصلاحية');
      await q.grant(f.cashier, 'pos_return');
      expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 1}), isTrue);
      expect(await q.stockOf(f.cat.a), closeTo(48, kEps));
      await q.journalBalanced();
    });

    test('السحب يسري على كل مستخدمي الدور ولا يمسّ دوراً آخر', () async {
      final f = await _fresh();
      final q = f.q;
      final c2 = await q.user(QaRole.cashier);
      final acct = await q.user(QaRole.accountant);
      final accHad = await q.can(acct, PermissionCodes.treasuryReceiptsCreate);
      await q.revoke(f.cashier, PermissionCodes.posDiscount);
      expect(await q.can(c2, PermissionCodes.posDiscount), isFalse);
      expect(await q.can(acct, PermissionCodes.treasuryReceiptsCreate), accHad,
          reason: 'دور المحاسب لم يتأثر');
    });
  });

  // ───────────────────────── PRR-006 ─────────────────────────
  group('[PRR-006] إلغاء مرتجع الشراء (السبب إلزامي)', () {
    test('يعكس المخزون والمورد والقيد؛ الإلغاء الثاني مرفوض؛ السبب الفارغ مرفوض', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      await q.grant(acct, PermissionCodes.purchasesReturnDelete);
      final sup = await q.addSupplier('مورد PRR6');
      final inv = await q.purchase(acct, sup, {f.cat.a: (qty: 10, cost: 60)}); // مخزون 60، مورد 600
      final refund = await q.purchaseReturn(inv, {f.cat.a: 4});
      expect(refund, greaterThanOrEqualTo(0));
      expect(await q.stockOf(f.cat.a), closeTo(56, kEps));
      expect(await q.supplierBalance(sup), closeTo(360, kEps));
      final v0 = await q.accountBalance('1136');

      // سبب فارغ ⇒ مرفوض بلا أثر
      final before = await q.snapshot();
      expect(await _thrown(() => q.cancelPurchaseReturn(inv, acct, reason: '')), isNotNull,
          reason: 'السبب إلزامي');
      await q.expectNoEffect(before, why: 'إلغاء بلا سبب');

      await q.cancelPurchaseReturn(inv, acct, reason: 'خطأ إدخال');
      expect(await q.stockOf(f.cat.a), closeTo(60, kEps), reason: 'المخزون يعود');
      expect(await q.supplierBalance(sup), closeTo(600, kEps), reason: 'المورد يعود');
      expect(await q.accountBalance('1136'), closeTo(v0 + 240, 0.05), reason: 'قيد الإلغاء يعيد القيمة');
      await q.journalBalanced();

      // إلغاء ثانٍ ⇒ مرفوض بلا أثر
      final after1 = await q.snapshot();
      expect(await _thrown(() => q.cancelPurchaseReturn(inv, acct, reason: 'مرة ثانية')), isNotNull,
          reason: 'لا إلغاء مزدوج');
      await q.expectNoEffect(after1, why: 'إلغاء مزدوج');
    });

    test('الفترة المقفلة ترفض الإلغاء بلا أثر', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      await q.grant(acct, PermissionCodes.purchasesReturnDelete);
      final sup = await q.addSupplier('مورد PRR6b');
      final inv = await q.purchase(acct, sup, {f.cat.a: (qty: 10, cost: 60)});
      await q.purchaseReturn(inv, {f.cat.a: 4});
      final now = DateTime.now();
      final n = await (q.db.update(q.db.accountingPeriods)
            ..where((p) => p.month.equals(now.month) & p.year.equals(now.year)))
          .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
      expect(n, 1, reason: 'تجهيزة: فترة الشهر الحالي موجودة وأُقفلت');
      final before = await q.snapshot();
      expect(await _thrown(() => q.cancelPurchaseReturn(inv, acct, reason: 'فترة مقفلة')), isNotNull,
          reason: 'الفترة المقفلة ترفض إلغاء المرتجع');
      await q.expectNoEffect(before, why: 'إلغاء مرتجع في فترة مقفلة');
    });  });

  // ───────────────────────── TRF-001 / 004 / 007 ─────────────────────────
  Future<({QaWorld q, QaUser keeper, QaUser sup, QaUser sup2, int w1, int w2, int p})> trf(String code,
      {double qty = 20}) async {
    final q = await QaWorld.create();
    addTearDown(q.dispose);
    final keeper = await q.user(QaRole.warehouseKeeper);
    final sup = await q.user(QaRole.warehouseSupervisor);
    final sup2 = await q.user(QaRole.warehouseSupervisor);
    final s = await q.stagedTransferSetup([keeper, sup, sup2]);
    final p = await q.db.insertProduct(ProductsCompanion.insert(
        code: code, name: 'صنف $code', costPrice: const Value(10), trackInventory: const Value(true)));
    await q.db.adjustStock(productId: p, warehouseId: s.w1, quantity: qty, type: 'purchase', unitCost: 10);
    return (q: q, keeper: keeper, sup: sup, sup2: sup2, w1: s.w1, w2: s.w2, p: p);
  }

  group('[TRF-001] طلب تحويل 8 من 20', () {
    test('يظهر بحالة «requested» بلا أثر على المخزون/القيود؛ وطلب 25 يُرفض', () async {
      final t = await trf('TRF-A');
      final q = t.q;
      final before = await q.snapshot();
      final doc = await q.deskRequest(t.keeper, 'qa-trf-001', from: t.w1, to: t.w2, product: t.p, qty: 8);
      expect(doc['state'], 'requested');
      expect(await q.stockOf(t.p, warehouse: t.w1), closeTo(20, kEps), reason: 'تصميم مرحلي: لا أثر');
      expect(await q.stockOf(t.p, warehouse: t.w2), closeTo(0, kEps));
      expect(await q.accountBalance('1138'), closeTo(0, kEps));
      final now = await q.snapshot();
      expect(now.journalLines, before.journalLines, reason: 'لا قيود للطلب');
      expect(now.movements, before.movements, reason: 'لا حركات مخزون للطلب');
      // طلب أكبر من الرصيد ⇒ insufficient_stock
      final err = await _refused(q.deskRequest(t.keeper, 'qa-trf-001b', from: t.w1, to: t.w2, product: t.p, qty: 25));
      expect(err.code, 'insufficient_stock');
      // مستخدم بلا صلاحية inventory_transfer لا يطلب
      final cashier = await q.user(QaRole.cashier);
      expect((await _refused(q.deskRequest(cashier, 'qa-trf-001c', from: t.w1, to: t.w2, product: t.p, qty: 1))).code,
          'permission_denied');
    });
  });

  group('[TRF-004] استلام ناقص (6 من 8) ثم تسوية', () {
    test('2 تبقى بالطريق (1138) ثم تسوية «عجز» تنقلها إلى 6216 والمخزون محفوظ', () async {
      final t = await trf('TRF-B');
      final q = t.q;
      const gid = 'qa-trf-004';
      await q.deskRequest(t.keeper, gid, from: t.w1, to: t.w2, product: t.p, qty: 8);
      await q.deskAct(t.sup, gid, 'approve');
      await q.deskAct(t.keeper, gid, 'dispatch');
      expect(await q.stockOf(t.p, warehouse: t.w1), closeTo(12, kEps));
      expect(await q.accountBalance('1138'), closeTo(80, kEps));
      final rec = await q.deskAct(t.sup2, gid, 'receive', body: q.deskReceiveBody(gid, 6));
      expect(rec['state'], 'received_short');
      expect(await q.stockOf(t.p, warehouse: t.w2), closeTo(6, kEps));
      expect(await q.accountBalance('1138'), closeTo(20, kEps), reason: '2×10 تبقى بالطريق');
      await q.journalBalanced();

      final loss0 = await q.accountBalance('6216');
      await q.deskAct(t.sup, gid, 'resolve', body: {'resolution': 'write_off_loss'});
      expect(await q.accountBalance('1138'), closeTo(0, kEps), reason: 'التسوية تُفرغ البضاعة بالطريق');
      expect(await q.accountBalance('6216'), closeTo(loss0 + 20, kEps), reason: 'عجز 2×10');
      expect(await q.stockOf(t.p, warehouse: t.w1), closeTo(12, kEps));
      expect(await q.stockOf(t.p, warehouse: t.w2), closeTo(6, kEps));
      await q.journalBalanced();
    });

    test('تسوية «إرجاع للمصدر»: الوحدتان تعودان للمصدر و6216 لا يتحرك', () async {
      final t = await trf('TRF-C');
      final q = t.q;
      const gid = 'qa-trf-004b';
      await q.deskRequest(t.keeper, gid, from: t.w1, to: t.w2, product: t.p, qty: 8);
      await q.deskAct(t.sup, gid, 'approve');
      await q.deskAct(t.keeper, gid, 'dispatch');
      await q.deskAct(t.sup2, gid, 'receive', body: q.deskReceiveBody(gid, 6));
      final loss0 = await q.accountBalance('6216');
      await q.deskAct(t.sup, gid, 'resolve', body: {'resolution': 'return_to_source'});
      expect(await q.stockOf(t.p, warehouse: t.w1), closeTo(14, kEps));
      expect(await q.accountBalance('1138'), closeTo(0, kEps));
      expect(await q.accountBalance('6216'), closeTo(loss0, kEps));
      await q.journalBalanced();
    });
  });

  group('[TRF-007] (ممنوع) اعتماد بلا صلاحية؛ استلام زيادة', () {
    test('المخزني لا يعتمد، والمستلم لا يستلم أكثر من المرسل، والرفض بلا أثر', () async {
      final t = await trf('TRF-D');
      final q = t.q;
      const gid = 'qa-trf-007';
      await q.deskRequest(t.keeper, gid, from: t.w1, to: t.w2, product: t.p, qty: 8);
      var before = await q.snapshot();
      expect((await _refused(q.deskAct(t.keeper, gid, 'approve'))).code, 'permission_denied');
      await q.expectNoEffect(before, why: 'اعتماد بلا صلاحية');
      // إرسال قبل الاعتماد (والاعتماد مفعّل) مرفوض
      before = await q.snapshot();
      expect(await _thrown(() => q.deskAct(t.keeper, gid, 'dispatch')), isNotNull,
          reason: 'لا إرسال قبل الاعتماد');
      await q.expectNoEffect(before, why: 'إرسال قبل الاعتماد');

      await q.deskAct(t.sup, gid, 'approve');
      await q.deskAct(t.keeper, gid, 'dispatch');
      before = await q.snapshot();
      expect(await _thrown(() => q.deskAct(t.sup2, gid, 'receive', body: q.deskReceiveBody(gid, 9))), isNotNull,
          reason: 'استلام 9 من 8 مرسلة');
      await q.expectNoEffect(before, why: 'استلام زيادة');
      expect(await q.accountBalance('1138'), closeTo(80, kEps));
    });
  });

  // ───────────────────────── PRD-004 ─────────────────────────
  group('[PRD-004] تغيير السعر', () {
    test('POS يقرأ السعر الجديد فوراً: البيع بسعر الكتالوج الجديد والقيد والخزنة بموجبه', () async {
      final f = await _fresh();
      final q = f.q;
      final p0 = (await q.db.getProductById(f.cat.a))!;
      await q.db.updateProduct(p0.copyWith(salePrice: 120));
      final p1 = (await q.db.getProductById(f.cat.a))!;
      expect(p1.salePrice, closeTo(120, kEps));
      // POS يبني السطر من سعر الصنف الحالي
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 2, p1.salePrice)]);
      expect((await q.refLines('sales_invoice', inv, '4121')).credit, closeTo(240, kEps));
      expect(await q.safeBalance(), closeTo(240, kEps));
      // الفاتورة القديمة لا تتغير بتغيير لاحق للسعر
      await q.db.updateProduct(p1.copyWith(salePrice: 90));
      expect((await q.refLines('sales_invoice', inv, '4121')).credit, closeTo(240, kEps),
          reason: 'تغيير السعر لا يعدّل فواتير سابقة');
      await q.journalBalanced();
    });
  });

  // ───────────────────────── PTY-001 / PTY-002 ─────────────────────────
  group('[PTY-001] إنشاء عميل بحد ائتمان وشروط دفع', () {
    test('يُحفظ بحدّه ويُفرض في POS على بيع آجل جديد', () async {
      final f = await _fresh();
      final q = f.q;
      final c = await q.addCustomer('عميل PTY1', creditLimit: 300);
      await q.grant(f.cashier, PermissionCodes.posPaymentCredit);
      final row = (await q.db.getPartyById(c))!;
      expect(row.creditLimit, closeTo(300, kEps));
      expect(row.isCustomer, isTrue);
      expect((await q.db.searchCustomersForPicker('PTY1')).map((p) => p.id), contains(c),
          reason: 'يظهر في بحث العملاء (POS/الفواتير)');
      final r = await q.sellRaw(f.cashier, [q.line(f.cat.a, 4, 100)], method: 'credit', customerId: c);
      expect(r.isFailure, isTrue, reason: '400 > حد 300');
      final ok = await q.sellRaw(f.cashier, [q.line(f.cat.a, 3, 100)], method: 'credit', customerId: c);
      expect(ok.isSuccess, isTrue, reason: ok.errorMessage);
      expect(await q.customerBalance(c), closeTo(300, kEps));
    });
  });

  group('[PTY-002] (ممنوع) عميل بنفس الهاتف', () {
    test('findPartyByNormalizedPhone: نفس الهاتف بصيغة مختلفة + نفس الاسم = دمج؛ اسم مختلف = اشتباه', () async {
      final f = await _fresh();
      final q = f.q;
      final id = await q.db.insertParty(PartiesCompanion.insert(
          name: 'أحمد علي', isCustomer: const Value(true), phone: const Value('01012345678')));
      final same = await findPartyByNormalizedPhone(q.db, isSupplier: false, name: 'أحمد علي', phone: '+20 101 234 5678');
      expect(same.same?.id, id, reason: 'الصيغتان لنفس الرقم ⇒ نفس العميل (لا تكرار)');
      final other = await findPartyByNormalizedPhone(q.db, isSupplier: false, name: 'محمود حسن', phone: '0101 234 5678');
      expect(other.same, isNull);
      expect(other.suspects.map((p) => p.id), [id], reason: 'اسم مختلف ⇒ اشتباه لا دمج');
      final quick = await q.db.findCustomersByPhone('+201012345678');
      expect(quick.map((p) => p.id), [id], reason: 'الإضافة السريعة تكشف الهاتف المكرر');
      expect(f.shift, isPositive);
    });
  });
}
