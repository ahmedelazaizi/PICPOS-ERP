// مزوِّداتُ «الأداء المالي» — الطبقةُ الثانية من الحماية (L2).
//
// كلُّ مزوِّدٍ يتحقّق من الصلاحيّة **قبل** أن يلمس الخدمة: بلا صلاحيّةٍ يُرجِع
// [FinanceLocked] ولا يُنفَّذ أيُّ استعلام (قراراتُ المالك Q1/Q3/Q4). ثم تعيد
// الخدمةُ الفحصَ من القاعدة (دفاعٌ مزدوجٌ يغطّي المنادين من خارج الواجهة).
//
// ⚠️ لا تقرأ الرئيسيةُ ولا شاشةُ الأداء الماليّ `dashboardKpiProvider` ولا
// `dashboardCashBalanceProvider` مباشرةً (يعملان لكلّ من يفتح الشاشة): هذه
// المزوِّداتُ هي البابُ الوحيد. وهما باقيان كما هما لـUralCash والاختبارات.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/permissions/permission_codes.dart';
import '../../domain/models/due_cheques_summary.dart';
import '../../domain/models/finance_dashboard_models.dart';
import '../../domain/models/finance_dashboard_rows.dart';
import '../services/finance_dashboard_service.dart';
import 'auth_providers.dart' show authProvider, hasPermissionProvider;
import 'branch_scope_provider.dart';
import 'dashboard_filter_provider.dart' show dashboardFilterProvider;
import 'providers.dart' show databaseProvider;
import 'repository_providers.dart' show reportingRepositoryProvider;

final financeDashboardServiceProvider = Provider<FinanceDashboardService>(
  (ref) => FinanceDashboardService(
    ref.watch(databaseProvider),
    ref.watch(reportingRepositoryProvider),
  ),
);

/// المستخدمُ الذي تُفحَص صلاحيّتُه (الأصليُّ المسجَّل، لا رفعُ «وضع المدير»
/// — نفسُ قاعدة `hasPermissionProvider`). قابلٌ للاستبدال في الاختبار.
final financeActorIdProvider = Provider<int?>(
  (ref) => ref.watch(authProvider.select((a) => a.user?.id)),
);

/// فلترُ شاشة الأداء المالي (فترةٌ + فرع) — **مستقلٌّ** عن
/// `dashboardFilterProvider` كي لا يتنازع عرضُ «اليوم» في الرئيسية مع «الشهر»
/// هنا. الافتراضيّ: من أوّل الشهر حتى نهاية اليوم.
class FinanceFilterNotifier extends Notifier<FinanceQuery> {
  @override
  FinanceQuery build() {
    final now = DateTime.now();
    return (
      from: DateTime(now.year, now.month, 1),
      to: DateTime(now.year, now.month, now.day, 23, 59, 59),
      branchId: null,
    );
  }

  void update({required DateTime from, required DateTime to, int? branchId}) {
    state = (from: from, to: to, branchId: branchId);
  }
}

final financeFilterProvider =
    NotifierProvider<FinanceFilterNotifier, FinanceQuery>(
      FinanceFilterNotifier.new,
    );

/// الحارسُ المشترك: صلاحيّةٌ ← مستخدم ← نطاقُ فروع ← الخدمة.
Future<FinanceResult<T>> _guarded<T>(
  Ref ref,
  String code,
  Future<T> Function(
    FinanceDashboardService svc,
    int userId,
    Set<int>? allowedBranchIds,
  )
  body,
) async {
  final ok = await ref.watch(hasPermissionProvider(code).future);
  final userId = ref.watch(financeActorIdProvider);
  if (!ok || userId == null) return const FinanceLocked();
  final scope = await ref.watch(branchScopeProvider.future);
  final allowed = scope.hasFullAccess ? null : scope.allowedBranchIds;
  try {
    return FinanceData(
      await body(ref.read(financeDashboardServiceProvider), userId, allowed),
    );
  } on FinanceAccessDenied {
    return const FinanceLocked();
  }
}

/// بطاقاتُ الفترة.
final financeSummaryProvider =
    FutureProvider.autoDispose<FinanceResult<FinanceSummary>>((ref) {
      final q = ref.watch(financeFilterProvider);
      return _guarded(
        ref,
        PermissionCodes.dashboardFinanceView,
        (svc, uid, allowed) => svc.summary(uid, q, allowedBranchIds: allowed),
      );
    });

/// المبيعاتُ والربحُ الشهريّان (آخرُ ٦ أشهر حتى نهاية الفترة — Q7).
final financeMonthlyProvider =
    FutureProvider.autoDispose<FinanceResult<List<MonthlyFinancePoint>>>((ref) {
      final q = ref.watch(financeFilterProvider);
      final start = DateTime(q.to.year, q.to.month - 5, 1);
      return _guarded(
        ref,
        PermissionCodes.dashboardFinanceView,
        (svc, uid, allowed) => svc.monthlySeries(uid, (
          from: start,
          to: q.to,
          branchId: q.branchId,
        ), allowedBranchIds: allowed),
      );
    });

/// تركيبُ المصروفات.
final financeExpensesProvider =
    FutureProvider.autoDispose<FinanceResult<List<ExpenseSlice>>>((ref) {
      final q = ref.watch(financeFilterProvider);
      return _guarded(
        ref,
        PermissionCodes.dashboardFinanceView,
        (svc, uid, allowed) =>
            svc.expenseComposition(uid, q, allowedBranchIds: allowed),
      );
    });

