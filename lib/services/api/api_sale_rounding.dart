// CASH-1 — تقريبُ النقد القادم من جهاز: يُعتدّ به فقط إن أسندته سياسةُ المضيف.
import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import '../../domain/models/quick_sale_policy.dart';

/// هل [adjustment] هو فرقُ تقريب النقد الذي تمليه سياسةُ `pos_total_rounding`
/// على [total] بعينها؟ أيُّ رقمٍ آخر (سياسةٌ مطفأة، غيرُ نقد، فرقٌ أكبر) ليس
/// تقريباً، فلا يجوز أن يُخفي نقصاً في المقبوض.
Future<bool> isPolicyCashRounding(
  AppDatabase db, {
  required double total,
  required double adjustment,
  required String? paymentMethod,
}) async {
  if (!FinancialUtils.hasMinorUnitDifference(adjustment)) return true;
  if ((paymentMethod ?? 'cash') != 'cash') return false;
  final stored = await db.getSettingValue('pos_total_rounding');
  final step = quickSaleRoundingStep(QuickSalePolicyValues(
    stored == null ? const {} : {'pos_total_rounding': stored},
  ));
  if (step <= 0) return false;
  final due = FinancialUtils.round(
      quickSaleRoundedTotal(total: total, step: step));
  return !FinancialUtils.hasMinorUnitDifference(total - due - adjustment);
}
