// حمولةُ دفعِ البيعة إلى الخادم: سطورُ الفاتورة غيرِ الصادرة من الكاشير.
// خرجت من المنسّق (سقف الحجم).
import '../../core/utils/financial_utils.dart';
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/entities/sync_dtos.dart';
import '../database/database.dart';
import 'line_config_loader.dart';

/// سطرُ [item] كما يُدفع: الخادمُ يعيد حسابَه من السعر المُباع.
Future<SyncSaleItem> _syncItem(
  AppDatabase db,
  CartItemEntity item, {
  required double taxRate,
  required double taxAmount,
  required double total,
  String? parentLineGlobalId,
}) async {
  final product = await db.getProductById(item.productId);
  return SyncSaleItem(
    productId: item.productId,
    quantity: item.quantity,
    unitPrice: item.effectivePrice,
    discount: item.discountPercent,
    taxRate: taxRate,
    taxAmount: taxAmount,
    total: total,
    note: item.note,
    costPrice: product?.costPrice ?? 0,
    quantityInBase: item.quantityInBase,
    offerId: item.offerId,
    priceListId: item.priceListId,
    priceChannel: item.priceChannel,
    unitName: item.selectedUnitName,
    config: await db.soldConfigOf(item),
    parentLineGlobalId: parentLineGlobalId,
  );
}

/// سطورُ بيعة الكاشير بصافيها وضريبتها المحسوبَين على الفاتورة كلِّها.
Future<List<SyncSaleItem>> buildPosSyncItems(
  AppDatabase db,
  List<CartItemEntity> items, {
  required List<double> nets,
  required List<double> taxes,
  required List<double> rates,
  required String invoiceGid,
}) async {
  final meals = comboLineGids(items, invoiceGid);
  return [
    for (final (i, item) in items.indexed)
      await _syncItem(db, item,
          taxRate: rates[i],
          taxAmount: taxes[i],
          total: FinancialUtils.round(nets[i] + taxes[i]),
          parentLineGlobalId: meals.parent[i]),
  ];
}

Future<List<SyncSaleItem>> buildNonPosSyncItems(
  AppDatabase db,
  List<CartItemEntity> items,
) async {
  final syncItems = <SyncSaleItem>[];
  for (final item in items) {
    final itemSubtotal = item.effectivePrice * item.quantity;
    final itemDiscount = itemSubtotal * (item.discountPercent / 100);
    syncItems.add(await _syncItem(
      db,
      item,
      taxRate: 0,
      taxAmount: item.taxAmount,
      total: itemSubtotal - itemDiscount + item.taxAmount,
    ));
  }
  return syncItems;
}
