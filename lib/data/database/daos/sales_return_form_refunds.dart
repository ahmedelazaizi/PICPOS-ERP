// استردادُ «الشكل أ» (قلبُ حالة الأصل + حركةُ خزينة `sales_return`) على فواتيرَ
// تشير إليها أيضاً وثائقُ مرتجعٍ (الشكل ب). ملفٌّ مستقلٌّ لا `part`: يُبقي
// `sales_dao.dart` تحت سقف حجمه.
import 'package:drift/drift.dart';

import '../database.dart';

extension SalesReturnFormRefunds on AppDatabase {
  /// مجموعُ حركات الخزينة `sales_return` لكلّ فاتورةٍ في [originalIds]،
  /// **من هذا المصدر وحدَه** (بلا وثائق الشكل ب التي تُحصى وثيقةً وثيقة).
  ///
  /// فاتورةٌ لها مرتجعُ استمارةٍ ومرتجعُ كاشير معاً تحمل الشكلين: الوثيقةُ سجلٌّ
  /// والاستردادُ سجلٌّ آخر — ولا يُسقَط أحدهما لأنّ الآخر يشير إلى الأصل.
  /// الملغى مطروح، والفواتيرُ بلا استردادٍ باقٍ لا تظهر في الخريطة. نفسُ شرطِ
  /// `getReturnedAmountsForInvoices` (`deleted_at IS NULL`).
  Future<Map<int, double>> formRefundsByOriginal(Iterable<int> originalIds) async {
    final ids = originalIds.toList();
    if (ids.isEmpty) return const {};
    final rows = await customSelect(
      "SELECT reference_id AS id, COALESCE(SUM(CASE WHEN reference_type = 'sales_return' "
      'THEN amount ELSE -amount END), 0) AS total '
      'FROM safe_transactions '
      "WHERE reference_type IN ('sales_return', 'sales_return_reverse') "
      'AND deleted_at IS NULL '
      'AND reference_id IN (${List.filled(ids.length, '?').join(',')}) '
      'GROUP BY reference_id',
      variables: [for (final id in ids) Variable.withInt(id)],
      readsFrom: {safeTransactions},
    ).get();
    return {
      for (final r in rows)
        if (((r.data['total'] as num?)?.toDouble() ?? 0) > 0)
          r.data['id'] as int: (r.data['total'] as num).toDouble(),
    };
  }
}
