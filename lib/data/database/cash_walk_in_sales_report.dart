// إجمالي «مبيعات نقدية بلا اسم» (قرار المحاسب ن-4): تُستبعد «عميل نقدي» من
// تحليل العملاء وأعمار الذمم، وتبقى مبيعاتُه في تقارير المبيعات والأرباح
// والمالية، ويُتاح هذا الإجمالي مستقلاً عند الحاجة — دالةُ استعلامٍ لا شاشة.
// قراءةٌ فقط.
import 'database.dart';

/// إجماليُّ المبيعات النقدية بلا اسم في فترة.
class CashWalkInSalesTotal {
  const CashWalkInSalesTotal({
    required this.salesTotal,
    required this.salesCount,
    required this.returnsTotal,
  });

  /// مجموع فواتير البيع (بلا المرتجعات والملغاة والمحذوفة).
  final double salesTotal;
  final int salesCount;

  /// مجموع مستندات المرتجع على الحساب العام.
  final double returnsTotal;

  /// صافي المبيعات النقدية بلا اسم.
  double get net => salesTotal - returnsTotal;
}

extension CashWalkInSalesReport on AppDatabase {
  /// مبيعات «عميل نقدي» النظاميّ، مع الفواتير القديمة بلا عميل (مسارُ الرجوع
  /// الاحتياطيّ عند تعذّر الربط: لا تُباع بلا عميل إلا مسدَّدةً بالكامل).
  Future<CashWalkInSalesTotal> cashWalkInSalesTotal({
    DateTime? from,
    DateTime? to,
  }) async {
    final f = from ?? DateTime(2020);
    final t = to ?? DateTime.now().add(const Duration(days: 1));
    final cashId = await systemPartyId(kSystemRoleCashCustomer);
    final who = cashId == null
        ? 'customer_id IS NULL'
        : '(customer_id = $cashId OR customer_id IS NULL)';
    final row = await customSelect(
      "SELECT "
      "COALESCE(SUM(CASE WHEN sale_type <> 'return' THEN total ELSE 0 END), 0) AS s, "
      "COALESCE(SUM(CASE WHEN sale_type <> 'return' THEN 1 ELSE 0 END), 0) AS c, "
      "COALESCE(SUM(CASE WHEN sale_type = 'return' THEN total ELSE 0 END), 0) AS r "
      'FROM sales_invoices WHERE $who AND is_deleted = ${sqlBool(false)} '
      "AND status NOT IN ('voided', 'cancelled') "
      'AND invoice_date >= ? AND invoice_date < ?',
      variables: [dateVar(f), dateVar(t)],
      readsFrom: {salesInvoices},
    ).getSingle();
    return CashWalkInSalesTotal(
      salesTotal: (row.data['s'] as num).toDouble(),
      salesCount: (row.data['c'] as num).toInt(),
      returnsTotal: (row.data['r'] as num).toDouble(),
    );
  }
}
