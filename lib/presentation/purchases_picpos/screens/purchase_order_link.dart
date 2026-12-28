// «ربط أمر شراء» من داخل فاتورة المشتريات: أيُّ الأوامر يُعرَض، وكيف تصير
// بنودُه بنودَ فاتورة.
import '../../../core/i18n/tr.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/picpos_invoice_draft.dart';
import '../../../domain/repositories/purchase_orders_repository.dart';

/// الأوامرُ الصالحةُ للسحب: لم تُفوتَر، وليست ملغاة، ولا استلامَ مخزنيٌّ عليها
/// (‏WH-001: ذاك يُفوتَر من «استلامات المخازن» وحدَها، والمحرّكُ يرفض سحبَه).
Future<List<PicPosPurchaseOrderOption>> loadLinkablePurchaseOrders(
  PurchaseOrdersRepository repo, {
  required Map<int, String> supplierNames,
}) async {
  final rows = await repo
      .watchPurchaseOrders()
      .first
      .timeout(const Duration(seconds: 10));
  final received = await repo.orderIdsWithReceipts();
  final options = <PicPosPurchaseOrderOption>[];
  for (final o in rows) {
    // الرابطُ هو واقعةُ الاستهلاك، لا الحالة.
    if (o.convertedToInvoiceId != null) continue;
    if (o.status == 'cancelled') continue;
    if (received.contains(o.id)) continue;
    options.add(PicPosPurchaseOrderOption(
      id: o.id,
      orderNumber: o.orderNumber,
      supplierId: o.supplierId,
      supplierName: supplierNames[o.supplierId] ??
          tr('مورد #{p0}', {'p0': o.supplierId}),
      orderDate: o.orderDate,
      total: o.total,
      warehouseId: o.warehouseId,
      costCenterId: o.costCenterId,
    ));
  }
  return options;
}

/// بنودُ الأمر كما تدخل الفاتورة. صنفٌ غيرُ متاحٍ في الفاتورة يُسقَط سطرُه.
List<PicPosInvoiceLine> purchaseOrderInvoiceLines(
  List<PurchaseOrderItem> items,
  Map<int, Product> products,
) => [
  for (final it in items)
    if (products[it.productId] case final product?)
      PicPosInvoiceLine(
        productId: it.productId,
        productName: product.name,
        categoryId: product.categoryId,
        quantity: it.quantity,
        unitPrice: it.unitCost,
        discount: it.discount,
        trackExpiry: product.trackExpiry,
        taxRate: it.taxRate,
        // سطرٌ بلا ضريبةٍ في الأمر يبقى بلا ضريبةٍ في الفاتورة.
        taxEnabled: it.taxAmount > 0,
      ),
];
