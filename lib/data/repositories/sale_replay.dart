// H7 · إعادةُ إرسال البيعة بالـ`globalId` نفسه على المسار المحلّيّ، بمقارنة
// المحتوى التي يعتمدها الخادم (`ApiSalesHandler._duplicateAfterRace`).
import '../../core/logging/diagnostic_logger.dart';
import '../../domain/repositories/sales_repository.dart';
import '../database/database.dart';

/// بصمةُ المحتوى المشتركة مع الخادم (M7): الإجماليُّ بتسامح 0.01 وعددُ البنود.
/// `null` = متطابقة أو لا معلومةَ للمقارنة.
String? saleContentMismatch({
  required double? sentTotal,
  required double storedTotal,
  required int? sentItems,
  required int? storedItems,
}) {
  final diffs = <String>[];
  if (sentTotal != null && (sentTotal.abs() - storedTotal.abs()).abs() > 0.01) {
    diffs.add('total sent=$sentTotal stored=$storedTotal');
  }
  if (sentItems != null && storedItems != null && sentItems != storedItems) {
    diffs.add('items sent=$sentItems stored=$storedItems');
  }
  return diffs.isEmpty ? null : diffs.join(', ');
}

/// الفاتورةُ المحفوظة بمعرّف [request] نجاحاً بلا أثرٍ ثانٍ، أو فشلٌ صريح
/// (`globalId_conflict`) إن كانت بيعةً أخرى. `null` ⇒ لا فاتورةَ بهذا المعرّف،
/// فيستمرّ البيعُ أو يبقى خطؤه الأصليّ.
Future<SaleResult?> replayedSale(
  AppDatabase db,
  SaleRequest request,
  double total,
) async {
  final gid = request.globalId;
  if (gid == null || gid.isEmpty) return null;
  try {
    final row = await (db.select(db.salesInvoices)
          ..where((s) => s.globalId.equals(gid))
          ..limit(1))
        .getSingleOrNull();
    if (row == null) return null;
    final lines = await (db.select(db.salesInvoiceItems)
          ..where((i) => i.invoiceId.equals(row.id)))
        .get();
    String lineKey(int productId, double quantity, double inBase) =>
        '$productId:${quantity.toStringAsFixed(3)}:${inBase.toStringAsFixed(3)}';
    final sent = [
      for (final i in request.items)
        lineKey(i.productId, i.quantity, i.quantityInBase),
    ]..sort();
    final stored = [
      for (final i in lines)
        lineKey(i.productId, i.quantity, i.quantityInBase),
    ]..sort();
    // بلا عميل: المحفوظُ إمّا بلا طرفٍ أو «عميل نقدي» الذي رُبطت به البيعة.
    final sameParty = request.customerId == row.customerId ||
        (request.customerId == null &&
            await db.isCashCustomer(row.customerId));
    final mismatch = [
      ?saleContentMismatch(
        sentTotal: total,
        storedTotal: row.total,
        sentItems: sent.length,
        storedItems: stored.length,
      ),
      if (sent.join('|') != stored.join('|')) 'lines',
      if (!sameParty) 'party',
      if (request.warehouseId != row.warehouseId) 'warehouse',
      if (request.saleType != row.saleType) 'saleType',
    ].join(', ');
    await DiagnosticLogger.log(
      'SALE-LOCAL',
      'replayed globalId=$gid invoice=${row.invoiceNumber} '
          '${mismatch.isEmpty ? 'returning original' : 'conflict: $mismatch'}',
    );
    if (mismatch.isNotEmpty) {
      return SaleResult.failure(
        'globalId_conflict: المعرّف مستعمَل للفاتورة ${row.invoiceNumber} '
        'بمحتوى مختلف ($mismatch) — لم يُحفظ شيء.',
      );
    }
    return SaleResult.success(
      invoiceId: row.id,
      invoiceNumber: row.invoiceNumber,
      totals: null,
    );
  } catch (e) {
    // لا يحجب الخطأَ الأصليّ (مثلاً معاملةٌ خارجيّةٌ أبطلها PostgreSQL).
    await DiagnosticLogger.log(
        'SALE-LOCAL', 'replay lookup failed globalId=$gid: $e');
    return null;
  }
}
