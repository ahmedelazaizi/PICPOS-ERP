// نماذجُ ودوالُّ «الأداء المالي» الخالصة — بلا قاعدة بيانات ولا Riverpod.
//
// تُغذّيها `FinanceDashboardService` ويعرضها `finance_performance_picpos`.
// الدوالُّ هنا خالصةٌ عن قصد ليُختبَر حسابُها بلا بنية تحتيّة.

/// مفتاحُ الاستعلام: الفترةُ + الفرعُ المختار (`null` = كلُّ الفروع المسموحة).
///
/// recordٌ لا class: مساواتُه بنيويّةٌ فيصلح مفتاحَ `family` مباشرة. ولا يحمل
/// شركةً عن قصد — قرارُ المالك Q5 (فرعٌ وفترةٌ فقط).
typedef FinanceQuery = ({DateTime from, DateTime to, int? branchId});

/// صندوقٌ/بنكٌ كما تحتاجه الدوالُّ الخالصة — لا `SafeData` كي لا ترتبط بـDrift.
class SafeBalance {
  final String type; // 'cash' | 'bank' (`Safes.safeType`)
  final double balance;
  final int? branchId;

  const SafeBalance({
    required this.type,
    required this.balance,
    this.branchId,
  });
}

/// أرصدةُ النقد والبنوك — لقطةٌ **حاليّة** لا رقمٌ بفترة.
class CashBankSplit {
  final double cash;
  final double bank;

  const CashBankSplit({required this.cash, required this.bank});

  double get total => cash + bank;
}

/// يفصل [safes] إلى نقدٍ وبنك بحسب `safeType == 'bank'` (اصطلاحُ
/// `commercial_papers_dialogs.dart`)؛ وكلُّ ما سواه نقدٌ.
///
/// [branchId] يضيّق على فرعٍ؛ والصندوقُ بلا فرعٍ (قديم) يُحسب دائماً — نفسُ
/// قاعدة `sumSafeBalancesForBranch` كي لا تختلف الأرقام بين الشاشتين.
CashBankSplit splitCashAndBank(Iterable<SafeBalance> safes, {int? branchId}) {
  var cash = 0.0;
  var bank = 0.0;
  for (final s in safes) {
    if (branchId != null && s.branchId != null && s.branchId != branchId) {
      continue;
    }
    if (s.type == 'bank') {
      bank += s.balance;
    } else {
      cash += s.balance;
    }
  }
  return CashBankSplit(cash: cash, bank: bank);
}

/// هامشُ الربح الإجماليّ بالنسبة المئويّة؛ `0` حين لا إيراد (لا قسمةَ على صفر).
double grossMarginPct(double revenue, double grossProfit) =>
    revenue.abs() < 1e-9 ? 0.0 : grossProfit / revenue * 100;

/// شريحةٌ في تركيب المصروفات.
class ExpenseSlice {
  final String name;
  final double amount;

  /// نسبتُها من إجماليّ المصروفات (0–100).
  final double percent;

  const ExpenseSlice({
    required this.name,
    required this.amount,
    required this.percent,
  });
}