class FinanceSalesLimit extends Notifier<int> {
  @override
  int build() {
    ref.watch(financeFilterProvider);
    return 10;
  }

  void expand() => state = 50;
}

final financeSalesLimitProvider =
    NotifierProvider.autoDispose<FinanceSalesLimit, int>(FinanceSalesLimit.new);

class FinanceMovementLimit extends Notifier<int> {
  @override
  int build() {
    ref.watch(financeFilterProvider);
    ref.watch(financeMovementKindProvider);
    return 20;
  }

  void more() => state = (state + 20).clamp(20, 200);
}

final financeMovementLimitProvider =
    NotifierProvider.autoDispose<FinanceMovementLimit, int>(
      FinanceMovementLimit.new,
    );

/// آخر مستندات المبيعات، مع صف إضافي لمعرفة وجود المزيد.
final financeSalesDocsProvider =
    FutureProvider.autoDispose<FinanceResult<List<FinanceSalesDocRow>>>((ref) {
      final q = ref.watch(financeFilterProvider);
      final limit = ref.watch(financeSalesLimitProvider);
      return _guarded(
        ref,
        PermissionCodes.dashboardFinanceView,
        (svc, uid, allowed) => svc.recentSalesDocuments(
          uid,
          q,
          allowedBranchIds: allowed,
          limit: limit + 1,
        ),
      );
    });

/// نوعُ الحركة المختار في قسم الحركات (`null` = كلُّ الأنواع).
class FinanceMovementKindNotifier extends Notifier<FinanceMovementKind?> {
  @override
  FinanceMovementKind? build() => null;

  void select(FinanceMovementKind? kind) => state = kind;
}

final financeMovementKindProvider =
    NotifierProvider<FinanceMovementKindNotifier, FinanceMovementKind?>(
      FinanceMovementKindNotifier.new,
    );

/// الحركاتُ المالية الأخيرة (٢٠ صفاً) بفترة الشاشة وفرعها ونوعها.
final financeMovementsProvider =
    FutureProvider.autoDispose<FinanceResult<List<FinanceMovementRow>>>((ref) {
      final q = ref.watch(financeFilterProvider);
      final kind = ref.watch(financeMovementKindProvider);
      final limit = ref.watch(financeMovementLimitProvider);
      return _guarded(
        ref,
        PermissionCodes.dashboardFinanceView,
        (svc, uid, allowed) => svc.recentMovements(
          uid,
          q,
          kind: kind,
          allowedBranchIds: allowed,
          limit: limit + 1,
        ),
      );
    });

/// مؤشّراتُ المتابعة (لقطةٌ حاليّة، تتأثّر بفرع الفلتر لا بفترته).
final financeFollowUpProvider =
    FutureProvider.autoDispose<FinanceResult<FinanceFollowUp>>((ref) {
      final branchId = ref.watch(
        financeFilterProvider.select((f) => f.branchId),
      );
      return _guarded(
        ref,
        PermissionCodes.dashboardFinanceView,
        (svc, uid, allowed) =>
            svc.followUp(uid, branchId: branchId, allowedBranchIds: allowed),
      );
    });

/// «شيكات مستحقة خلال ٧ أيام» لشاشة المالية — فرعُ فلتر الشاشة إن اختير.
final financeDueChequesProvider =
    FutureProvider.autoDispose<FinanceResult<DueChequesSummary>>((ref) {
      final branchId = ref.watch(
        financeFilterProvider.select((f) => f.branchId),
      );
      return _guarded(
        ref,
        PermissionCodes.dashboardFinanceView,
        (svc, uid, allowed) =>
            svc.dueCheques(uid, branchId: branchId, allowedBranchIds: allowed),
      );
    });

/// الشيكات المستحقة للرئيسية — فرعُ فلتر الرئيسية إن اختير.
final homeDueChequesProvider =
    FutureProvider.autoDispose<FinanceResult<DueChequesSummary>>((ref) {
      final branchId = ref.watch(
        dashboardFilterProvider.select((f) => f.branchId),
      );
      return _guarded(
        ref,
        PermissionCodes.dashboardFinanceView,
        (svc, uid, allowed) =>
            svc.dueCheques(uid, branchId: branchId, allowedBranchIds: allowed),
      );
    });

/// ذممُ الرئيسية (مدينة/دائنة) — فرعُ فلتر الرئيسية إن اختير.
final homePartyBalancesProvider =
    FutureProvider.autoDispose<FinanceResult<PartyBalanceTotals>>((ref) {
      final branchId = ref.watch(
        dashboardFilterProvider.select((f) => f.branchId),
      );
      return _guarded(
        ref,
        PermissionCodes.dashboardFinanceView,
        (svc, uid, allowed) => svc.partyBalances(
          uid,
          branchId: branchId,
          allowedBranchIds: allowed,
        ),
      );
    });

/// نقدُ الرئيسية وبنوكها — `treasury_balance_view`.
final homeCashTotalProvider =
    FutureProvider.autoDispose<FinanceResult<CashBankSplit>>((ref) {
      final branchId = ref.watch(
        dashboardFilterProvider.select((f) => f.branchId),
      );
      return _guarded(
        ref,
        PermissionCodes.treasuryBalanceView,
        (svc, uid, allowed) => svc.homeCashTotal(
          uid,
          branchId: branchId,
          allowedBranchIds: allowed,
        ),
      );
    });
