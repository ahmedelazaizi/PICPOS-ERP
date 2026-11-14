// مزوّدات الولاء للواجهة (المرحلة 3): معاينةُ خصم عجز النقاط من رد المرتجع
// (1-و)، وبطاقةُ العميل في POS (متاح/معلّق/ينتهي قريباً)، والتقارير. تمرّ
// الواجهةُ من هنا لأنّ حارس presentation_db_import_guard يمنع استيراد
// data/database مباشرةً.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/loyalty_points_ledger.dart';
import '../database/loyalty_points_reports.dart';
import 'providers.dart';

// الواجهةُ لا تستورد data/database مباشرةً (الحارس) — الأنواعُ تمرّ من هنا.
export '../database/loyalty_points_ledger.dart'
    show LoyaltyCardInfo, LoyaltyExpiryResult, LoyaltyPointsLedger;
export '../database/loyalty_points_reports.dart'
    show
        LoyaltyPointsReports,
        LoyaltyStatement,
        LoyaltyStatementRow,
        LoyaltySummaryReport;
export '../../domain/models/loyalty_points_rules.dart';

/// مفتاحُ معاينة المرتجع: الفاتورةُ الأصل وقيمةُ المرتجع وكونه كاملاً.
typedef LoyaltyReturnKey = ({int invoiceId, double total, bool full});

/// عجزُ نقاطِ مرتجعٍ وقيمتُه التي ستُخصم من الرد (صفرٌ إن لا عجز).
final loyaltyReturnShortfallProvider = FutureProvider.autoDispose
    .family<({int points, double value}), LoyaltyReturnKey>((ref, k) async {
  final db = ref.watch(databaseProvider);
  return db.loyaltyReturnShortfall(
    originalInvoiceId: k.invoiceId,
    returnAmount: k.total,
    isFull: k.full,
  );
});

/// بطاقةُ نقاط العميل (null بلا برنامجٍ نشط).
final loyaltyCardInfoProvider =
    FutureProvider.autoDispose.family<LoyaltyCardInfo?, int>((ref, customerId) {
  return ref.watch(databaseProvider).loyaltyCardInfo(customerId);
});

/// كشفُ نقاط عميلٍ في فترة.
final loyaltyStatementProvider = FutureProvider.autoDispose
    .family<LoyaltyStatement, ({int customerId, DateTime? from, DateTime? to})>(
        (ref, k) {
  return ref.watch(databaseProvider).loyaltyCustomerStatement(
        k.customerId,
        from: k.from,
        to: k.to,
      );
});

/// تقريرُ ملخّص الولاء (المصدَر/المستبدَل/المنتهي/الالتزام مقابل 2136).
final loyaltySummaryProvider = FutureProvider.autoDispose
    .family<LoyaltySummaryReport, ({DateTime? from, DateTime? to})>((ref, k) {
  return ref.watch(databaseProvider).loyaltySummaryReport(from: k.from, to: k.to);
});
