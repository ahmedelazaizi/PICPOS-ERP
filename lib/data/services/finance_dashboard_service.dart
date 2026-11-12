// خدمةُ «الأداء المالي» المحروسة — الحاجزُ الفعليُّ على مستوى الاستعلام.
//
// كلُّ دالّةٍ عامّةٍ تتحقّق من صلاحيّة المستخدم من **قاعدة البيانات**
// (`userHasPermission` — نفسُ فحص `ApiUserCtx.requirePermission`، يقرأ
// `role_permissions` لا حالةَ الواجهة) **قبل** أيّ SQL ماليّ، وترمي
// [FinanceAccessDenied] لمن لا يملكها. فالإخفاءُ في الواجهة وحدَه لا يكفي:
// الاستعلامُ نفسُه لا يجري.
//
// قراراتُ المالك: صلاحيّةٌ واحدة `dashboard_finance_view` لكل ما هو حسّاس (Q4)،
// وأرصدةُ النقد في الرئيسية تبقى على `treasury_balance_view` أيضاً. والنطاقُ
// فرعٌ وفترةٌ فقط (Q5)، ولا فتحَ بكلمة مرور مدير (Q3).
import 'package:drift/drift.dart' show BooleanExpressionOperators;

import '../../core/permissions/permission_codes.dart';
import '../../domain/models/due_cheques_summary.dart';
import '../../domain/models/finance_dashboard_models.dart';
import '../../domain/models/finance_dashboard_rows.dart';
import '../../domain/repositories/reporting_repository.dart';
import '../database/database.dart';
import '../database/queries/due_cheques_queries.dart';
import '../database/queries/finance_dashboard_queries.dart';

/// رُفض الوصول: المستخدمُ لا يملك [code]. لم يُنفَّذ أيُّ استعلامٍ ماليّ.
class FinanceAccessDenied implements Exception {
  final String code;
  const FinanceAccessDenied(this.code);

  @override
  String toString() => 'FinanceAccessDenied: lacks permission: $code';
}

class FinanceDashboardService {
  FinanceDashboardService(this._db, this._repo);

  final AppDatabase _db;
  final IReportingRepository _repo;

  /// الأيامُ التي بعدها تُعدّ الذمّةُ «متأخّرة» (حدُّ شريحة 31+ في التقادم).
  static const int overdueAfterDays = 30;

  Future<void> _require(int userId, String code) async {
    if (!await _db.userHasPermission(userId, code)) {
      throw FinanceAccessDenied(code);
    }
  }

  /// يحسم النطاقَ الفعليَّ: `null` = بلا حصر، و`{}` = لا شيء (يفشل مغلقاً).
  ///
  /// فرعٌ مختارٌ خارجَ [allowed] ⇒ `{}` (صفر لا أرقامُ فرعٍ غريب).
  Set<int>? _scope(Set<int>? allowed, int? branchId) {
    if (allowed != null && allowed.isEmpty) return const <int>{};
    if (branchId == null) return allowed;
    if (allowed != null && !allowed.contains(branchId)) return const <int>{};
    return {branchId};
  }

  /// بطاقاتُ الفترة. تتطلّب `dashboard_finance_view`.
  ///
  /// [allowedBranchIds] من `branchScopeProvider` (`null` = وصولٌ كامل).
  Future<FinanceSummary> summary(
    int userId,
    FinanceQuery q, {
    Set<int>? allowedBranchIds,
  }) async {
    await _require(userId, PermissionCodes.dashboardFinanceView);
    final scope = _scope(allowedBranchIds, q.branchId);
    if (scope != null && scope.isEmpty) return _emptySummary;

    final income = await _repo.getIncomeStatement(
      q.from,
      q.to,
      branchId: q.branchId,
      allowedBranchIds: allowedBranchIds,
    );
    final warehouseIds = await _warehouseIds(q.branchId);
    final analytics = await _repo.getSalesAnalytics(
      q.from,
      q.to,
      warehouseIds: warehouseIds,
      allowedBranchIds: allowedBranchIds,
    );
    double d(String k) => (income[k] as num?)?.toDouble() ?? 0.0;
    return FinanceSummary(
      netSales: d('totalRevenue'),
      grossProfit: d('grossProfit'),
      netProfit: d('netProfit'),
      totalExpenses: d('totalExpenses'),
      outputVatNet: d('outputVatNet'),
      invoiceCount: analytics.invoiceCount,
      cashBank: await _cashBank(scope),
    );
  }

