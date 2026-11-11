// صفوفُ جداول «الأداء المالي» — نماذجُ قراءةٍ فقط بلا Drift ولا Riverpod.
//
// تُنتجها استعلاماتُ `finance_dashboard_queries.dart` عبر
// `FinanceDashboardService` (التي تتحقّق من الصلاحيّة أولاً). والحقولُ هنا هي
// ما تعرضه الشاشةُ وحدَه: لا هاتفَ عميلٍ ولا ملاحظاتٍ ولا مستخدمَ منفِّذٍ.
import 'finance_dashboard_models.dart';

/// نوعُ الحركة الماليّة في قسم «الحركات والمتابعة المالية».
enum FinanceMovementKind {
  /// سندُ قبض (خزينة).
  receipt,

  /// سندُ صرف (خزينة).
  payment,

  /// تحويلٌ بين صناديق.
  transfer,

  /// قيدُ يوميّةٍ يدويّ (غيرُ مولَّدٍ من مستند).
  journal,
}

/// صفٌّ في «آخر مستندات المبيعات».
class FinanceSalesDocRow {
  final String number;
  final DateTime date;

  /// مرتجعٌ (`sale_type = 'return'`) لا بيعٌ.
  final bool isReturn;

  /// مصدرُ البيع: `default` · `talabat` · … (`SalesInvoices.saleType`).
  final String source;
  final String customer; // فارغٌ = نقدي/بلا عميل
  final String branch; // فارغٌ = بلا فرع
  final double amount;

  const FinanceSalesDocRow({
    required this.number,
    required this.date,
    required this.isReturn,
    required this.source,
    required this.customer,
    required this.branch,
    required this.amount,
  });
}

/// صفٌّ في «الحركات المالية الأخيرة».
class FinanceMovementRow {
  final FinanceMovementKind kind;
  final String number;
  final DateTime date;
  final String party; // فارغٌ = بلا طرف
  final String branch;

  /// موجبٌ للداخل (قبض) وسالبٌ للخارج (صرف)؛ التحويلُ والقيدُ موجبان.
  final double amount;

  const FinanceMovementRow({
    required this.kind,
    required this.number,
    required this.date,
    required this.party,
    required this.branch,
    required this.amount,
  });
}

/// مؤشّراتُ المتابعة: ما يوجد اليوم محصوراً بفروع المستخدم.
///
/// ⚠️ الشيكاتُ المستحقّة خارجَ المؤشّرات عن قصد: `commercial_papers` بلا عمود
/// فرعٍ فلا يمكن حصرُها بنطاق المستخدم دون تسريب.
class FinanceFollowUp {
  final PartyBalanceTotals parties;

  /// قيودٌ غيرُ مرحَّلةٍ تنتظر الاعتماد (`needs_approval && !is_posted`).
  final int pendingApprovals;

  const FinanceFollowUp({required this.parties, required this.pendingApprovals});
}
