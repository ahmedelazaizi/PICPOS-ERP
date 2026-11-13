import 'package:drift/drift.dart';

import '../database.dart';

/// التوزيع الشهري للمصروفات الثابتة على أوامر الإنتاج.
///
/// نُقل من `manufacturing_dao.dart` (سقف حجم الملف) مع إصلاح التكرار: المصروفُ
/// الذي سبق توزيعُه (له أي سطر في `mfg_order_costs` بنفس `expense_id`) لا يُوزَّع
/// ثانيةً، فتشغيلُ «توزيع الشهر» مرتين لا يضاعف التحميل.
extension ManufacturingAllocation on AppDatabase {
  /// يوزّع مصروفات `fixed_monthly` الإنتاجية غير الموزَّعة بالتساوي على أوامر
  /// الشهر (مسودة/قيد التنفيذ). يعيد عدد سطور التكلفة المضافة.
  Future<int> allocateMonthlyExpenses({required DateTime month}) async {
    final startOfMonth = DateTime(month.year, month.month, 1);
    final endOfMonth = DateTime(month.year, month.month + 1, 0, 23, 59, 59);

    final activeOrders = await (select(manufacturingOrders)
          ..where((o) =>
              o.status.isIn(['draft', 'in_progress']) &
              o.startDate.isSmallerOrEqualValue(endOfMonth)))
        .get();
    if (activeOrders.isEmpty) return 0;

    final fixedExpenses = await customSelect(
      '''
      SELECT e.id, e.category_id, e.amount, c.name
      FROM op_expenses e
      JOIN op_expense_categories c ON e.category_id = c.id
      WHERE c.allocation_method = 'fixed_monthly'
        AND c.is_production_related = 1
        AND e.expense_date BETWEEN ? AND ?
        AND NOT EXISTS (SELECT 1 FROM mfg_order_costs m WHERE m.expense_id = e.id)
      ''',
      variables: [Variable(startOfMonth), Variable(endOfMonth)],
      readsFrom: {opExpenses, opExpenseCategories, mfgOrderCosts},
    ).get();

    var added = 0;
    for (final exp in fixedExpenses) {
      final amount = (exp.data['amount'] as num?)?.toDouble() ?? 0.0;
      if (amount <= 0) continue;
      final share = amount / activeOrders.length;
      for (final order in activeOrders) {
        await addMfgOrderCost(
          orderId: order.id,
          costType: 'overhead',
          description:
              'حصة مصروفات ثابتة شهرية (${activeOrders.length} أوامر)',
          amount: share,
          expenseId: exp.read<int>('id'),
        );
        added++;
      }
    }
    return added;
  }
}
