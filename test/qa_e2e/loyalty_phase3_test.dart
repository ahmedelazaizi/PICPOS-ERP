// LOYALTY PHASE 3 — قرارات المحاسب المعتمدة (المذكّرة 1-أ/1-ب/1-هـ/1-و + التقارير)،
// بلا تغيير بنية: أنواعُ حركات الدفتر + ملاحظات + إعدادات.
//   LOY-BASE      أساسُ الكسب: صافي بعد الخصم وقبل الضريبة، بلا توصيل وبلا الجزء
//                 المسدَّد بالنقاط، floor، وعكسٌ متماثل.
//   LOY-PEND      الآجل: earn_pending لا يُستبدل، ويتحرّر بالسداد الكامل، ويُلغى.
//   LOY-EXP       الانتهاء 12 شهراً FIFO، idempotent، إعدادٌ، تحذير، لا عميل.
//   LOY-RET-SHORT مرتجعٌ بعد صرف النقاط: قيمةُ العجز تُخصم من الرد.
//   LOY-RPT       كشفُ عميل + ملخّص + مطابقةُ الالتزام مع حساب 2136.
// قاعدة حقيقية + نفس المنسّق ومستودع المرتجعات اللذَين يستعملهما POS.
@Tags(['qa', 'p0'])
library;

