// شيكات مستحقة قريباً — قراءة فقط، محصورة بنطاق الفروع.
//
// ⚠️ لا تُنادى إلا من `FinanceDashboardService.dueCheques` بعد فحص الصلاحية
// (`dashboard_finance_view`)؛ الفحص في طبقة الخدمة لا هنا.
//
// نطاق الفروع (scope): null = بلا حصر، {} = لا شيء (يفشل مغلقاً)، {ids} = الفروع
// المسموحة. و[includeUnassigned] يُبقي الأوراق التي بلا فرع (branch_id NULL —
// أوراقٌ قديمة لم يُعرف فرعها) في عروض «كل الفروع» فقط، كباقي استعلامات المالية.
import 'package:drift/drift.dart';

import '../../../domain/models/due_cheques_summary.dart';
import '../database.dart';

extension DueChequesQueries on AppDatabase {
  /// الشيكات (type = cheque) غير المحذوفة، بحالة pending/deposited، التي
  /// يقع استحقاقها بين بداية اليوم و[days] يوماً بعد [now] (شاملة).
  Future<DueChequesSummary> financeDueChequesSummary({
    required DateTime now,
    required Set<int>? scope,
    bool includeUnassigned = true,
    int days = 7,
  }) async {
    if (scope != null && scope.isEmpty) return DueChequesSummary.empty;
    final start = DateTime(now.year, now.month, now.day);
    final end = now.add(Duration(days: days));
    final count = commercialPapers.id.count();
    final total = commercialPapers.amount.sum();
    final Expression<bool> inScope = scope == null
        ? const Constant(true)
        : (includeUnassigned
              ? (commercialPapers.branchId.isIn(scope) |
                    commercialPapers.branchId.isNull())
              : commercialPapers.branchId.isIn(scope));
    final row =
        await (selectOnly(commercialPapers)
              ..addColumns([count, total])
              ..where(
                commercialPapers.deletedAt.isNull() &
                    commercialPapers.type.equals('cheque') &
                    commercialPapers.status.isIn(const ['pending', 'deposited']) &
                    commercialPapers.dueDate.isBiggerOrEqualValue(start) &
                    commercialPapers.dueDate.isSmallerOrEqualValue(end) &
                    inScope,
              ))
            .getSingle();
    return DueChequesSummary(
      count: row.read(count) ?? 0,
      total: row.read(total) ?? 0,
    );
  }
}
