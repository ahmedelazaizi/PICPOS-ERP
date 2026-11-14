// قراءاتُ استبدال نقاط الولاء وفصلُ سطر الخصم في القيود — ملفٌّ مستقلّ (سقفُ
// حجم الملفات). يُعاد تصديرُه من `sale_cost_resolver.dart` (يستورده
// `database.dart` ولا هامشَ فيه) فتراه ملفاتُ الـDAO. الكتابةُ (الدفتر والرصيد)
// في `daos/loyalty_flow_dao.dart`؛ والقواعد الخالصة في
// `domain/models/loyalty_redeem_rules.dart`.
import 'dart:async';

import 'package:drift/drift.dart';

import '../../core/logging/diagnostic_logger.dart';
import '../../core/utils/financial_utils.dart';
import '../../domain/entities/accounting_entities.dart';
import '../../domain/models/loyalty_redeem_rules.dart';
import 'database.dart';
import 'sync_interceptor.dart';

extension LoyaltyRedeemLedger on AppDatabase {
  /// شروطُ الاستبدال لعميلٍ (برنامجٌ نشط + رصيد + سقف النسبة من الإعدادات)،
  /// أو `null` بلا برنامجٍ نشط. للمعاينة في POS وللتحقق في الخادم.
  Future<LoyaltyRedeemTerms?> loyaltyRedeemTermsFor(int customerId) async {
    final p = await activeLoyaltyProgramOrdered();
    if (p == null) return null;
    final raw = await getSettingValue(kLoyaltyMaxRedeemPercentKey);
    final bal = await (select(customerLoyaltyPoints)
          ..where((c) => c.customerId.equals(customerId) & c.programId.equals(p.id)))
        .getSingleOrNull();
    return LoyaltyRedeemTerms(
      valuePerPoint: p.redemptionRate,
      minBalance: p.minRedeemPoints,
      maxPercent: double.tryParse(raw ?? '') ?? kLoyaltyDefaultMaxRedeemPercent,
      balance: bal?.currentBalance ?? 0,
    );
  }

  /// فحصٌ مبكّرٌ لمُنسِّق البيع: رسالةُ رفضٍ عربيّةٌ أو `null`. [net] = صافي
  /// الفاتورة قبل الضريبة بعد الخصم اليدويّ. في وضع العميل يُفحَص العميلُ فقط
  /// والخادمُ هو المرجع (نسخةُ الأرصدة المحلّية قد تتأخّر).
  Future<String?> loyaltyRedeemDenial({
    required int? customerId,
    required double value,
    required double net,
  }) async {
    if (value <= 0) return null;
    if (customerId == null || await isCashCustomer(customerId)) {
      return loyaltyNeedsCustomerMessage();
    }
    if (SyncInterceptor.isClientMode) return null;
    final terms = await loyaltyRedeemTermsFor(customerId);
    if (terms == null) return loyaltyNoProgramMessage();
    return resolveLoyaltyRedeem(
      spec: LoyaltyRedeemSpec(LoyaltyRedeemMode.value, value),
      terms: terms,
      net: net,
    ).error;
  }

  /// قيمةُ خصم النقاط المطبَّق على فاتورةٍ (0 إن لم تُستبدل نقاط) — يقرؤها
  /// محرّكا القيود لفصل سطر الخصم.
  Future<double> loyaltyRedeemValueForInvoice(int invoiceId) async {
    final rows = await (select(loyaltyTransactions)
          ..where((t) => t.saleId.equals(invoiceId) & t.type.equals('redeem')))
        .get();
    return FinancialUtils.round(
        rows.fold<double>(0, (s, r) => s + loyaltyValueFromNote(r.notes)));
  }

  /// نقاطُ/قيمةُ الاستبدال على فاتورةٍ وما أُعيد منها بمرتجعٍ أو إلغاء.
  Future<({int points, double value, int retPoints, double retValue, int? customerId, int? programId})>
  loyaltyRedeemState(int invoiceId) async {
    final rows = await (select(loyaltyTransactions)
          ..where((t) =>
              t.saleId.equals(invoiceId) &
              t.type.isIn(const ['redeem', 'reverse_redeem'])))
        .get();
    var pts = 0, retPts = 0;
    var val = 0.0, retVal = 0.0;
    int? customer, program;
    for (final r in rows) {
      final v = loyaltyValueFromNote(r.notes);
      if (r.type == 'redeem') {
        pts += r.points.abs();
        val += v;
        customer = r.customerId;
        program = r.programId;
      } else {
        retPts += r.points;
        retVal += v;
      }
    }
    return (
      points: pts,
      value: FinancialUtils.round(val),
      retPoints: retPts,
      retValue: FinancialUtils.round(retVal),
      customerId: customer,
      programId: program,
    );
  }

  /// سطورُ الخصم المدينة في قيد بيعٍ (مسارُ `autoPostCashSale/CreditSale`):
  /// الخصمُ اليدويّ على «خصم المبيعات» وجزءُ النقاط على «التزام الولاء»
  /// (`splitSalesDiscountLegs` — نفسُ ما يفعله المصنعُ المستقلّ). إن لم يُربط
  /// حسابُ الالتزام يعود كلُّ الخصم إلى «خصم المبيعات» مع تحذير (لا تتعطّل البيعة).
  Future<List<JournalLine>> saleDiscountLines({
    required int saleId,
    required double discountLeg,
    required Account? discountAccount,
  }) async {
    if (discountLeg <= 0 || discountAccount == null) return const [];
    final split = splitSalesDiscountLegs(
        discountLeg, await loyaltyRedeemValueForInvoice(saleId));
    var salesPart = split.salesDiscount;
    var loyaltyPart = split.loyalty;
    final liability = loyaltyPart > 0
        ? await accountingDao.getLeafAccountByPurpose('loyalty_liability')
        : null;
    if (loyaltyPart > 0 && liability == null) {
      unawaited(DiagnosticLogger.log('AUTOPOST-WARN',
          'sale #$saleId: loyalty_liability UNMAPPED — points discount $loyaltyPart booked to sales discount.'));
      salesPart = discountLeg;
      loyaltyPart = 0;
    }
    return [
      if (salesPart > 0)
        JournalLine(
            accountId: discountAccount.id,
            debit: salesPart,
            description: 'خصم مبيعات'),
      if (loyaltyPart > 0)
        JournalLine(
            accountId: liability!.id,
            debit: loyaltyPart,
            description: 'خصم نقاط ولاء (التزام الولاء)'),
    ];
  }

  /// حصّةُ مرتجعٍ من النقاط المصروفة (نقاطٌ وقيمة) — تُحسب بالدالة الخالصة
  /// نفسِها لقيد المرتجع ولحركة الدفتر فيتطابقان.
  Future<({int points, double value})> loyaltyRedeemShareForReturn(
    int invoiceId,
    double invoiceTotal,
    double returnAmount,
  ) async {
    final st = await loyaltyRedeemState(invoiceId);
    return loyaltyRedeemReturnShare(
      redeemedPoints: st.points,
      redeemedValue: st.value,
      returnedPoints: st.retPoints,
      returnedValue: st.retValue,
      returnAmount: returnAmount,
      invoiceTotal: invoiceTotal,
    );
  }
}