import 'package:drift/drift.dart' show BooleanExpressionOperators, OrderingTerm, Value, Variable;
import 'package:picpos_erp/data/database/loyalty_redeem_ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/loyalty_points_ledger.dart';
import 'package:picpos_erp/data/database/loyalty_points_reports.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/domain/models/loyalty_points_rules.dart';
import 'package:picpos_erp/domain/models/sales_return_refund_split.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart' show SaleRequest;
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/loyalty_expiry_job.dart';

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
                ..where((t) => t.customerId.equals(c))
                ..orderBy([(t) => OrderingTerm.asc(t.id)]))
              .get())
          .where((t) => type == null || t.type == type)
          .toList();

  Future<void> adjust(int c, int points) =>
      q.db.adjustLoyaltyPointsManual(customerId: c, programId: pid, points: points);

  Future<SaleResult> sell({
    int? customer,
    double redeem = 0,
    double qty = 1,
    double price = 100,
    bool tax = true,
    String method = 'cash',
  }) {
    final net = qty * price - redeem;
    final grand = double.parse((tax ? net * 1.16 : net).toStringAsFixed(3));
    final paid = method == 'cash' ? grand : 0.0;
    return q.w.sales.completeSalesTransaction(SaleRequest(
      items: [q.line(cat.a, qty, price)],
      customerId: customer,
      warehouseId: q.warehouseId,
      userId: cashier.id,
      paymentMethod: method,
      paidAmount: paid,
      cashAmount: method == 'cash' ? paid : null,
      cashSafeId: q.cashSafeId,
      taxEnabled: tax,
      taxPercent: 16,
      loyaltyRedeemValue: redeem,
    ));
  }

  Future<int> sellOk({
    int? customer,
    double redeem = 0,
    double qty = 1,
    double price = 100,
    bool tax = true,
    String method = 'cash',
  }) async {
    final r = await sell(
        customer: customer ?? cust,
        redeem: redeem,
        qty: qty,
        price: price,
        tax: tax,
        method: method);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    return r.invoiceId!;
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

  /// ميزانُ المراجعة العامّ متوازنٌ دائماً (محرّكا القيود لم يختلّ توازنُهما).
  Future<void> expectBooksBalanced() async {
    final r = await q.db.customSelect(
        'SELECT COALESCE(SUM(l.debit),0) AS d, COALESCE(SUM(l.credit),0) AS c '
        'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id '
        'WHERE e.is_deleted = 0').getSingle();
    expect((r.data['d'] as num).toDouble(),
        closeTo((r.data['c'] as num).toDouble(), 0.001),
        reason: 'مجموع المدين ≠ الدائن في الأستاذ');
  }

  Future<double> acct(String code) => q.db.loyaltyLedgerAccountBalance(code);

  /// يُعيد تاريخ حركة الكسب لفاتورةٍ (لاختبار الانتهاء بلا انتظار 12 شهراً).
  Future<void> backdateEarn(int invoiceId, DateTime when) async {
    await (q.db.update(q.db.loyaltyTransactions)
          ..where((t) => t.saleId.equals(invoiceId) & t.type.isIn(const ['earn', 'earn_pending', 'pending_release'])))
        .write(LoyaltyTransactionsCompanion(createdAt: Value(when)));
  }

  setUp(() async {
    q = await QaWorld.create();
    await q.db.ensureAccountPurposeConfiguration();
    cat = await q.seedCatalog();
    cashier = await q.user(QaRole.cashier);
    await q.grant(cashier, PermissionCodes.posPaymentCredit);
    admin = await q.user(QaRole.admin);
    await q.grant(cashier, PermissionCodes.posDiscount);
    await q.grant(cashier, PermissionCodes.posPriceEdit);
    // الاختبارات عن نقاط الولاء لا الصلاحيات: دور «كاشير» الافتراضي بيعٌ فقط.
    await q.grant(cashier, PermissionCodes.posReturn);
    await q.grant(admin, PermissionCodes.voidPaidInvoice);
    await q.openShift(cashier, opening: 100);
    cust = await q.addCustomer('عميل ولاء', creditLimit: 1000000);
    pid = await program();
  });
  tearDown(() async {
    SyncInterceptor.instance = null;
    await q.dispose();
  });

  // ═════════════════════════════ LOY-BASE ═════════════════════════════
  group('[LOY-BASE] أساس الكسب (1-أ)', () {
    test('[LOY-BASE-1] فاتورة 116 شاملة 16% على صافٍ 100، معدل 10 ⇒ 1000 نقطة لا 1160', () async {
      final id = await sellOk(); // 100 + 16%
      final inv = (await q.db.getSalesInvoiceById(id))!;
      expect(inv.total, 116);
      expect(inv.tax, 16);
      final e = (await txs(cust, 'earn')).single;
      expect(e.points, 1000, reason: 'الأساس 100 × 10، لا 116 × 10 = 1160');
      expect(await balance(cust), 1000);
      final earn = await lines('loyalty_earn', id);
      expect(sum(earn, '4213'), 100, reason: 'التأجيل من الأساس نفسه (1000 × 0.1)');
      expect(sum(earn, '2136', debit: false), 100);
      await expectBooksBalanced();
    });

    test('[LOY-BASE-2] floor: 9.99 × 10 = 99.9 ⇒ 99، و0.99 × 1 ⇒ 0', () async {
      final id = await sellOk(price: 9.99, tax: false); // 9.99 × 10 = 99.9
      expect(loyaltyEarnPoints(99.9, 0.1), 9);
      expect((await txs(cust, 'earn')).single.points, 99);
      expect(await balance(cust), 99);
      expect(id, isPositive);
      expect(loyaltyEarnPoints(0.99, 1), 0);
      expect(loyaltyEarnPoints(9.99, 0.1), 0);
    });

    test('[LOY-BASE-3] الجزء المسدَّد بالنقاط لا يكسب: صافٍ 80 ⇒ 800 (لا 1000 ولا 928)', () async {
      await adjust(cust, 1000);
      final id = await sellOk(redeem: 20); // 100 − 20 = 80 + 12.8 ضريبة = 92.8
      final inv = (await q.db.getSalesInvoiceById(id))!;
      expect(inv.total, 92.8);
      expect((await txs(cust, 'earn')).single.points, 800);
    });

    test('[LOY-BASE-4] رسوم التوصيل لا تكسب: صافٍ 100 + توصيل 10 + ضريبة 16 ⇒ 1000', () async {
      final id = await q.db.createSalesInvoice(
        customerId: cust,
        warehouseId: q.warehouseId,
        userId: cashier.id,
        subtotal: 100,
        discount: 0,
        tax: 16,
        deliveryFee: 10,
        total: 126,
        paid: 126,
        paymentMethod: 'cash',
        cashAmount: 126,
        cashSafeId: q.cashSafeId,
        items: [
          SalesInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: cat.a, quantity: 1, unitPrice: 100, total: 116,
              taxRate: const Value(16), taxAmount: const Value(16)),
        ],
      );
      expect((await txs(cust, 'earn')).single.points, 1000);
      expect(id, isPositive);
    });

    test('[LOY-BASE-5] العكس متماثل: مرتجع كامل يعكس 1000، وجزئي 50% يعكس 500', () async {
      final a = await sellOk(qty: 2); // 200 + 32 = 232 ⇒ 2000
      expect(await balance(cust), 2000);
      expect(await q.returnInvoice(cashier, a, {cat.a: 1}), isTrue);
      expect(await balance(cust), 1000, reason: 'نصف الفاتورة ⇒ 1000 مقابل 116 من 232');
      expect((await txs(cust, 'reverse')).single.points, -1000);
      expect(await q.returnInvoice(cashier, a, {cat.a: 1}, full: true), isTrue);
      expect(await balance(cust), 0, reason: 'الكامل يعكس كل المتبقّي');
      // صافي حركات الفاتورة صفر = تماثل الكسب والعكس.
      final net = (await txs(cust)).where((t) => t.saleId == a).fold<int>(0, (s, t) => s + t.points);
      expect(net, 0);
      await expectBooksBalanced();
    });
  });

  // ═════════════════════════════ LOY-PEND ═════════════════════════════
  group('[LOY-PEND] البيع الآجل (1-ب)', () {
    test('[LOY-PEND-1] آجل 200 ⇒ 2000 معلّقة، الرصيد المتاح صفر، والقيد مؤجَّل كاملاً', () async {
      final id = await sellOk(qty: 2, tax: false, method: 'credit');
      final pend = (await txs(cust, 'earn_pending')).single;
      expect(pend.points, 2000);
      expect(await txs(cust, 'earn'), isEmpty);
      expect(await balance(cust), 0, reason: 'المعلّق لا يدخل المتاح');
      expect(await q.db.loyaltyPendingForCustomer(cust), 2000);
      final earn = await lines('loyalty_earn', id);
      expect(sum(earn, '4213'), 200, reason: 'الالتزام يشمل المعلّق (المذكّرة)');
      final card = (await q.db.loyaltyCardInfo(cust))!;
      expect((card.available, card.pending), (0, 2000));
      await expectBooksBalanced();
    });

    test('[LOY-PEND-2] المعلّق لا يُستبدل: متاح 200 + معلّق 2000 ⇒ خصم 25 (250 نقطة) مرفوض، 20 مقبول',
        () async {
      await sellOk(qty: 2, tax: false, method: 'credit');
      await adjust(cust, 200);
      final terms = (await q.db.loyaltyRedeemTermsFor(cust))!;
      expect(terms.balance, 200, reason: 'المتاح فقط');
      final denied = await sell(customer: cust, redeem: 25, qty: 1, price: 100, tax: false);
      expect(denied.isSuccess, isFalse);
      expect(await txs(cust, 'redeem'), isEmpty);
      final ok = await sell(customer: cust, redeem: 20, qty: 1, price: 100, tax: false);
      expect(ok.isSuccess, isTrue, reason: ok.errorMessage);
      expect((await txs(cust, 'redeem')).single.points, -200);
    });

    test('[LOY-PEND-3] دفعة جزئية لا تحرّر؛ السداد الكامل يحرّر 2000 مرّةً واحدة (idempotent)', () async {
      final id = await sellOk(qty: 2, tax: false, method: 'credit');
      await q.db.addSalesPayment(
          invoiceId: id, amount: 100, safeId: q.cashSafeId, userId: cashier.id);
      expect(await balance(cust), 0, reason: 'جزئي: ما زالت معلّقة');
      expect(await txs(cust, 'pending_release'), isEmpty);
      await q.db.addSalesPayment(
          invoiceId: id, amount: 100, safeId: q.cashSafeId, userId: cashier.id);
      expect(await balance(cust), 2000);
      expect(await q.db.loyaltyPendingForCustomer(cust), 0);
      final rel = (await txs(cust, 'pending_release')).single;
      expect(rel.points, 2000);
      // إعادة التحرير والمسح الاحتياطي لا يكرّران.
      expect(await q.db.releasePendingLoyaltyIfSettled(id), 0);
      expect(await q.db.releaseAllSettledPendingLoyalty(), 0);
      expect(await txs(cust, 'pending_release'), hasLength(1));
      expect(await balance(cust), 2000);
      // أصبحت قابلةً للاستبدال.
      expect((await q.db.loyaltyRedeemTermsFor(cust))!.balance, 2000);
      await expectBooksBalanced();
    });

    test('[LOY-PEND-4] إلغاء الآجل قبل السداد يلغي المعلّق ويعكس القيد (2136 = 0)', () async {
      final id = await sellOk(qty: 2, tax: false, method: 'credit');
      await q.db.voidSalesInvoice(id, deletedBy: admin.id);
      expect(await q.db.loyaltyPendingForCustomer(cust), 0);
      expect(await balance(cust), 0);
      expect((await txs(cust, 'pending_cancel')).single.points, -2000);
      expect((await acct('2136')).abs(), lessThan(0.001));
      // إعادة الإلغاء لا تكرّر.
      await q.db.reverseLoyaltyForInvoiceVoid(id);
      expect(await txs(cust, 'pending_cancel'), hasLength(1));
      await expectBooksBalanced();
    });

    test('[LOY-PEND-5] مرتجع نصف فاتورةٍ آجلة معلّقة يلغي نصف المعلّق (1000) بلا مساس بالمتاح', () async {
      final id = await sellOk(qty: 2, tax: false, method: 'credit');
      await adjust(cust, 50);
      expect(await q.returnInvoice(cashier, id, {cat.a: 1}), isTrue);
      expect(await q.db.loyaltyPendingForCustomer(cust), 1000);
      expect(await balance(cust), 50);
      expect((await txs(cust, 'pending_cancel')).single.points, -1000);
    });

    test('[LOY-PEND-6] آجل 200 رُدّ نصفه وسُدّد الباقي 100 ⇒ مسدَّدة، فتتحرّر الألف المتبقية', () async {
      final id = await sellOk(qty: 2, tax: false, method: 'credit');
      expect(await q.returnInvoice(cashier, id, {cat.a: 1}), isTrue);
      await q.db.addSalesPayment(
          invoiceId: id, amount: 60, safeId: q.cashSafeId, userId: cashier.id);
      expect(await balance(cust), 0, reason: 'بقي 40');
      await q.db.addSalesPayment(
          invoiceId: id, amount: 40, safeId: q.cashSafeId, userId: cashier.id);
      expect(await balance(cust), 1000);
      expect(await q.db.loyaltyPendingForCustomer(cust), 0);
      await expectBooksBalanced();
    });
  });

  // ═════════════════════════════ LOY-EXP ═════════════════════════════
  group('[LOY-EXP] انتهاء الصلاحية (1-هـ)', () {
    test('[LOY-EXP-1] نقاط عمرها 13 شهراً ⇒ expire وقيد 2136/415، والمهمة المكرّرة لا تضيف', () async {
      final id = await sellOk(tax: false); // 1000 نقطة، قيمة 100
      final now = DateTime.now();
      await backdateEarn(id, loyaltyAddMonths(now, -13));
      expect(await q.db.loyaltyExpiryMonths(), 12, reason: 'الافتراضي 12');
      final r1 = await q.db.runLoyaltyExpiry(now: now);
      expect((r1.lots, r1.points, r1.value), (1, 1000, 100.0));
      expect(await balance(cust), 0);
      final ex = (await txs(cust, 'expire')).single;
      expect(ex.points, -1000);
      expect(ex.globalId, startsWith('loy-exp-'));
      final je = await lines('loyalty_expire', ex.id);
      expect(sum(je, '2136'), 100);
      expect(sum(je, '415', debit: false), 100, reason: 'إيراد نقاط ولاء منتهية');
      final liab = await acct('2136');
      expect(liab.abs(), lessThan(0.001), reason: 'الالتزام فُرّغ بالانتهاء');
      // idempotent: تشغيلتان إضافيتان + المجدوِل.
      final r2 = await q.db.runLoyaltyExpiry(now: now);
      final r3 = await LoyaltyExpiryJob.tick(q.db, now: now);
      expect((r2.lots, r3.lots), (0, 0));
      expect(await txs(cust, 'expire'), hasLength(1));
      expect(await q.db.select(q.db.journalEntries).get().then(
              (e) => e.where((x) => x.referenceType == 'loyalty_expire')),
          hasLength(1));
      await expectBooksBalanced();
    });

    test('[LOY-EXP-2] FIFO: الاستهلاك يأكل الأقدم أوّلاً، فينتهي المتبقّي منه فقط', () async {
      final a = await sellOk(tax: false); // 1000
      final b = await sellOk(tax: false, price: 50); // 500
      final now = DateTime.now();
      await backdateEarn(a, loyaltyAddMonths(now, -13));
      await backdateEarn(b, loyaltyAddMonths(now, -1));
      await adjust(cust, -300); // يستهلك من الدفعة الأقدم
      final r = await q.db.runLoyaltyExpiry(now: now);
      expect(r.points, 700, reason: '1000 − 300 مصروفة من الأقدم');
      expect(await balance(cust), 500, reason: 'دفعة 500 لم تنتهِ');
      final lots = await q.db.loyaltyLotsFor(cust);
      expect(lots.where((l) => l.remaining > 0).map((l) => l.remaining), [500]);
    });

    test('[LOY-EXP-3] إعداد المدة: 0 = لا تنتهي، 6 أشهر تُنهي ما عمره 7 أشهر', () async {
      final a = await sellOk(tax: false);
      final now = DateTime.now();
      await backdateEarn(a, loyaltyAddMonths(now, -7));
      await q.db.setSetting(kLoyaltyExpiryMonthsKey, '0');
      expect((await q.db.runLoyaltyExpiry(now: now)).lots, 0);
      expect(await balance(cust), 1000);
      await q.db.setSetting(kLoyaltyExpiryMonthsKey, '6');
      expect((await q.db.runLoyaltyExpiry(now: now)).points, 1000);
      expect(await balance(cust), 0);
    });

    test('[LOY-EXP-4] تحذير بطاقة POS: ما ينتهي خلال 30 يوماً فقط', () async {
      final a = await sellOk(tax: false); // 1000: يُعاد تأريخها إلى −11.5 شهراً ⇒ تنتهي بعد ~15 يوماً
      await sellOk(tax: false, price: 50); // 500 حديثة
      final now = DateTime.now();
      await backdateEarn(a, loyaltyAddMonths(now, -12).add(const Duration(days: 15)));
      final card = (await q.db.loyaltyCardInfo(cust, now: now))!;
      expect(card.expiringSoon, 1000);
      expect(card.available, 1500);
      expect(card.nextExpiry, isNotNull);
      await q.db.setSetting(kLoyaltyExpiryMonthsKey, '0');
      expect((await q.db.loyaltyCardInfo(cust, now: now))!.expiringSoon, 0);
    });

    test('[LOY-EXP-5] جهازُ عميلٍ لا يُنهي نقاطاً أبداً', () async {
      final a = await sellOk(tax: false);
      final now = DateTime.now();
      await backdateEarn(a, loyaltyAddMonths(now, -13));
      SyncInterceptor.instance = _ClientInterceptor();
      final r = await q.db.runLoyaltyExpiry(now: now);
      expect(r.lots, 0);
      SyncInterceptor.instance = null;
      expect(await txs(cust, 'expire'), isEmpty);
      expect(await balance(cust), 1000);
    });

    test('[LOY-EXP-6] المعلّق لا ينتهي قبل أن يتحرّر؛ وعند التحرير تبدأ مدّته من التحرير', () async {
      final id = await sellOk(qty: 2, tax: false, method: 'credit');
      final now = DateTime.now();
      await backdateEarn(id, loyaltyAddMonths(now, -20));
      expect((await q.db.runLoyaltyExpiry(now: now)).lots, 0);
      expect(await q.db.loyaltyPendingForCustomer(cust), 2000);
      await q.db.addSalesPayment(
          invoiceId: id, amount: 200, safeId: q.cashSafeId, userId: cashier.id);
      expect(await balance(cust), 2000);
      expect((await q.db.runLoyaltyExpiry(now: now)).lots, 0,
          reason: 'دفعة التحرير حديثة (اليوم)');
    });
  });

  // ═══════════════════════════ LOY-RET-SHORT ═══════════════════════════
  group('[LOY-RET-SHORT] مرتجع بعد صرف النقاط (1-و)', () {
    /// فاتورة A نقداً 100 (1000 نقطة بقيمة 100)، ثم يُستنزف الرصيد إلى [left].
    Future<int> earnedThenSpent(int left) async {
      final a = await sellOk(tax: false); // 1000
      final b = await sellOk(redeem: 20, qty: 2, price: 100, tax: false); // −200 +1800
      expect(b, isPositive);
      final bal = await balance(cust);
      await adjust(cust, -(bal - left));
      expect(await balance(cust), left);
      return a;
    }

    Future<double> cashPaidOut(String voucherLike) async {
      final r = await q.db.customSelect(
          "SELECT COALESCE(SUM(amount),0) AS v FROM safe_transactions "
          "WHERE category = 'sales_return' AND transaction_type = 'payment' AND voucher_number LIKE '$voucherLike%'")
          .getSingle();
      return (r.data['v'] as num).toDouble();
    }

    test('[LOY-RET-SHORT-1] كسب 1000، رصيد 200، مرتجع كامل 100 ⇒ عجز 800 نقطة = 80 تُخصم، الرد 20', () async {
      final a = await earnedThenSpent(200);
      final preview = await q.db.loyaltyReturnShortfall(
          originalInvoiceId: a, returnAmount: 100, isFull: true);
      expect((preview.points, preview.value), (800, 80.0));
      expect(await q.returnInvoice(cashier, a, {cat.a: 1}, full: true), isTrue);
      // الدفتر: عُكس 200 فقط، والعجز وقيمته في الملاحظة.
      final rev = (await txs(cust, 'reverse')).single;
      expect(rev.points, -200);
      expect(rev.notes, contains('عجز 800'));
      final sf = loyaltyShortfallFromNote(rev.notes)!;
      expect((sf.points, sf.value), (800, 80.0));
      expect(await balance(cust), 0);
      // الرد: 100 − 80 = 20 نقداً (لا 100).
      expect(await cashPaidOut('SRET'), closeTo(20, 0.001));
      // القيد: مدين مردودات 100 / دائن نقد 20 + دائن 4213 بقيمة العجز 80.
      final je = await lines('sales_return', a);
      expect(sum(je, '4211') + sum(je, '4212'), closeTo(100, 0.001));
      expect(sum(je, '4213', debit: false), closeTo(80, 0.001), reason: 'قيمة العجز المخصومة');
      final revId = (await txs(cust, 'reverse')).single.id;
      final rev2 = await lines('loyalty_earn_reversal', revId);
      expect(sum(rev2, '2136'), closeTo(20, 0.001), reason: 'عكس تأجيل ما عُكس فعلاً (200 نقطة)');
      expect(sum(rev2, '4213', debit: false), closeTo(20, 0.001));
      final d = je.fold<double>(0, (s, l) => s + l.debit);
      final c = je.fold<double>(0, (s, l) => s + l.credit);
      expect(d, closeTo(c, 0.001), reason: 'قيد المرتجع متوازن');
      await expectBooksBalanced();
    });

    test('[LOY-RET-SHORT-2] مرتجع جزئي 40% ⇒ 400 مطلوبة، رصيد 200 ⇒ عجز 200 = 20، الرد 40 − 20', () async {
      final a = await earnedThenSpent(200);
      expect(await q.returnInvoice(cashier, a, {cat.a: 0.4}), isTrue);
      final rev = (await txs(cust, 'reverse')).single;
      expect(rev.points, -200);
      expect(loyaltyShortfallFromNote(rev.notes)!.value, 20.0);
      expect(await cashPaidOut('SRET'), closeTo(20, 0.001));
    });

    test('[LOY-RET-SHORT-3] رصيد كافٍ ⇒ لا عجز ولا خصم والرد كاملاً', () async {
      final a = await sellOk(tax: false);
      final preview = await q.db.loyaltyReturnShortfall(
          originalInvoiceId: a, returnAmount: 100, isFull: true);
      expect(preview.points, 0);
      expect(await q.returnInvoice(cashier, a, {cat.a: 1}, full: true), isTrue);
      expect((await txs(cust, 'reverse')).single.points, -1000);
      expect(loyaltyShortfallFromNote((await txs(cust, 'reverse')).single.notes), isNull);
      expect(await cashPaidOut('SRET'), closeTo(100, 0.001));
    });

    test('[LOY-RET-SHORT-4] وضع العميل: لا معاينة ولا خصم (الخادمُ مرجعُ الرصيد)', () async {
      final a = await earnedThenSpent(200);
      SyncInterceptor.instance = _ClientInterceptor();
      final p = await q.db.loyaltyReturnShortfall(
          originalInvoiceId: a, returnAmount: 100, isFull: true);
      SyncInterceptor.instance = null;
      expect(p.points, 0);
    });

    test('[LOY-RET-SHORT-5] خصمُ العجز نقداً ثم بنكاً ثم ذمّة، والباقي يبقى غيرَ مغطّى', () {
      final r = applyLoyaltyShortfallToRefund(cash: 30, bank: 20, ar: 10, shortfallValue: 45);
      expect((r.cash, r.bank, r.ar, r.deducted, r.uncovered), (0.0, 5.0, 10.0, 45.0, 0.0));
      final big = applyLoyaltyShortfallToRefund(cash: 10, bank: 0, ar: 0, shortfallValue: 25);
      expect((big.cash, big.deducted, big.uncovered), (0.0, 10.0, 15.0));
      const split = SalesReturnRefundSplit(
          arRefund: 0, cashRefund: 100, bankRefund: 0, actualRefundToPay: 100);
      final w = split.withLoyaltyShortfall(80);
      expect((w.split.cashRefund, w.split.actualRefundToPay, w.deducted), (20.0, 20.0, 80.0));
      expect(identical(split.withLoyaltyShortfall(0).split, split), isTrue);
    });
  });

  // ═════════════════════════════ LOY-RPT ═════════════════════════════
  group('[LOY-RPT] تقارير الولاء', () {
    test('[LOY-RPT-1] كشف عميل: افتتاحي + مكتسب − مستبدَل − منتهٍ − معكوس ± معدَّل = ختاميّ = الرصيد', () async {
      final now = DateTime.now();
      final a = await sellOk(tax: false); // +1000
      await backdateEarn(a, loyaltyAddMonths(now, -13));
      await adjust(cust, 40); // +40 (حديثة)
      final b = await sellOk(tax: false, price: 50); // +500
      await q.db.runLoyaltyExpiry(now: now); // −1000
      await sellOk(redeem: 5, price: 100, tax: false); // −50 +950
      expect(await q.returnInvoice(cashier, b, {cat.a: 1}, full: true), isTrue); // −500
      final st = await q.db.loyaltyCustomerStatement(cust);
      expect(st.opening, 0);
      expect(st.earned, 1000 + 500 + 950);
      expect(st.expired, 1000);
      expect(st.redeemed, 50);
      expect(st.reversed, 500);
      expect(st.adjusted, 40);
      expect(st.closing, await balance(cust),
          reason: st.rows.map((r) => '${r.type}:${r.points}->${r.balanceAfter}').join(' | '));
      expect(st.balances, isTrue);
      expect(st.pendingAtEnd, 0);
      // فترة تبدأ بعد الانتهاء: الافتتاحي = الرصيد قبلها.
      final from = DateTime.now().add(const Duration(minutes: 1));
      final st2 = await q.db.loyaltyCustomerStatement(cust, from: from);
      expect(st2.opening, st.closing, reason: 'لا حركات بعد from');
      expect(st2.rows, isEmpty);
      expect(st.toCsv(), contains('closing'));
    });

    test('[LOY-RPT-2] كشف عميل فيه معلّق: يظهر منفصلاً ولا يدخل الختاميّ', () async {
      await sellOk(qty: 2, tax: false, method: 'credit'); // 2000 معلّقة
      await sellOk(tax: false); // 1000 متاحة
      final st = await q.db.loyaltyCustomerStatement(cust);
      expect(st.pendingAtEnd, 2000);
      expect(st.pendingEarned, 2000);
      expect(st.closing, 1000);
      expect(st.balances, isTrue);
    });

    test('[LOY-RPT-3] مطابقة: Σ النقاط القائمة × القيمة = رصيد 2136 بعد كسب/استبدال/مرتجع/انتهاء/معلّق',
        () async {
      final now = DateTime.now();
      final a = await sellOk(tax: false); // 1000 ⇒ 100
      final c2 = await q.addCustomer('عميل ثانٍ', creditLimit: 1000000);
      await sellOk(customer: c2, qty: 3, tax: false, method: 'credit'); // 3000 معلّقة ⇒ 300
      await adjust(cust, 0 + 1); // تعديل صغير يُخرج الفرق المشروع
      await backdateEarn(a, loyaltyAddMonths(now, -13));
      await q.db.runLoyaltyExpiry(now: now); // 1000 منتهية (+1 تعديل لا تنتهي: حديثة)
      final x = await sellOk(qty: 2, tax: false); // +2000 ⇒ 200
      await sellOk(redeem: 10, tax: false); // −100 ⇒ −10، +900 ⇒ 90
      expect(await q.returnInvoice(cashier, x, {cat.a: 1}), isTrue); // −1000
      final s = await q.db.loyaltySummaryReport();
      expect(s.pendingOutstanding, 3000);
      expect(s.issued, 1000 + 3000 + 2000 + 900);
      expect(s.expired, 1000);
      expect(s.redeemed, 100);
      expect(s.reversed, 1000);
      expect(s.adjustPointsNet, 1);
      // الفرق المشروع الوحيد: نقطة التعديل اليدوي (بلا قيد في 2136) = 0.1.
      expect(s.difference, closeTo(0.1, 0.0005),
          reason: 'liability ${s.liabilityValue} ≠ ledger ${s.ledgerBalance}');
      expect(s.liabilityValue - s.adjustPointsNet * s.valuePerPoint,
          closeTo(s.ledgerBalance, 0.0005));
      expect(s.toCsv(), contains('liability_value'));
      // الفرق صفرٌ تماماً بلا أيّ تعديل يدوي:
      await adjust(cust, -1);
      final s2 = await q.db.loyaltySummaryReport();
      expect(s2.difference.abs(), lessThan(0.0005),
          reason: 'Σ outstanding × rate == رصيد 2136');
      await expectBooksBalanced();
    });
  });
}
