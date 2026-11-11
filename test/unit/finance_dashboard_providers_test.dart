// test/unit/finance_dashboard_providers_test.dart
//
// الطبقةُ الثانية (L2): مزوِّداتُ «الأداء المالي» تُرجِع `FinanceLocked` بلا
// صلاحيّةٍ **ولا تُنادي الخدمةَ أصلاً** (صفرُ استعلام)، وتُنادِيها مرّةً حين
// تتوفّر — ومعها نطاقُ الفروع. وتبقى `FinanceLocked` لو رفضت الخدمةُ نفسُها.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart'
    show hasPermissionProvider;
import 'package:picpos_erp/data/providers/branch_scope_provider.dart';
import 'package:picpos_erp/data/providers/finance_dashboard_providers.dart';
import 'package:picpos_erp/data/services/finance_dashboard_service.dart';
import 'package:picpos_erp/domain/models/finance_dashboard_models.dart';

/// خدمةٌ زائفةٌ تعدّ النداءات؛ أيُّ دالّةٍ لم تُعرَّف هنا ترمي (Fake).
class _CountingService extends Fake implements FinanceDashboardService {
  int calls = 0;
  Set<int>? lastScope;
  bool deny = false;

  static const _summary = FinanceSummary(
    netSales: 10,
    grossProfit: 4,
    netProfit: 2,
    totalExpenses: 1,
    outputVatNet: 0,
    invoiceCount: 3,
    cashBank: CashBankSplit(cash: 5, bank: 6),
  );

  Never _denied(String code) => throw FinanceAccessDenied(code);

  @override
  Future<FinanceSummary> summary(int userId, FinanceQuery q,
      {Set<int>? allowedBranchIds}) async {
    calls++;
    lastScope = allowedBranchIds;
    if (deny) _denied('dashboard_finance_view');
    return _summary;
  }

  @override
  Future<PartyBalanceTotals> partyBalances(int userId,
      {int? branchId, Set<int>? allowedBranchIds, DateTime? asOf}) async {
    calls++;
    return const PartyBalanceTotals(
        receivables: 1, payables: 2, overdueReceivables: 0, overduePayables: 0);
  }

  @override
  Future<CashBankSplit> homeCashTotal(int userId,
      {int? branchId, Set<int>? allowedBranchIds}) async {
    calls++;
    return const CashBankSplit(cash: 1, bank: 2);
  }
}

ProviderContainer _container(
  _CountingService svc, {
  required Set<String> granted,
  int? actor = 7,
  BranchScope scope = const BranchScope.fullAccess(),
}) {
  final c = ProviderContainer(overrides: [
    financeDashboardServiceProvider.overrideWithValue(svc),
    financeActorIdProvider.overrideWithValue(actor),
    hasPermissionProvider
        .overrideWith((ref, code) async => granted.contains(code)),
    branchScopeProvider.overrideWith((ref) async => scope),
  ]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  const finance = PermissionCodes.dashboardFinanceView;
  const treasury = PermissionCodes.treasuryBalanceView;

  test('بلا الصلاحية ⇒ FinanceLocked والخدمةُ لم تُنادَ أبداً', () async {
    final svc = _CountingService();
    final c = _container(svc, granted: {});

    expect(await c.read(financeSummaryProvider.future),
        isA<FinanceLocked<FinanceSummary>>());
    expect(await c.read(financeMonthlyProvider.future),
        isA<FinanceLocked<List<MonthlyFinancePoint>>>());
    expect(await c.read(financeExpensesProvider.future),
        isA<FinanceLocked<List<ExpenseSlice>>>());
    expect(await c.read(homePartyBalancesProvider.future),
        isA<FinanceLocked<PartyBalanceTotals>>());
    expect(await c.read(homeCashTotalProvider.future),
        isA<FinanceLocked<CashBankSplit>>());
    expect(svc.calls, 0, reason: 'لا استعلامَ بلا صلاحيّة');
  });

  test('الصلاحيّةُ المالية وحدَها لا تفتح نقدَ الرئيسية (treasury_balance_view)',
      () async {
    final svc = _CountingService();
    final c = _container(svc, granted: {finance});

    expect(await c.read(homeCashTotalProvider.future),
        isA<FinanceLocked<CashBankSplit>>());
    expect(svc.calls, 0);
    final parties = await c.read(homePartyBalancesProvider.future);
    expect(parties, isA<FinanceData<PartyBalanceTotals>>());
    expect(svc.calls, 1);
  });

  test('مع الصلاحيّة ⇒ FinanceData ونداءٌ واحدٌ ومعه نطاقُ الفروع', () async {
    final svc = _CountingService();
    final c = _container(svc,
        granted: {finance, treasury},
        scope: const BranchScope(allowedBranchIds: {3, 4}, primaryBranchId: 3));

    final r = await c.read(financeSummaryProvider.future);
    expect(r, isA<FinanceData<FinanceSummary>>());
    expect((r as FinanceData<FinanceSummary>).value.invoiceCount, 3);
    expect(svc.calls, 1);
    expect(svc.lastScope, {3, 4});

    final cash = await c.read(homeCashTotalProvider.future);
    expect((cash as FinanceData<CashBankSplit>).value.total, 3);
  });

  test('وصولُ كاملٌ ⇒ النطاقُ null (بلا حصر)', () async {
    final svc = _CountingService();
    final c = _container(svc, granted: {finance});
    await c.read(financeSummaryProvider.future);
    expect(svc.lastScope, isNull);
  });

  test('مستخدمٌ غيرُ معروف ⇒ Locked بلا نداء', () async {
    final svc = _CountingService();
    final c = _container(svc, granted: {finance}, actor: null);
    expect(await c.read(financeSummaryProvider.future),
        isA<FinanceLocked<FinanceSummary>>());
    expect(svc.calls, 0);
  });

  test('رفضُ الخدمة (دفاعٌ مزدوج) ⇒ Locked لا استثناءٌ في الواجهة', () async {
    final svc = _CountingService()..deny = true;
    final c = _container(svc, granted: {finance});
    expect(await c.read(financeSummaryProvider.future),
        isA<FinanceLocked<FinanceSummary>>());
    expect(svc.calls, 1);
  });

  test('فلترُ الأداء المالي مستقلٌّ: الافتراضيّ من أوّل الشهر وبلا فرع', () {
    final svc = _CountingService();
    final c = _container(svc, granted: {});
    final f = c.read(financeFilterProvider);
    final now = DateTime.now();
    expect(f.from, DateTime(now.year, now.month, 1));
    expect(f.branchId, isNull);

    c.read(financeFilterProvider.notifier)
        .update(from: DateTime(2026, 1, 1), to: DateTime(2026, 1, 31), branchId: 9);
    expect(c.read(financeFilterProvider).branchId, 9);
  });
}
