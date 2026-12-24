// حمولةُ دفعِ البيعة إلى الخادم: سطورُ الفاتورة غيرِ الصادرة من الكاشير.
// خرجت من المنسّق (سقف الحجم).
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/entities/sync_dtos.dart';
import '../database/database.dart';

Future<List<SyncSaleItem>> buildNonPosSyncItems(
  AppDatabase db,
  List<CartItemEntity> items,
) async {
  final syncItems = <SyncSaleItem>[];
  for (final item in items) {
    // السعرُ المُباع (عرض/وحدة/إضافات): الخادمُ يعيد الحسابَ منه.
    final price = item.customPrice ?? item.unitPrice;
    final itemSubtotal = price * item.quantity;
    final itemDiscount = itemSubtotal * (item.discountPercent / 100);
    final product = await db.getProductById(item.productId);
    syncItems.add(SyncSaleItem(
      productId: item.productId,
      quantity: item.quantity,
      unitPrice: price,
      discount: item.discountPercent,
      taxRate: 0,
      taxAmount: item.taxAmount,
      total: itemSubtotal - itemDiscount + item.taxAmount,
      note: item.note,
      costPrice: product?.costPrice ?? 0,
      quantityInBase: item.quantityInBase,
      offerId: item.offerId,
    ));
  }
  return syncItems;
}
