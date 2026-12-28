// قيمةُ ما يُرَدّ من سطر شراء، بالفلس. مكتبةٌ مستقلّة (لا `part`) فلا تكبر
// ملفّاتُ القاعدة المسقوفة؛ يقرؤها المستودعُ المحلّي ومعالجُ الخادم معاً.
//
// تكلفةُ وحدة السطر دقيقةٌ (الصافي ÷ الكمّيّة) وقد لا تقبل التقريب: كرتونةُ 12
// بـ10.000. فلو قُرّب كلُّ مرتجعٍ وحدَه لردّ اثنا عشر مرتجعاً 9.996 وبقيت 0.004
// في المخزون بلا بضاعة. لذلك قيمةُ المرتجع فرقُ تقريبَين تراكميَّين، فمجموعُ
// مرتجعات السطر كلِّه = صافيه. وحركةُ المخزون تحمل القيمةَ نفسَها التي في القيد.
import 'package:drift/drift.dart';

import '../../../core/utils/financial_utils.dart';
import '../database.dart';

/// قيمةُ ردّ [quantity] من سطرٍ رُدّ منه [returnedBefore] من قبل.
double purchaseReturnLineAmount({
  required double unitCost,
  required double quantity,
  double returnedBefore = 0,
}) =>
    FinancialUtils.round(
      FinancialUtils.round((returnedBefore + quantity) * unitCost) -
          FinancialUtils.round(returnedBefore * unitCost),
    );

/// صافي المرتجع من قيم بنوده.
double purchaseReturnNet(Iterable<double> amounts) =>
    FinancialUtils.round(amounts.fold<double>(0, (sum, v) => sum + v));

/// ما رُدّ من كلِّ سطرٍ أصليّ حتى الآن (الصافي بعد الإلغاء)، من حركاته.
///
/// الحركةُ تُنسب إلى السطر الأقرب تكلفةً من أسطر الصنف: تكلفتُها قيمةٌ مقرَّبةٌ
/// مقسومةٌ على الكمّيّة فلا تساوي تكلفةَ السطر حرفاً. وأسطرٌ بالتكلفة نفسِها
/// تمتلئ بالترتيب. وسطران متقاربان (10 ÷ 3 و3.333) قد تُنسب قطعةُ أحدهما إلى
/// الآخر، فما لا يسعه السطرُ ينتقل إلى جاره: مجموعُ المردود من الصنف لا ينقص.
Map<int, double> returnedQuantityByPurchaseLine({
  required List<PurchaseInvoiceItem> originalItems,
  required List<StockMovement> movements,
}) {
  final netByProductCost = <(int, double), double>{};
  final unplaced = <int, double>{};
  for (final movement in movements) {
    double? nearest;
    for (final item in originalItems) {
      if (item.productId != movement.productId) continue;
      if (nearest == null ||
          (item.unitCost - movement.unitCost).abs() <
              (nearest - movement.unitCost).abs()) {
        nearest = item.unitCost;
      }
    }
    if (nearest == null) continue;
    netByProductCost.update(
      (movement.productId, nearest),
      (net) => net - movement.quantity,
      ifAbsent: () => -movement.quantity,
    );
    unplaced.update(
      movement.productId,
      (net) => net - movement.quantity,
      ifAbsent: () => -movement.quantity,
    );
  }
  final returned = <int, double>{};
  for (final item in originalItems) {
    final key = (item.productId, item.unitCost);
    final available = netByProductCost[key] ?? 0.0;
    final quantity = available > item.quantity ? item.quantity : available;
    if (quantity <= 0.001) continue;
    returned[item.id] = quantity;
    netByProductCost[key] = available - quantity;
    unplaced[item.productId] = unplaced[item.productId]! - quantity;
  }
  for (final item in originalItems) {
    final rest = unplaced[item.productId] ?? 0.0;
    if (rest.abs() <= 0.001) continue;
    final placed = returned[item.id] ?? 0.0;
    final quantity = (placed + rest).clamp(0.0, item.quantity).toDouble();
    unplaced[item.productId] = rest - (quantity - placed);
    if (quantity <= 0.001) {
      returned.remove(item.id);
    } else {
      returned[item.id] = quantity;
    }
  }
  return returned;
}

extension PurchaseReturnValues on AppDatabase {
  /// [returnedQuantityByPurchaseLine] لفاتورةٍ محفوظة.
  Future<Map<int, double>> purchaseReturnedByLine(int invoiceId) async {
    final movements = await (select(stockMovements)
          ..where((m) =>
              m.referenceId.equals(invoiceId) &
              m.deletedAt.isNull() &
              m.referenceType
                  .isIn(const ['purchase_return', 'purchase_return_reverse'])))
        .get();
    if (movements.isEmpty) return const {};
    return returnedQuantityByPurchaseLine(
      originalItems: await getPurchaseInvoiceItems(invoiceId),
      movements: movements,
    );
  }
}
