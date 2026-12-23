// LOY-REDEEM — استبدال نقاط الولاء كخصم فاتورة قبل الضريبة (قرار المحاسب):
// قيمة/نسبة/نقاط، السقف، الرصيد، الحد الأدنى، عميل نقدي، العميل بلا اتصال،
// الضريبة على الوعاء المخفَّض، القيد (التزام الولاء بدل خصم المبيعات) في
// المحرّكَين، مرتجع جزئي، إلغاء، idempotency، ورصيد لا يهبط تحت الصفر.
// قاعدة حقيقية + نفس المنسّق الذي يستعمله POS.
@Tags(['qa', 'p0'])
library;

import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/domain/models/loyalty_redeem_rules.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart' show SaleRequest;
import 'package:picpos_erp/services/client_write_interceptor.dart';

import 'qa_world.dart';

class _ClientInterceptor implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;
  @override
  bool get isMirrorModeImpl => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

typedef _L = ({String code, double debit, double credit});

void main() {
  late QaWorld q;
  late QaCatalog cat;
  late QaUser cashier;
  late QaUser admin;
  late int cust;
  late int pid;

  Future<int> program({double earn = 10, double value = 0.1, int min = 100}) =>
      q.db.into(q.db.loyaltyPrograms).insert(LoyaltyProgramsCompanion.insert(
            name: 'ولاء',
            pointsPerUnit: earn,
            redemptionRate: value,
            minRedeemPoints: Value(min),
          ));

  Future<int> balance(int c) async => (await (q.db.select(q.db.customerLoyaltyPoints)
            ..where((x) => x.customerId.equals(c)))
          .get())
      .fold<int>(0, (s, r) => s + r.currentBalance);

  Future<List<LoyaltyTransaction>> txs(int c, [String? type]) async =>
      (await (q.db.select(q.db.loyaltyTransactions)
                ..where((t) => t.customerId.equals(c)))
              .get())
          .where((t) => type == null || t.type == type)
          .toList();

  /// يمنح العميلَ نقاطاً برصيدٍ يدويّ (بلا فاتورة) فلا يختلط الأمر بقيد الكسب.
  Future<void> giveBalance(int c, int points) =>
      q.db.adjustLoyaltyPointsManual(customerId: c, programId: pid, points: points);

  Future<SaleResult> sell({
    int? customer,
    double redeem = 0,
    double qty = 1,
    double price = 100,
    double manualPercent = 0,
    double? total,
  }) {
    final gross = qty * price * (1 - manualPercent / 100);
    final net = gross - redeem;
    final grand = total ?? double.parse((net * 1.16).toStringAsFixed(3));
    return q.w.sales.completeSalesTransaction(SaleRequest(
      items: [q.line(cat.a, qty, price)],
      customerId: customer,
      warehouseId: q.warehouseId,
      userId: cashier.id,
      paymentMethod: 'cash',
      paidAmount: grand,
      cashAmount: grand,
      cashSafeId: q.cashSafeId,
      taxEnabled: true,
      taxPercent: 16,
      discountPercent: manualPercent,
      loyaltyRedeemValue: redeem,
    ));
  }

  Future<List<_L>> lines(String refType, int refId) async {
    final rows = await q.db.customSelect(
      'SELECT a.code AS code, l.debit AS d, l.credit AS c FROM journal_entry_lines l '
      'JOIN journal_entries e ON e.id = l.entry_id JOIN accounts a ON a.id = l.account_id '
      "WHERE (e.reference_type = ? OR (? = 'sale' AND e.reference_type = 'sales_invoice')) AND e.reference_id = ? ORDER BY l.id",
      variables: [Variable<String>(refType), Variable<String>(refType), Variable<int>(refId)],
    ).get();
    return [
      for (final r in rows)
        (
          code: r.read<String>('code'),
          debit: (r.data['d'] as num).toDouble(),
          credit: (r.data['c'] as num).toDouble(),
        ),
    ];
  }

  double sum(List<_L> ls, String code, {bool debit = true}) => ls
      .where((l) => l.code == code)
      .fold<double>(0, (s, l) => s + (debit ? l.debit : l.credit));

  setUp(() async {
    q = await QaWorld.create();
    await q.db.ensureAccountPurposeConfiguration();
    cat = await q.seedCatalog();
    cashier = await q.user(QaRole.cashier);
    await q.grant(cashier, PermissionCodes.posPaymentCredit);
    admin = await q.user(QaRole.admin);
    await q.grant(cashier, PermissionCodes.posDiscount);
    // الاختبارات عن نقاط الولاء لا الصلاحيات: دور «كاشير» الافتراضي بيعٌ فقط.
    await q.grant(cashier, PermissionCodes.posReturn);
    await q.grant(admin, PermissionCodes.voidPaidInvoice);
    await q.openShift(cashier, opening: 100);
    cust = await q.addCustomer('عميل ولاء');
    pid = await program();
  });
  tearDown(() async {
    SyncInterceptor.instance = null;
    await q.dispose();
  });

  test('[LOY-R01] 100 + ضريبة 16% + خصم نقاط 20 ⇒ وعاء 80، ضريبة 12.8، إجمالي 92.8، والقيد', () async {
    await giveBalance(cust, 1000);
    final r = await sell(customer: cust, redeem: 20);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    final inv = (await q.db.getSalesInvoiceById(r.invoiceId!))!;
    expect(inv.subtotal, 100);
    expect(inv.discount, 20);
    expect(inv.tax, 12.8);
    expect(inv.total, 92.8);
    // الدفتر: redeem سالبة 200 نقطة (20 ÷ 0.1) مرتبطة بالفاتورة.
    final red = (await txs(cust, 'redeem')).single;
    expect(red.points, -200);
    expect(red.saleId, inv.id);
    expect(loyaltyValueFromNote(red.notes), 20);
    // القيد: Dr نقدية 92.8 + Dr التزام الولاء 20 ؛ Cr مبيعات 100 + ضريبة 12.8.
    final ls = await lines('sale', inv.id);
    expect(sum(ls, '2136'), 20);
    expect(sum(ls, '4212'), 0, reason: 'لا خصم مبيعات: الخصم كلّه نقاط');
    expect(sum(ls, '4121', debit: false), 100);
    expect(sum(ls, '2121', debit: false), 12.8);
    final cogs = ls.where((l) => l.code.startsWith('5')).fold<double>(0, (s, l) => s + l.debit);
    expect(cogs, 60, reason: 'تكلفة البضاعة المباعة لا تتأثر');
    final d = ls.fold<double>(0, (s, l) => s + l.debit);
    final c = ls.fold<double>(0, (s, l) => s + l.credit);
    expect((d - c).abs() < 0.001, isTrue, reason: 'متوازن $d vs $c');
    // الرصيد: 1000 − 200 + كسب. 1-أ (قرار المحاسب، المرحلة 3): الأساس الصافي بعد الخصم
    // وقبل الضريبة (80)، لا الإجمالي 92.8 — فالكسب 800 (floor(80×10)) لا 928 (كان round(92.8×10)).
    expect(await balance(cust), 1000 - 200 + 800);
  });

  test('[LOY-R02] بالنسبة وبالنقاط: التحويل والتقريب (النقاط لأعلى، القيمة لأسفل)', () async {
    const t = LoyaltyRedeemTerms(valuePerPoint: 0.1, minBalance: 100, maxPercent: 50, balance: 1000);
    final pct = resolveLoyaltyRedeem(
        spec: const LoyaltyRedeemSpec(LoyaltyRedeemMode.percent, 10), terms: t, net: 100);
    expect((pct.plan!.value, pct.plan!.points), (10.0, 100));
    final pts = resolveLoyaltyRedeem(
        spec: const LoyaltyRedeemSpec(LoyaltyRedeemMode.points, 155), terms: t, net: 100);
    expect((pts.plan!.value, pts.plan!.points), (15.5, 155));
    // 0.07 بقيمة 0.1 للنقطة ⇒ نقطة واحدة (لأعلى) — لا قيمة مجانية.
    final v = resolveLoyaltyRedeem(
        spec: const LoyaltyRedeemSpec(LoyaltyRedeemMode.value, 0.07), terms: t, net: 100);
    expect(v.plan!.points, 1);
    // وبالتنفيذ الفعليّ بنسبة 10%.
    await giveBalance(cust, 1000);
    final r = await sell(customer: cust, redeem: pct.plan!.value);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    expect((await txs(cust, 'redeem')).single.points, -100);
  });

  test('[LOY-R03] السقف 50% (افتراضي) يُرفض ولا أثر؛ وقابلٌ للضبط', () async {
    await giveBalance(cust, 2000);
    final before = await balance(cust);
    final r = await sell(customer: cust, redeem: 60);
    expect(r.isSuccess, isFalse);
    expect(r.errorMessage, contains('50'));
    expect(await balance(cust), before);
    expect(await txs(cust, 'redeem'), isEmpty);
    expect(await q.db.select(q.db.salesInvoices).get(), isEmpty);
    await q.db.setSetting(kLoyaltyMaxRedeemPercentKey, '70');
    expect((await sell(customer: cust, redeem: 60)).isSuccess, isTrue);
  });

  test('[LOY-R04] رصيد غير كافٍ / أقل من الحد الأدنى ⇒ رفض بلا أثر', () async {
    await giveBalance(cust, 150); // 150 نقطة = 15، الحد الأدنى 100
    var r = await sell(customer: cust, redeem: 20); // يحتاج 200 نقطة
    expect(r.isSuccess, isFalse);
    expect(r.errorMessage, contains('لا يكفي'));
    final poor = await q.addCustomer('فقير');
    await giveBalance(poor, 50);
    r = await sell(customer: poor, redeem: 2);
    expect(r.isSuccess, isFalse);
    expect(r.errorMessage, contains('الحدّ الأدنى'));
    expect(await txs(cust, 'redeem'), isEmpty);
    expect(await balance(cust), 150);
  });

  test('[LOY-R05] عميل نقدي أو بلا عميل ⇒ مرفوض', () async {
    final cashId = (await q.db.systemPartyId(kSystemRoleCashCustomer))!;
    for (final c in <int?>[cashId, null]) {
      final r = await sell(customer: c, redeem: 10);
      expect(r.isSuccess, isFalse);
      expect(r.errorMessage, contains('عميل مسجّل'));
    }
  });

  test('[LOY-R06] العميل بلا اتصال ⇒ رسالة عربية واضحة، لا طابور ولا حفظ', () async {
    SyncInterceptor.instance = _ClientInterceptor();
    try {
      await ClientWriteInterceptor.submitSaleOnlineOnly({'customerId': cust, 'items': <dynamic>[]});
      fail('كان يجب أن يرمي');
    } catch (e) {
      expect((e as dynamic).message, loyaltyOnlineOnlyMessage());
      expect((e as dynamic).statusCode, 503);
    }
    expect(await q.db.select(q.db.syncOutbox).get(), isEmpty);
  });

  test('[LOY-R07] المحرّكان يعطيان السطور نفسها (المصنع المستقلّ مقابل autoPostCashSale)', () async {
    await giveBalance(cust, 2000);
    final a = await sell(customer: cust, redeem: 20); // المصنع
    final linesA = await lines('sale', a.invoiceId!);
    // مسار الـAPI/الـDAO: createSalesInvoice مباشرة ثم autoPostCashSale.
    final id = await q.db.createSalesInvoice(
      customerId: cust,
      warehouseId: q.warehouseId,
      userId: admin.id,
      subtotal: 100,
      discount: 20,
      tax: 12.8,
      total: 92.8,
      paid: 92.8,
      paymentMethod: 'cash',
      cashAmount: 92.8,
      cashSafeId: q.cashSafeId,
      loyaltyRedeemValue: 20,
      items: [
        SalesInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: cat.a,
          quantity: 1,
          unitPrice: 100,
          total: 92.8,
          taxRate: const Value(16),
          taxAmount: const Value(12.8),
        ),
      ],
    );
    final linesB = await lines('sale', id);
    for (final code in ['2136', '4212', '4121', '2121']) {
      final debit = code == '2136' || code == '4212';
      expect(sum(linesB, code, debit: debit), sum(linesA, code, debit: debit), reason: code);
    }
    expect(sum(linesB, '2136'), 20);
  });

  test('[LOY-R08] أيّ فشل في الاستبدال يُسقط الفاتورة كلّها (ذرّية)', () async {
    // الرصيد صفر ⇒ createSalesInvoice مباشرةً يرفض داخل المعاملة.
    await expectLater(
      q.db.createSalesInvoice(
        customerId: cust,
        warehouseId: q.warehouseId,
        userId: admin.id,
        subtotal: 100,
        discount: 20,
        tax: 12.8,
        total: 92.8,
        paid: 92.8,
        paymentMethod: 'cash',
        cashSafeId: q.cashSafeId,
        loyaltyRedeemValue: 20,
        items: [
          SalesInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: cat.a, quantity: 1, unitPrice: 100, total: 92.8),
        ],
      ),
      throwsA(isA<LoyaltyException>()),
    );
    expect(await q.db.select(q.db.salesInvoices).get(), isEmpty);
    expect(await q.db.select(q.db.journalEntries).get().then((e) => e.where((x) => x.referenceType == 'sale')), isEmpty);
  });

  test('[LOY-R09] إعادة تطبيق الاستبدال لنفس الفاتورة idempotent', () async {
    await giveBalance(cust, 1000);
    final r = await sell(customer: cust, redeem: 20);
    final inv = (await q.db.getSalesInvoiceById(r.invoiceId!))!;
    final b = await balance(cust);
    await q.db.applyLoyaltyRedeem(
        invoiceId: inv.id, customerId: cust, value: 20, invoiceGlobalId: inv.globalId);
    expect(await balance(cust), b);
    expect(await txs(cust, 'redeem'), hasLength(1));
  });

  test('[LOY-R10] مرتجع جزئي 50%: المال بقدر ما دُفع، والنقاط تعود، والقيد متوازن', () async {
    await giveBalance(cust, 1000);
    final r = await sell(customer: cust, redeem: 20, qty: 2, price: 100);
    // 2×100=200، خصم 20 ⇒ صافٍ 180، ضريبة 28.8، إجمالي 208.8.
    final inv = (await q.db.getSalesInvoiceById(r.invoiceId!))!;
    expect(inv.total, 208.8);
    final before = await balance(cust);
    expect(await q.returnInvoice(cashier, inv.id, {cat.a: 1}), isTrue);
    final back = (await txs(cust, 'reverse_redeem')).single;
    expect(back.points, 100); // نصف الـ200
    expect(before, isNonNegative);
    final ret = await lines('sales_return', inv.id);
    expect(sum(ret, '2136', debit: false), 10); // نصف الـ20
    expect(sum(ret, '4211'), closeTo(100, 0.001)); // 90 صافٍ + 10 نقاط
    final d = ret.fold<double>(0, (s, l) => s + l.debit);
    final c = ret.fold<double>(0, (s, l) => s + l.credit);
    expect((d - c).abs() < 0.001, isTrue);
    // idempotent: نفس المرتجع لا يعيد النقاط مرتين.
    await q.db.reverseLoyaltyForReturn(
        originalInvoiceId: inv.id, customerId: cust, returnAmount: 104.4, returnRef: 'X');
    await q.db.reverseLoyaltyForReturn(
        originalInvoiceId: inv.id, customerId: cust, returnAmount: 104.4, returnRef: 'X');
    expect((await txs(cust, 'reverse_redeem')).where((t) => t.notes!.contains('X')), hasLength(1));
  });

  test('[LOY-R11] إلغاء الفاتورة بعد الاستبدال يعيد كل النقاط ويعكس القيد', () async {
    await giveBalance(cust, 1000);
    final r = await sell(customer: cust, redeem: 20);
    await q.db.voidSalesInvoice(r.invoiceId!, deletedBy: admin.id);
    expect(await balance(cust), 1000, reason: 'الكسب انعكس والمصروف عاد');
    expect((await txs(cust, 'reverse_redeem')).single.points, 200);
    final all = await q.db.customSelect(
        "SELECT a.code AS code, COALESCE(SUM(l.debit - l.credit),0) AS net FROM journal_entry_lines l "
        "JOIN accounts a ON a.id = l.account_id WHERE a.code = '2136' GROUP BY a.code").get();
    expect((all.single.data['net'] as num).toDouble().abs() < 0.001, isTrue,
        reason: 'التزام الولاء يعود إلى صفر بعد الإلغاء');
  });

  test('[LOY-R12] قيد الكسب: مدين 4213 / دائن 2136، والرصيد لا يهبط تحت الصفر', () async {
    final r = await sell(customer: cust, qty: 1, price: 100);
    final earn = await lines('loyalty_earn', r.invoiceId!);
    // 1-أ: الأساس 100 (قبل الضريبة) ⇒ 1000 نقطة × 0.1 = 100 (كان 116 من إجمالي 116).
    expect(sum(earn, '4213'), 100);
    expect(sum(earn, '2136', debit: false), 100);
    for (final t in await txs(cust)) {
      expect(await balance(cust), greaterThanOrEqualTo(0), reason: t.type);
    }
  });
}
