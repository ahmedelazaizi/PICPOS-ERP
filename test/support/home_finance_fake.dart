// خدمةٌ زائفةٌ لاختبارات الرئيسية: تعدّ كلَّ نداءٍ للخدمة، فيُثبَت أنّ مستخدماً
// بلا صلاحيّةٍ لم يُنفَّذ له أيُّ استعلام (قرار المالك Q3: لا استعلامَ مقفلاً).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/services/finance_dashboard_service.dart';
import 'package:picpos_erp/domain/models/finance_dashboard_models.dart';

class HomeFinanceFake extends Fake implements FinanceDashboardService {
  int partyCalls = 0;
  int cashCalls = 0;
  int summaryCalls = 0;

  int get totalCalls => partyCalls + cashCalls + summaryCalls;

  @override
  Future<PartyBalanceTotals> partyBalances(int userId,
      {int? branchId, Set<int>? allowedBranchIds, DateTime? asOf}) async {
    partyCalls++;
    return const PartyBalanceTotals(
      receivables: 12400,
      payables: 3150,
      overdueReceivables: 2100,
      overduePayables: 0,
    );
  }

  @override
  Future<CashBankSplit> homeCashTotal(int userId,
      {int? branchId, Set<int>? allowedBranchIds}) async {
    cashCalls++;
    return const CashBankSplit(cash: 9100, bank: 39600);
  }

  @override
  Future<FinanceSummary> summary(int userId, FinanceQuery q,
      {Set<int>? allowedBranchIds}) async {
    summaryCalls++;
    return const FinanceSummary(
      netSales: 22800,
      grossProfit: 7000,
      netProfit: 5100,
      totalExpenses: 1000,
      outputVatNet: 3420,
      invoiceCount: 37,
      cashBank: CashBankSplit(cash: 9100, bank: 39600),
    );
  }
}