/// أكبرُ [n] بنودِ مصروفٍ + شريحةٌ «أخرى» تجمع الباقي (إن وُجد).
///
/// [details] بصيغة `getIncomeStatement['expenseDetails']`: `{name, amount}`.
/// تُهمَل البنودُ غيرُ الموجبة (عكوسٌ ورصيدٌ صفريّ) كي لا تُنتج نِسَباً سالبة،
/// و[otherLabel] تسميةُ شريحة الباقي (تُمرَّر مترجَمةً من الواجهة).
List<ExpenseSlice> topNExpenses(
  List<Map<String, dynamic>> details, {
  int n = 5,
  String otherLabel = 'أخرى',
}) {
  final items = <(String, double)>[
    for (final d in details)
      if (((d['amount'] as num?)?.toDouble() ?? 0) > 0)
        ((d['name'] ?? '').toString(), (d['amount'] as num).toDouble()),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  final total = items.fold<double>(0, (s, e) => s + e.$2);
  if (total <= 0) return const [];
  final top = items.take(n).toList();
  final rest = items.skip(n).fold<double>(0, (s, e) => s + e.$2);
  return [
    for (final e in top)
      ExpenseSlice(name: e.$1, amount: e.$2, percent: e.$2 / total * 100),
    if (rest > 0)
      ExpenseSlice(name: otherLabel, amount: rest, percent: rest / total * 100),
  ];
}

/// نقطةٌ شهريّةٌ في مخطّط «الأداء المالي حسب الفترة».
class MonthlyFinancePoint {
  final String month; // YYYY-MM
  final double sales; // صافي المبيعات بلا ضريبة
  final double grossProfit; // sales − التكلفة
  final double expenses;

  const MonthlyFinancePoint({
    required this.month,
    required this.sales,
    required this.grossProfit,
    required this.expenses,
  });
}

/// يحوّل صفوفَ `getMonthlyPerformanceSeries` (مبنيّةٌ من المستندات لا الأستاذ —
/// قرارُ المالك Q7) إلى نقاطٍ مرتّبةٍ زمنياً، ويُبقي آخرَ [months] شهراً فقط.
List<MonthlyFinancePoint> toMonthlyPoints(
  List<Map<String, dynamic>> rows, {
  int months = 6,
}) {
  double num0(Object? v) => (v as num?)?.toDouble() ?? 0.0;
  final points = <MonthlyFinancePoint>[
    for (final r in rows)
      if (r['ym'] is String)
        MonthlyFinancePoint(
          month: r['ym'] as String,
          sales: num0(r['net_sales_ex_tax']),
          grossProfit: num0(r['net_sales_ex_tax']) - num0(r['cogs']),
          expenses: num0(r['expenses']),
        ),
  ]..sort((a, b) => a.month.compareTo(b.month));
  return points.length <= months
      ? points
      : points.sublist(points.length - months);
}

/// بطاقاتُ الأداء الماليّ للفترة — كلُّها من الأستاذ ما عدا العدّ والنقد.
class FinanceSummary {
  final double netSales; // `totalRevenue` (بلا ضريبة، صافي المردودات)
  final double grossProfit;
  final double netProfit;
  final double totalExpenses;
  final double outputVatNet;
  final int invoiceCount;
  final CashBankSplit cashBank;

  const FinanceSummary({
    required this.netSales,
    required this.grossProfit,
    required this.netProfit,
    required this.totalExpenses,
    required this.outputVatNet,
    required this.invoiceCount,
    required this.cashBank,
  });

  double get grossMargin => grossMarginPct(netSales, grossProfit);
}

/// مجاميعُ الذمم — لقطةٌ حاليّةٌ محصورةٌ بفروع المستخدم (قرار المالك Q2-ب:
/// مجموعُ تقادم الذمم، إجماليٌّ فقط بلا صافيٍّ لكلّ طرف).
class PartyBalanceTotals {
  final double receivables;
  final double payables;

  /// الأكبر من ٣٠ يوماً من إجماليّ الذمم المدينة/الدائنة.
  final double overdueReceivables;
  final double overduePayables;

  const PartyBalanceTotals({
    required this.receivables,
    required this.payables,
    required this.overdueReceivables,
    required this.overduePayables,
  });
}

/// ناتجُ مزوِّدٍ حسّاس: إمّا [FinanceLocked] (بلا صلاحيّة — ولم يُنفَّذ أيُّ
/// استعلام) أو [FinanceData]. sealed ليُلزِم الواجهةَ بمعالجة القفل.
sealed class FinanceResult<T> {
  const FinanceResult();
}

class FinanceLocked<T> extends FinanceResult<T> {
  const FinanceLocked();
}

class FinanceData<T> extends FinanceResult<T> {
  final T value;
  const FinanceData(this.value);
}
