// ضريبةُ مرتجعٍ جزئيٍّ لسطرِ فاتورةٍ — الرابطُ بين القاعدة الخالصة
// (`returnLineTax`) وما رُدَّ سابقاً من الفاتورة. ملفٌّ عاديّ (ليس `part`).
import '../../core/constants/app_constants.dart';
import '../../domain/models/return_line_tax.dart';
import 'database.dart';

/// دالّةٌ تعيد ضريبةَ إرجاعِ [qty] من سطرٍ، بقاعدةٍ واحدة (تقريبٌ مرةً واحدة،
/// والأخيرُ يأخذ المتبقّي) محسوبةً على ما رُدَّ من فاتورة [invoiceId] قبلُ.
Future<double Function(SalesInvoiceItem item, double qty)>
    returnLineTaxProrator(
  AppDatabase db,
  int invoiceId,
  List<SalesInvoiceItem> items,
) async {
  final prev = previouslyReturnedByLine(
    lines: [
      for (final i in items)
        (
          id: i.id,
          productId: i.productId,
          quantity: i.quantity,
          qtyInBase: i.quantityInBase,
        ),
    ],
    returnedBaseByProduct: await db.getReturnedQuantitiesForInvoice(invoiceId),
  );
  return (SalesInvoiceItem item, double qty) => returnLineTax(
        lineTax: item.taxAmount,
        lineQty: item.quantity,
        returnQty: qty,
        previouslyReturnedQty: prev[item.id] ?? 0.0,
        decimalPlaces: AppConstants.decimalPlaces,
      );
}