  /// سلسلةُ المبيعات/الربح الشهريّة (من المستندات — Q7). `dashboard_finance_view`.
  Future<List<MonthlyFinancePoint>> monthlySeries(
    int userId,
    FinanceQuery q, {
    Set<int>? allowedBranchIds,
    int months = 6,
  }) async {
    await _require(userId, PermissionCodes.dashboardFinanceView);
    final scope = _scope(allowedBranchIds, q.branchId);
    if (scope != null && scope.isEmpty) return const [];
    final rows = await _repo.getMonthlyPerformanceSeries(
      from: q.from,
      to: q.to,
      warehouseIds: await _warehouseIds(q.branchId),
      allowedBranchIds: allowedBranchIds,
    );
    return toMonthlyPoints(rows, months: months);
  }

  /// تركيبُ المصروفات (أكبر ٥ + أخرى). `dashboard_finance_view`.
  Future<List<ExpenseSlice>> expenseComposition(
    int userId,
    FinanceQuery q, {
    Set<int>? allowedBranchIds,
    String otherLabel = 'أخرى',
  }) async {
    await _require(userId, PermissionCodes.dashboardFinanceView);
    final scope = _scope(allowedBranchIds, q.branchId);
    if (scope != null && scope.isEmpty) return const [];
    final income = await _repo.getIncomeStatement(
      q.from,
      q.to,
      branchId: q.branchId,
      allowedBranchIds: allowedBranchIds,
    );
    final details = (income['expenseDetails'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        const <Map<String, dynamic>>[];
    return topNExpenses(details, otherLabel: otherLabel);
  }

  /// مجاميعُ الذمم المدينة/الدائنة للرئيسية — لقطةٌ حاليّةٌ محصورةٌ بالفروع
  /// (Q2-ب: مجموعُ تقادم الذمم). `dashboard_finance_view` (Q4).
  Future<PartyBalanceTotals> partyBalances(
    int userId, {
    int? branchId,
    Set<int>? allowedBranchIds,
    DateTime? asOf,
  }) async {
    await _require(userId, PermissionCodes.dashboardFinanceView);
    final scope = _scope(allowedBranchIds, branchId);
    if (scope != null && scope.isEmpty) return _emptyBalances;
    final when = asOf ?? DateTime.now();
    final ar = await _db.getArAgingReport(
      asOfDate: when,
      customersOnly: true,
      allowedBranchIds: scope,
    );
    final ap = await _db.getArAgingReport(
      asOfDate: when,
      customersOnly: false,
      allowedBranchIds: scope,
    );
    double over(List<ArAgingRow> rows) => rows.fold(
        0.0, (s, r) => s + r.bucket31_60 + r.bucket61_90 + r.bucket90Plus);
    double total(List<ArAgingRow> rows) =>
        rows.fold(0.0, (s, r) => s + r.totalBalance);
    return PartyBalanceTotals(
      receivables: total(ar),
      payables: total(ap),
      overdueReceivables: over(ar),
      overduePayables: over(ap),
    );
  }

  /// آخرُ مستندات المبيعات (بيعٌ ومرتجع) في الفترة. `dashboard_finance_view`.
  Future<List<FinanceSalesDocRow>> recentSalesDocuments(
    int userId,
    FinanceQuery q, {
    Set<int>? allowedBranchIds,
    int limit = 10,
  }) async {
    await _require(userId, PermissionCodes.dashboardFinanceView);
    final scope = _scope(allowedBranchIds, q.branchId);
    if (scope != null && scope.isEmpty) return const [];
    return _db.financeRecentSalesDocuments(
      from: q.from,
      to: q.to,
      scope: scope,
      includeUnassigned: q.branchId == null,
      limit: limit,
    );
  }

  /// آخرُ الحركات الماليّة (سنداتٌ وتحويلاتٌ وقيودٌ يدويّة). `dashboard_finance_view`.
  Future<List<FinanceMovementRow>> recentMovements(
    int userId,
    FinanceQuery q, {
    Set<int>? allowedBranchIds,
    FinanceMovementKind? kind,
    int limit = 20,
  }) async {
    await _require(userId, PermissionCodes.dashboardFinanceView);
    final scope = _scope(allowedBranchIds, q.branchId);
    if (scope != null && scope.isEmpty) return const [];
    return _db.financeRecentMovements(
      from: q.from,
      to: q.to,
      scope: scope,
      includeUnassigned: q.branchId == null,
      kind: kind,
      limit: limit,
    );
  }

  /// مؤشّراتُ المتابعة: مجاميعُ الذمم + القيودُ المنتظرةُ للاعتماد (لقطةٌ
  /// حاليّة). `dashboard_finance_view`. الشيكاتُ المستحقّة خارجَها عن قصد
  /// (`commercial_papers` بلا عمود فرع).
  Future<FinanceFollowUp> followUp(
    int userId, {
    int? branchId,
    Set<int>? allowedBranchIds,
  }) async {
    await _require(userId, PermissionCodes.dashboardFinanceView);
    final scope = _scope(allowedBranchIds, branchId);
    if (scope != null && scope.isEmpty) {
      return const FinanceFollowUp(parties: _emptyBalances, pendingApprovals: 0);
    }
    final parties = await partyBalances(
      userId,
      branchId: branchId,
      allowedBranchIds: allowedBranchIds,
    );
    return FinanceFollowUp(
      parties: parties,
      pendingApprovals: await _db.financePendingApprovalCount(
        scope: scope,
        includeUnassigned: branchId == null,
      ),
    );
  }

  /// «شيكات مستحقة خلال [days] يوماً» (العدد والمجموع) محصورةً بالفروع.
  /// `dashboard_finance_view` — يُفحص **قبل** أي SQL. الأوراق بلا فرع تظهر في
  /// عرض «كل الفروع» فقط ([branchId] فارغ)، كباقي مؤشّرات المتابعة.
  Future<DueChequesSummary> dueCheques(
    int userId, {
    int? branchId,
    Set<int>? allowedBranchIds,
    DateTime? now,
    int days = 7,
  }) async {
    await _require(userId, PermissionCodes.dashboardFinanceView);
    final scope = _scope(allowedBranchIds, branchId);
    if (scope != null && scope.isEmpty) return DueChequesSummary.empty;
    return _db.financeDueChequesSummary(
      now: now ?? DateTime.now(),
      scope: scope,
      includeUnassigned: branchId == null,
      days: days,
    );
  }

  /// إجماليُّ النقد والبنوك للرئيسية. يتطلّب `treasury_balance_view` (الكودُ
  /// الموجودُ أصلاً على هذه البطاقة — Q4).
  Future<CashBankSplit> homeCashTotal(
    int userId, {
    int? branchId,
    Set<int>? allowedBranchIds,
  }) async {
    await _require(userId, PermissionCodes.treasuryBalanceView);
    final scope = _scope(allowedBranchIds, branchId);
    if (scope != null && scope.isEmpty) {
      return const CashBankSplit(cash: 0, bank: 0);
    }
    return _cashBank(scope);
  }

  Future<CashBankSplit> _cashBank(Set<int>? scope) async {
    final rows = await (_db.select(_db.safes)
          ..where((s) {
            final active = s.isActive.equals(true);
            return scope == null
                ? active
                : active & (s.branchId.isIn(scope) | s.branchId.isNull());
          }))
        .get();
    return splitCashAndBank([
      for (final s in rows)
        SafeBalance(type: s.safeType, balance: s.balance, branchId: s.branchId),
    ]);
  }

  Future<List<int>?> _warehouseIds(int? branchId) async {
    if (branchId == null) return null;
    final whs = await _db.getWarehousesByBranch(branchId);
    return [for (final w in whs) w.id];
  }

  static const _emptySummary = FinanceSummary(
    netSales: 0,
    grossProfit: 0,
    netProfit: 0,
    totalExpenses: 0,
    outputVatNet: 0,
    invoiceCount: 0,
    cashBank: CashBankSplit(cash: 0, bank: 0),
  );

  static const _emptyBalances = PartyBalanceTotals(
    receivables: 0,
    payables: 0,
    overdueReceivables: 0,
    overduePayables: 0,
  );
}
