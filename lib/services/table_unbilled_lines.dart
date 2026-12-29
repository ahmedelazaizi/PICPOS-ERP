// ما لم تصدر به فاتورةٌ من طلبٍ دُفع منه جزء.
//
// الدفعةُ لا تسمّي أصنافاً، وفاتورتُها تسمّيها: المتبقّي أسطرُ الطلب ناقصاً أسطرَ
// فواتير دفعاته. ومتى لم يطابق ذلك المدفوعَ لا يُخمَّن: يُرفَض قبل أيّ فاتورة،
// فلا يُباع صنفٌ مرّتين.
import 'package:drift/drift.dart';

import '../core/i18n/tr.dart';
import '../data/database/database.dart';
import '../domain/models/table_charge_check.dart';
import 'table_session_service.dart';

/// `معرّفُ سطر الطلب → الكميةُ` التي لم تصدر بها فاتورة.
///
/// يرمي [TableTransitionException] إن لم تكن فواتيرُ الدفعات بقيمة المدفوع، أو لم
/// توجد أسطرُها على أسطر الطلب.
Future<Map<int, double>> unbilledTableQuantities(
  AppDatabase db,
  TableSessionService session,
  int orderId,
) async {
  final order = await (db.select(db.tableOrders)
        ..where((o) => o.id.equals(orderId)))
      .getSingle();
  // المحجوزُ من [TableOrder.paidAmount] ولا فاتورةَ له بعد.
  if ((await session.pendingReservations(orderId)).isNotEmpty) {
    throw TableTransitionException(
        tr('على الطلب دفعة معلّقة لم تُحسم. احسمها أولاً.'));
  }
  final ids = {
    for (final p in await session.paymentsFor(orderId)) ?p.invoiceId,
  };
  final invoices = await (db.select(db.salesInvoices)
        ..where((i) => i.id.isIn(ids) & i.deletedAt.isNull()))
      .get();
  final lines = await (db.select(db.salesInvoiceItems)
        ..where((i) => i.invoiceId.isIn(ids) & i.deletedAt.isNull()))
      .get();

  final billed = invoices.fold<int>(0, (s, i) => s + tableMoneyUnits(i.total));
  final paid = tableMoneyUnits(order.paidAmount);
  // فاتورةٌ واحدةٌ لعدّة حصصٍ سُجِّل بعضُها: أصنافُها كلُّها صدرت.
  if (billed > paid) {
    throw TableTransitionException(tr(
        'فاتورة الدفعة السابقة تشمل المتبقي أيضاً. أكمل من «تقسيم الفاتورة».'));
  }
  final withLines = {for (final l in lines) l.invoiceId};
  if (billed < paid || !invoices.every((i) => withLines.contains(i.id))) {
    throw TableTransitionException(tr(
        'فواتير الدفعات السابقة ليست كاملة على هذا الجهاز. حصّل المتبقي من الجهاز الرئيسي.'));
  }

  final rows = await db.getTableOrderItems(orderId)
    ..sort((a, b) => a.id.compareTo(b.id));
  // بأجزاء الألف: حصّةُ ثلثٍ من صنفٍ لا تترك كسراً عشريّاً.
  int units(double quantity) => (quantity * 1000).round();
  final left = {for (final r in rows) r.id: units(r.quantity)};
  final unmatched = [for (final l in lines) units(l.quantity)];

  // سطرٌ بنصّه أولاً، ثم ما بقي بصنفه ووحدته وسعره.
  for (final byNote in const [true, false]) {
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      for (final row in rows) {
        if (unmatched[i] <= 0) break;
        if (row.productId != line.productId ||
            row.unitName != line.unitName ||
            row.quantityInBase != line.quantityInBase ||
            tableMoneyUnits(row.unitPrice) != tableMoneyUnits(line.unitPrice) ||
            (byNote &&
                (row.notes?.trim() ?? '') != (line.note?.trim() ?? ''))) {
          continue;
        }
        final take =
            unmatched[i] < left[row.id]! ? unmatched[i] : left[row.id]!;
        unmatched[i] -= take;
        left[row.id] = left[row.id]! - take;
      }
    }
  }
  final remaining = {
    for (final e in left.entries)
      if (e.value > 0) e.key: e.value / 1000,
  };
  if (unmatched.any((q) => q > 0) || remaining.isEmpty) {
    throw TableTransitionException(tr(
        'أصناف الفواتير السابقة لا تطابق أصناف الطلب. أكمل من «تقسيم الفاتورة».'));
  }
  return remaining;
}
