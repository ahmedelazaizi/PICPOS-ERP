// MST-001…017 — السلسلة الرئيسية للتجزئة (رسالة المختبِر) كمجموعة واحدة
// متسلسلة على عالَم واحد: كل خطوة تبني على نتيجة السابقة وتتحقق بعدها من
// المخزون والقيود (مدين/دائن) والخزنة/الوردية ورصيد العميل والتقارير
// والصلاحيات والتدقيق.
//
// الأرقام (الكتالوج): A سعر 100/تكلفة 60/رصيد 50 · B سعر 80/تكلفة 50/رصيد 30.
// MST-017 (H+C والهاتف) خارج نطاق هذا الملف — انظر README.
@Tags(['qa', 'p0'])
library;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';
import 'package:picpos_erp/services/api/m1_shift_variance_policy.dart';

import 'qa_world.dart';

void main() {
  _variants();
  late QaWorld q;
  late QaCatalog cat;
  late QaUser cashier;
  late QaUser manager;
  late int customer;
  late int shiftId;
  late int inv006; // بيع نقدي 3A+2B
  late int inv007; // بيع آجل 2A
  late int invExchange; // فاتورة بيع الاستبدال

  setUpAll(() async {
    q = await QaWorld.create();
  });
  tearDownAll(() => q.dispose());

  group('MST — السلسلة الرئيسية', () {
    test('[MST-001] مستودع بموقع/رصيد: المستودع الافتراضي موجود ونشط', () async {
      final wh = (await q.db.getWarehouseById(q.warehouseId))!;
      expect(wh.isActive, isTrue);
      expect(await q.db.getDefaultWarehouse(), isNotNull);
    });

    test('[MST-002] صنفا A/B بباركود وسعر وتكلفة يُبحث عنهما بالباركود والاسم', () async {
      cat = await q.seedCatalog();
      final a = (await q.db.getProductById(cat.a))!;
      expect([a.salePrice, a.costPrice, a.barcode], [100, 60, 'QA-A']);
      final b = (await q.db.getProductById(cat.b))!;
      expect([b.salePrice, b.costPrice, b.barcode], [80, 50, 'QA-B']);
      expect((await q.db.getProductByBarcode('QA-A'))?.id, cat.a);
      expect((await q.db.getProductByBarcode('QA-B'))?.id, cat.b);
    });

    test('[MST-003] سند افتتاحي A=50 B=30: مخزون + قيد 1136 مدين 4500 + بطاقة صنف', () async {
      expect(await q.stockOf(cat.a), closeTo(50, kEps));
      expect(await q.stockOf(cat.b), closeTo(30, kEps));
      expect(await q.stockOf(cat.a, warehouse: q.warehouseId), closeTo(50, kEps));
      expect(await q.accountBalance('1136'), closeTo(4500, kEps),
          reason: 'قيمة المخزون = 50×60 + 30×50');
      final card = await q.stockCard(cat.a);
      expect(card, hasLength(1));
      expect(card.single.qty, closeTo(50, kEps));
      expect(card.single.cost, closeTo(60, kEps));
      await q.journalBalanced();
      // تقرير المخزون بالقيمة 4500 = رصيد 1136
      final inv = await q.db.getInventoryReportAnalytics();
      expect(inv.totalCostValue, closeTo(4500, kEps));
    });

    test('[MST-004] مستخدم كاشير: صلاحيات الدور الافتراضي فقط (لا محاسبة/إعدادات/تكلفة)', () async {
      cashier = await q.user(QaRole.cashier, username: 'cashier1');
      manager = await q.user(QaRole.branchManager, username: 'manager1');
      for (final c in ['pos_access', 'pos_shift_open', 'pos_shift_close', 'sales_create', 'quotes_view']) {
        expect(await q.can(cashier, c), isTrue, reason: 'الكاشير يملك $c');
      }
      for (final c in [
        // قرار المالك 2026-12-16: «كاشير» للبيع فقط؛ المرتجع والاستبدال لـ«كاشير متقدم».
        PermissionCodes.posReturn,
        PermissionCodes.posExchange,
        PermissionCodes.posDiscount,
        PermissionCodes.posPriceEdit,
        PermissionCodes.voidPaidInvoice,
        PermissionCodes.overrideCreditLimit,
        'reports_view',
        'settings_view',
        'accounting_view',
        'products_cost_view',
      ]) {
        expect(await q.can(cashier, c), isFalse, reason: 'الكاشير لا يملك $c');
      }
      expect(await q.can(manager, PermissionCodes.posDiscount), isTrue,
          reason: 'مدير الفرع يملك الخصم');
      // الصلاحيات الفعلية للكاشير = مصفوفة الدور الافتراضية بالضبط؟
      final actual = (await q.db.getUserPermissionCodes(cashier.id)).toSet();
      final matrix = RoleGrantMatrix.defaultGrants['كاشير']!;
      expect(matrix.difference(actual), isEmpty, reason: 'منحة ناقصة من المصفوفة');
      // قرار 2026-12-16 ألغى قرار 2026-08-19: لا مرتجع ولا استبدال في المصفوفة.
      expect(matrix, isNot(contains('pos_exchange')));
      expect(matrix, isNot(contains('pos_return')));
      expect(actual.difference(matrix), isEmpty,
          reason: 'الكاشير يملك صلاحيات فوق RoleGrantMatrix');
    });

    test('[MST-005] الكاشير يفتح وردية برصيد افتتاحي 500: الخزنة محاسبياً لم تتغير', () async {
      shiftId = await q.openShift(cashier, opening: 500);
      final s = await q.shiftRow(shiftId);
      expect([s.status, s.userId, s.openingBalance], ['open', cashier.id, 500]);
      expect(await q.accountBalance('111'), closeTo(0, kEps),
          reason: 'الافتتاحي عهدة لا قيد');
      expect(await q.safeBalance(), closeTo(0, kEps));
      await q.journalBalanced();
    });

    test('[MST-006] بيع نقدي 3A+2B=460: مخزون/قيد إيراد وتكلفة/وردية/تسلسل', () async {
      inv006 = await q.sell(cashier, [q.line(cat.a, 3, 100), q.line(cat.b, 2, 80)]);
      expect(await q.stockOf(cat.a), closeTo(47, kEps));
      expect(await q.stockOf(cat.b), closeTo(28, kEps));
      final rev = await q.refLines('sales_invoice', inv006, '4121');
      expect(rev.credit, closeTo(460, kEps));
      final cash = await q.refLines('sales_invoice', inv006, '111');
      expect(cash.debit, closeTo(460, kEps));
      final cogs = await q.refLines('sales_invoice', inv006, '5211');
      expect(cogs.debit, closeTo(280, kEps));
      final inv = await q.refLines('sales_invoice', inv006, '1136');
      expect(inv.credit, closeTo(280, kEps));
      expect(await q.safeBalance(), closeTo(460, kEps));
      final agg = await q.shiftTotals(shiftId, forUser: cashier);
      expect(agg.salesCash, closeTo(460, kEps));
      expect(agg.systemCash, closeTo(960, kEps), reason: '500 + 460');
      await q.journalBalanced();
    });

    test('[MST-007] بيع آجل 2A=200 لعميل حدّه 1000: ذمم 1121 ولا أثر نقدي', () async {
      customer = await q.addCustomer('ع1', creditLimit: 1000);
      // Grant per-test: this scenario exercises customer limits, not cashier defaults.
      await q.grant(cashier, PermissionCodes.posPaymentCredit);
      final cashBefore = await q.safeBalance();
      inv007 = await q.sell(cashier, [q.line(cat.a, 2, 100)], method: 'credit', customerId: customer);
      expect(await q.customerBalance(customer), closeTo(200, kEps));
      expect((await q.refLines('sales_invoice', inv007, '1121')).debit, closeTo(200, kEps));
      expect((await q.refLines('sales_invoice', inv007, '4121')).credit, closeTo(200, kEps));
      expect(await q.safeBalance(), closeTo(cashBefore, kEps));
      expect(await q.stockOf(cat.a), closeTo(45, kEps));
      await q.journalBalanced();
    });

    test('[MST-008] مرتجع جزئي 1A من فاتورة MST-006: مخزون/قيود/وردية', () async {
      final cashBefore = await q.safeBalance();
      final aggBefore = await q.shiftTotals(shiftId, forUser: cashier);
      // الدور الافتراضي للبيع فقط (2026-12-16): يُرفض بلا أثر، ثم يُمنح صراحةً.
      final before = await q.snapshot();
      await expectLater(
          q.returnInvoice(cashier, inv006, {cat.a: 1}),
          throwsA(isA<PermissionDeniedException>()
              .having((e) => e.code, 'code', PermissionCodes.posReturn)));
      await q.expectNoEffect(before, why: 'مرتجع بدور البيع فقط');
      await q.grant(cashier, PermissionCodes.posReturn);
      expect(await q.returnInvoice(cashier, inv006, {cat.a: 1}), isTrue);
      expect(await q.stockOf(cat.a), closeTo(46, kEps));
      expect(await q.productCost(cat.a), closeTo(60, kEps), reason: 'المتوسط لا يتغير');
      expect(await q.accountBalance('4211'), closeTo(100, kEps));
      expect(await q.safeBalance(), closeTo(cashBefore - 100, kEps));
      final agg = await q.shiftTotals(shiftId, forUser: cashier);
      expect(agg.returnsCash - aggBefore.returnsCash, closeTo(100, kEps),
          reason: 'تظهر تحت «مرتجعات»');
      expect(agg.expensesCash, closeTo(0, kEps), reason: 'لا تظهر مصروفات');
      expect(agg.systemCash, closeTo(860, kEps));
      await q.journalBalanced();
    });

    test('[MST-008b] مرتجع يتجاوز المتبقي مرفوض بلا أثر (المتبقي من A في 006 = 2)', () async {
      final before = await q.snapshot();
      final dynamic r = await _attempt(() => q.returnInvoice(cashier, inv006, {cat.a: 3}));
      expect(r == false || r is Exception || r is Error, isTrue,
          reason: 'كان يجب رفض إرجاع 3 وقد بقي 2: نتيجة=$r');
      await q.expectNoEffect(before, why: 'مرتجع فوق المباع');
    });

    test('[MST-009] مرتجع كامل لفاتورة الآجل: رصيد ع1 = 0، مخزون A+2، لا إلغاء بعده', () async {
      expect(await q.returnInvoice(cashier, inv007, {cat.a: 2}, full: true), isTrue);
      expect(await q.customerBalance(customer), closeTo(0, kEps));
      expect(await q.stockOf(cat.a), closeTo(48, kEps));
      expect(await q.accountBalance('4211'), closeTo(300, kEps));
      expect(await q.accountBalance('1121'), closeTo(0, kEps));
      final inv = (await q.db.getSalesInvoiceById(inv007))!;
      expect(inv.status, anyOf('returned', 'partial_return'));
      await q.journalBalanced();
      // الإلغاء بعد المرتجع مرفوض
      await q.grant(cashier, PermissionCodes.voidPaidInvoice);
      final before = await q.snapshot();
      await expectLater(q.db.voidSalesInvoice(inv007, deletedBy: cashier.id), throwsA(anything),
          reason: 'إلغاء فاتورة سبق إرجاعها يجب أن يُرفض');
      await q.revoke(cashier, PermissionCodes.voidPaidInvoice);
      await q.expectNoEffect(before);
    });

    test('[MST-010] استبدال بفاتورة: B (معيب) ← A، الفرق 20 يُقبض', () async {
      // الكتالوج MST-010 وقرار المالك 2026-12-16: «pos_exchange غير ممنوحة للكاشير»
      // ⇒ يُرفض بلا أثر (ولو ملك pos_return)، ثم يُمنح صراحةً.
      expect(await q.can(cashier, 'pos_exchange'), isFalse);
      final before = await q.snapshot();
      await expectLater(
          q.exchange(cashier, inv006,
              back: {cat.b: 1}, out: [q.line(cat.a, 1, 100)], damagedProducts: {cat.b}),
          throwsA(isA<PermissionDeniedException>()
              .having((e) => e.code, 'code', PermissionCodes.posExchange)));
      await q.expectNoEffect(before, why: 'استبدال بلا pos_exchange');
      await q.grant(cashier, PermissionCodes.posExchange);
      final cashBefore = await q.safeBalance();
      final res = await q.exchange(cashier, inv006,
          back: {cat.b: 1}, out: [q.line(cat.a, 1, 100)], damagedProducts: {cat.b});
      invExchange = res.saleInvoiceId;
      expect(res.direction.name, 'collect');
      expect(res.difference, closeTo(20, kEps));
      expect(await q.safeBalance(), closeTo(cashBefore + 20, kEps), reason: 'الخزنة +20 صافياً');
      expect(await q.stockOf(cat.a), closeTo(47, kEps), reason: 'A−1');
      // B المعيب: لا يعود للرفّ السليم
      expect(await q.stockOf(cat.b), closeTo(28, kEps), reason: 'المعيب لا يُضاف للمخزون القابل للبيع');
      expect((await q.refLines('sales_invoice', invExchange, '4121')).credit, closeTo(100, kEps));
      await q.journalBalanced();
    });


    // ───────────────────────── MST-011 ممنوعات الكاشير ─────────────────────────
    group('[MST-011] عمليات ممنوعة للكاشير: لا أثر على المخزون/القيود/الخزنة', () {
      test('بيع آجل فوق الحد الائتماني (1000) يُرفض بلا أثر', () async {
        // رصيد ع1 = 0 الآن؛ 1100 آجل تتجاوز الحد.
        final before = await q.snapshot();
        final r = await q.sellRaw(cashier, [q.line(cat.a, 11, 100)], method: 'credit', customerId: customer);
        expect(r.isFailure, isTrue, reason: 'كان يجب رفض الآجل فوق الحد');
        expect(r.errorMessage, contains('الحد الائتماني'));
        await q.expectNoEffect(before, why: 'آجل فوق الحد');
      });

      test('بيع كمية فوق الرصيد يُرفض بلا أثر', () async {
        final before = await q.snapshot();
        final dynamic r = await _attempt(() => q.sellRaw(cashier, [q.line(cat.a, 1000, 100)]));
        final rejected = r is Exception || r is Error || (r is SaleResult && r.isFailure);
        expect(rejected, isTrue, reason: 'بيع 1000 من صنف رصيده 47 يجب رفضه: $r');
        await q.expectNoEffect(before, why: 'بيع فوق الرصيد');
      });

      test('إلغاء فاتورة سبق إرجاعها جزئياً من الكاشير يُرفض بلا أثر', () async {
        final before = await q.snapshot();
        await expectLater(q.db.voidSalesInvoice(inv006, deletedBy: cashier.id), throwsA(anything));
        await q.expectNoEffect(before, why: 'إلغاء فاتورة لها مرتجع');
      });

      test('فتح التقارير: الكاشير بلا reports_view', () async {
        expect(await q.can(cashier, 'reports_view'), isFalse);
      });


    });

    // ───────────────────────── MST-012 إغلاق الوردية ─────────────────────────
    test('[MST-012] إغلاق بعدّ فعلي = المتوقع (880): فرق صفر بلا قيد فروقات + ملخص', () async {
      final agg = await q.shiftTotals(shiftId, forUser: cashier);
      // ignore: avoid_print
      print('[MST-012] summary salesCash=${agg.salesCash} returnsCash=${agg.returnsCash} '
          'expenses=${agg.expensesCash} credit=${agg.salesCredit} returnsCredit=${agg.returnsCredit} '
          'systemCash=${agg.systemCash}');
      expect(agg.systemCash, closeTo(880, kEps), reason: '500+460−100+20');
      expect(agg.expensesCash, closeTo(0, kEps));
      final s = await q.closeShift(shiftId, counted: 880);
      expect(s.status, 'closed');
      expect(s.expectedCash, closeTo(880, kEps));
      expect(s.actualCash, closeTo(880, kEps));
      expect(s.variance, closeTo(0, kEps));
      expect(await q.w.linesOf('shift_close', shiftId), isEmpty, reason: 'لا فرق ⇒ لا قيد فروقات');
      await q.journalBalanced();
      // إعادة الإغلاق لا تضاعف شيئاً
      final jt = await q.w.journalTotals();
      await q.closeShift(shiftId, counted: 880);
      expect((await q.w.journalTotals()).debit, closeTo(jt.debit, kEps));
    });

    test('[MST-012b] بيع بلا وردية مفتوحة بعد الإغلاق يُرفض بلا أثر', () async {
      final before = await q.snapshot();
      await expectLater(q.sellRaw(cashier, [q.line(cat.a, 1, 100)]), throwsA(anything));
      await q.expectNoEffect(before, why: 'بيع بلا وردية');
    });

    // ───────────────────────── MST-014 التقارير ─────────────────────────
    // ───────────────────────── MST-014 التقارير ─────────────────────────
    test('[MST-014] تقرير المرتجعات = 4211 = 380، وصافي الإيراد في الأستاذ 380', () async {
      final r = await q.reportTotals();
      // ignore: avoid_print
      print('[MST-014] sales=${r.salesTotal}/${r.salesCount} cogs=${r.cogs} gp=${r.grossProfit} '
          'returns=${r.returnsTotal}/${r.returnsCount} ledger4211=${r.ledgerSalesReturns} '
          'netRev=${r.ledgerNetRevenue} netProfit=${r.ledgerNetProfit}');
      expect(r.returnsTotal, closeTo(380, kEps), reason: 'تقرير المرتجعات: 100+200+80');
      expect(r.ledgerSalesReturns, closeTo(380, kEps));
      expect(r.ledgerNetRevenue, closeTo(380, kEps), reason: 'صافي الإيراد = 760 − 380');
      final cogs = await q.accountBalance('5211');
      expect(cogs, closeTo(230, kEps), reason: 'تكلفة المبيعات الصافية: 460 − مرتجع A (60+120) − مرتجع B المعيب 50');
      expect(await q.expenseTotal(), closeTo(280, kEps), reason: '230 + 50 تالف مُحمَّل كمصروف');
      expect(r.ledgerNetProfit, closeTo(r.ledgerNetRevenue - await q.expenseTotal(), kEps),
          reason: 'الربح = صافي الإيراد − كل المصروفات والتكلفة');
    });
    test('[MST-014] [DEFECT-003] تقرير المبيعات − المرتجعات = صافي الإيراد في الأستاذ',
        () async {
      final r = await q.reportTotals();
      expect(r.salesTotal - r.returnsTotal, closeTo(r.ledgerNetRevenue, kEps),
          reason: 'مبيعات ${r.salesTotal} − مرتجعات ${r.returnsTotal} ≠ صافي الأستاذ ${r.ledgerNetRevenue}');
    });

    test('[MST-014] [DEFECT-004] هامش الربح في تقرير المبيعات = الربح في الأستاذ',
        () async {
      final r = await q.reportTotals();
      expect(r.grossProfit, closeTo(r.ledgerNetProfit, kEps),
          reason: 'ربح تقرير المبيعات ${r.grossProfit} ≠ ربح الأستاذ ${r.ledgerNetProfit}');
    });

    test('[MST-014] تقرير الورديات = ملخص الإغلاق (880/880/0)', () async {
      final rows = await q.db.getShiftsReportPaginated(
          startDate: DateTime.now().subtract(const Duration(days: 1)),
          endDate: DateTime.now().add(const Duration(days: 1)));
      final s = rows.singleWhere((x) => x.id == shiftId);
      expect([s.status, s.openingBalance], ['closed', 500]);
      expect(s.expectedCash, closeTo(880, kEps));
      expect(s.actualCash, closeTo(880, kEps));
      expect(s.variance, closeTo(0, kEps));
    });

    test('[MST-014] تدفق النقد: صافي حركة النقدية = أرصدة الخزائن النقدية', () async {
      final cf = await q.db.getCashFlowStatement(DateTime.now().subtract(const Duration(days: 1)),
          DateTime.now().add(const Duration(days: 1)));
      // ignore: avoid_print
      print('[MST-014] cashflow keys: ${cf.entries.where((e) => e.value is num).map((e) => '${e.key}=${e.value}').join(', ')}');
      final net = cf.entries
          .where((e) => e.key.toLowerCase().contains('net') && e.value is num)
          .map((e) => (e.value as num).toDouble())
          .toList();
      expect(net, isNotEmpty, reason: 'قائمة التدفق بلا صافٍ');
      final cashSafes = (await q.db
              .customSelect("select coalesce(sum(balance),0) s from safes where safe_type = 'cash'")
              .getSingle())
          .data['s'] as num;
      final bank = await q.db.customSelect("select coalesce(sum(balance),0) s from safes where safe_type <> 'cash'").getSingle();
      expect(net.any((n) => (n - (cashSafes + (bank.data['s'] as num))).abs() < 0.01), isTrue,
          reason: 'صافي التدفق ${net.join('/')} ≠ نقد+بنك ${cashSafes + (bank.data['s'] as num)}');
    });

    test('[MST-014b] كارت الصنف A: مجموع الحركات = الرصيد، وتسلسل balanceAfter سليم', () async {
      for (final p in [cat.a, cat.b]) {
        final card = await q.stockCard(p);
        final sum = card.fold<double>(0, (s, m) => s + m.qty);
        expect(sum, closeTo(await q.stockOf(p), kEps), reason: 'مجموع حركات $p = رصيده');
        expect(card.last.balance, closeTo(await q.stockOf(p), kEps));
      }
      final a = await q.stockCard(cat.a);
      expect(a.first.type, 'bond_in');
      expect(a.first.qty, closeTo(50, kEps));
    });

    test('[MST-014c] قيمة المخزون في تقرير المخزون = رصيد 1136', () async {
      final rep = await q.db.getInventoryReportAnalytics();
      expect(rep.totalCostValue, closeTo(await q.accountBalance('1136'), kEps),
          reason: 'تقرير المخزون (بالتكلفة) ≠ حساب المخزون في الأستاذ');
    });

    test('[MST-014d] كشف العميل ع1: 200 ثم 0', () async {
      expect(await q.customerBalance(customer), closeTo(0, kEps));
      final st = await q.db.customSelect(
          "select count(*) n from sales_invoices where customer_id = ?",
          variables: [Variable<int>(customer)]).getSingle();
      expect((st.data['n'] as num).toInt(), greaterThanOrEqualTo(1));
    });

    // ───────────────────────── MST-015 التحقق المحاسبي ─────────────────────────
    test('[MST-015] ميزان المراجعة متوازن، 4211=380، الخزنة=الأستاذ، لا قيود يتيمة', () async {
      await q.journalBalanced();
      expect(await q.accountBalance('4211'), closeTo(380, kEps));
      final cashSafes = await q.db
          .customSelect("select coalesce(sum(balance),0) s from safes where safe_type = 'cash'")
          .getSingle();
      // بعد الإغلاق تنتقل نقدية الدرج إلى الصندوق الرئيسي: مجموع الخزائن النقدية = 111 في الأستاذ.
      expect((cashSafes.data['s'] as num).toDouble(), closeTo(await q.accountBalance('111'), kEps),
          reason: 'أرصدة الخزائن النقدية في الشاشة ≠ حساب النقدية في الأستاذ');
      final orphans = await q.db.customSelect(
          'select count(*) n from journal_entries e where e.is_deleted = 0 and '
          'not exists (select 1 from journal_entry_lines l where l.entry_id = e.id)').getSingle();
      expect((orphans.data['n'] as num).toInt(), 0, reason: 'قيود بلا أسطر');
      final dangling = await q.db.customSelect(
          'select count(*) n from journal_entry_lines l where not exists '
          '(select 1 from journal_entries e where e.id = l.entry_id)').getSingle();
      expect((dangling.data['n'] as num).toInt(), 0, reason: 'أسطر بلا قيد');
    });

    // ───────────────────────── MST-016 الصلاحيات والتدقيق ─────────────────────────
    test('[MST-016] سجل النشاط: كل بيع/مرتجع باسم الكاشير؛ سحب صلاحية يسري فوراً', () async {
      expect(await q.auditCount('create', userId: cashier.id), 3,
          reason: 'ثلاث فواتير بيع (006، 007، بيع الاستبدال) باسم الكاشير');
      expect(await q.auditCount('refund', userId: cashier.id), 3,
          reason: 'ثلاثة مرتجعات (008، 009، مرتجع الاستبدال) باسم الكاشير');
      // سحب sales_create من الدور ثم التحقق من الأثر
      expect(await q.can(cashier, 'sales_create'), isTrue);
      await q.revoke(cashier, 'sales_create');
      expect(await q.can(cashier, 'sales_create'), isFalse, reason: 'السحب يسري فوراً');
      await q.grant(cashier, 'sales_create');
      expect(await q.can(cashier, 'sales_create'), isTrue);
    });

    test('[MST-016] [DEFECT-005] فتح/إغلاق الوردية يُسجَّلان في سجل النشاط من طبقة الخدمة',
        () async {
      expect(await q.auditLogHas('shift_close', userId: cashier.id), isTrue);
      expect(await q.auditLogHas('shift_open', userId: cashier.id), isTrue);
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

/// عالم جديد: كتالوج + كاشير بوردية مفتوحة (رصيد افتتاحي [opening]).
Future<({QaWorld q, QaCatalog cat, QaUser cashier, int shiftId})> _fresh({double opening = 500}) async {
  final q = await QaWorld.create();
  final cat = await q.seedCatalog();
  final cashier = await q.user(QaRole.cashier);
  await q.grantReturns(cashier);
  final shiftId = await q.openShift(cashier, opening: opening);
  return (q: q, cat: cat, cashier: cashier, shiftId: shiftId);
}

void _variants() {
  group('MST — متغيرات الخطوات (عالم مستقل لكل حالة)', () {
    test('[MST-006] بيع بالبطاقة ومختلط: النقد المختلط فقط يدخل الدرج والباقي البنك', () async {
      final f = await _fresh();
      final q = f.q, cat = f.cat, cashier = f.cashier;
      addTearDown(q.dispose);
      final cashBefore = await q.safeBalance();
      final bankBefore = (await q.db.getDefaultSafeByType('bank'))!.balance;
      final card = await q.sell(cashier, [q.line(cat.b, 1, 80)], method: 'card');
      final mixed = await q.sell(cashier, [q.line(cat.b, 1, 80)], method: 'mixed', cash: 30, bank: 50);
      expect(await q.safeBalance(), closeTo(cashBefore + 30, kEps), reason: 'النقد المختلط فقط');
      expect((await q.db.getDefaultSafeByType('bank'))!.balance, closeTo(bankBefore + 80 + 50, kEps));
      expect(await q.stockOf(cat.b), closeTo(28, kEps));
      expect((await q.refLines('sales_invoice', card, '4121')).credit, closeTo(80, kEps));
      expect((await q.refLines('sales_invoice', mixed, '4121')).credit, closeTo(80, kEps));
      final agg = await q.shiftTotals(f.shiftId, forUser: cashier);
      expect(agg.salesBank, closeTo(130, kEps));
      expect(agg.salesCash, closeTo(30, kEps));
      await q.journalBalanced();
    });

    test('[MST-010] استبدال بلا فاتورة: مرتجع سريع B ثم بيع A = الفرق 20 في الدرج', () async {
      final f = await _fresh();
      final q = f.q, cat = f.cat, cashier = f.cashier;
      addTearDown(q.dispose);
      await q.sell(cashier, [q.line(cat.b, 1, 80)]); // يلزم بيعٌ سابق (حارس «سبق البيع» في المرتجع السريع)
      final cashBefore = await q.safeBalance();
      final r = await q.quickReturn(cashier, cat.b, 1, 80);
      expect(r.isSuccess, isTrue, reason: r.errorMessage);
      expect(await q.safeBalance(), closeTo(cashBefore - 80, kEps));
      final sale = await q.sell(cashier, [q.line(cat.a, 1, 100)]);
      expect(await q.safeBalance(), closeTo(cashBefore + 20, kEps));
      expect(await q.stockOf(cat.b), closeTo(30, kEps));
      expect(await q.stockOf(cat.a), closeTo(49, kEps));
      expect((await q.refLines('sales_invoice', sale, '4121')).credit, closeTo(100, kEps));
      expect(await q.accountBalance('4211'), closeTo(80, kEps));
      await q.journalBalanced();
    });

    test('[MST-011] إلغاء فاتورة مدفوعة: PermissionDeniedException(void_paid_invoice) بلا أثر ثم ينجح بعد المنح',
        () async {
      final f = await _fresh();
      final q = f.q, cat = f.cat, cashier = f.cashier;
      addTearDown(q.dispose);
      final inv = await q.sell(cashier, [q.line(cat.a, 2, 100)]);
      final before = await q.snapshot();
      await expectLater(
          q.db.voidSalesInvoice(inv, deletedBy: cashier.id),
          throwsA(isA<PermissionDeniedException>()
              .having((e) => e.code, 'code', PermissionCodes.voidPaidInvoice)));
      await q.expectNoEffect(before, why: 'إلغاء مدفوعة بلا صلاحية');
      await q.grant(cashier, PermissionCodes.voidPaidInvoice);
      await q.db.voidSalesInvoice(inv, deletedBy: cashier.id);
      expect(await q.stockOf(cat.a), closeTo(50, kEps));
      expect(await q.safeBalance(), closeTo(0, kEps));
      await q.journalBalanced();
    });

    test('[MST-011] [DEFECT-001] خصم 50% من كاشير بلا pos_discount يجب أن يُرفض في طبقة البيع',
        () async {
      final f = await _fresh();
      final q = f.q, cat = f.cat, cashier = f.cashier;
      addTearDown(q.dispose);
      expect(await q.can(cashier, PermissionCodes.posDiscount), isFalse);
      final before = await q.snapshot();
      final r = await q.sellRaw(cashier, [q.line(cat.a, 1, 100, discountPercent: 50)]);
      expect(r.isFailure, isTrue, reason: 'خصم بلا صلاحية يجب أن يُرفض خادمياً');
      await q.expectNoEffect(before, why: 'خصم بلا صلاحية');
    });

    test('[MST-011] [DEFECT-002] تعديل السعر من كاشير بلا pos_price_edit يجب أن يُرفض في طبقة البيع',
        () async {
      final f = await _fresh();
      final q = f.q, cat = f.cat, cashier = f.cashier;
      addTearDown(q.dispose);
      expect(await q.can(cashier, PermissionCodes.posPriceEdit), isFalse);
      final before = await q.snapshot();
      final r = await q.sellRaw(cashier, [
        CartItemEntity(productId: cat.a, productName: 'p', productCode: 'c', quantity: 1, unitPrice: 100, customPrice: 90)
      ]);
      expect(r.isFailure, isTrue, reason: 'تعديل سعر بلا صلاحية يجب أن يُرفض خادمياً');
      await q.expectNoEffect(before, why: 'تعديل سعر بلا صلاحية');
    });
    test('[MST-011] [DEFECT-006] مرتجع بعد سحب pos_return يُرفض في طبقة الخدمة',
        () async {
      final f = await _fresh();
      final q = f.q, cat = f.cat, cashier = f.cashier;
      addTearDown(q.dispose);
      final inv = await q.sell(cashier, [q.line(cat.a, 2, 100)]);
      await q.revoke(cashier, 'pos_return');
      expect(await q.can(cashier, 'pos_return'), isFalse);
      final before = await q.snapshot();
      final dynamic ret = await _attempt(() => q.returnInvoice(cashier, inv, {cat.a: 1}));
      expect(ret == false || ret is Exception || ret is Error, isTrue, reason: 'مرتجع بلا pos_return نفّذ: $ret');
      await q.expectNoEffect(before, why: 'مرتجع بلا صلاحية');
    });

    test('[MST-011] [DEFECT-007] استبدال بعد سحب pos_exchange يُرفض في طبقة الخدمة',
        () async {
      final f = await _fresh();
      final q = f.q, cat = f.cat, cashier = f.cashier;
      addTearDown(q.dispose);
      final inv = await q.sell(cashier, [q.line(cat.a, 2, 100)]);
      await q.revoke(cashier, 'pos_exchange');
      expect(await q.can(cashier, 'pos_exchange'), isFalse);
      final before = await q.snapshot();
      final dynamic ex = await _attempt(() => q.exchange(cashier, inv, back: {cat.a: 1}, out: [q.line(cat.b, 1, 80)]));
      expect(ex is Exception || ex is Error, isTrue, reason: 'استبدال بلا pos_exchange نفّذ: $ex');
      await q.expectNoEffect(before, why: 'استبدال بلا صلاحية');
    });
    for (final c in <({String name, double counted, double variance})>[
      (name: 'مطابق', counted: 960, variance: 0),
      (name: 'عجز 20', counted: 940, variance: -20),
      (name: 'فائض 30', counted: 990, variance: 30),
      (name: 'عجز حرج 260', counted: 700, variance: -260),
    ]) {
      test('[MST-013] إغلاق ${c.name}: متوقع 960 ← فعلي ${c.counted} ← variance ${c.variance}', () async {
        final f = await _fresh();
        final q = f.q, cat = f.cat, cashier = f.cashier;
        addTearDown(q.dispose);
        await q.sell(cashier, [q.line(cat.a, 3, 100), q.line(cat.b, 2, 80)]);
        final s = await q.closeShift(f.shiftId, counted: c.counted);
        expect(s.status, 'closed');
        expect(s.expectedCash, closeTo(960, kEps));
        expect(s.variance, closeTo(c.variance, kEps));
        final je = await q.w.linesOf('shift_close', f.shiftId);
        if (c.variance == 0) {
          expect(je, isEmpty);
        } else {
          final shortage = await q.refLines('shift_close', f.shiftId, '6217');
          if (c.variance < 0) {
            expect(shortage.debit, closeTo(-c.variance, kEps), reason: 'عجز ← مدين 6217');
          } else {
            expect(shortage.debit, closeTo(0, kEps));
            expect(je.fold<double>(0, (a, l) => a + (l['debit'] as num)), closeTo(c.variance, kEps));
          }
        }
        await q.journalBalanced();
      });
    }

    test('[MST-013] حدّ الفرق: حدّ السبب ≤ الحد الحرج في السياسة الافتراضية', () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final l = await m1ShiftVarianceLimits(q.db);
      // ignore: avoid_print
      print('[MST-013] variance limits reason=${l.reasonLimit} critical=${l.criticalLimit}');
      if (l.reasonLimit != null && l.criticalLimit != null) {
        expect(l.reasonLimit! <= l.criticalLimit!, isTrue);
      }
    });
  });
}







