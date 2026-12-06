/// الصنفُ الذي سُجِّل لتوّه من فاتورة المشتريات، بشكلِ سطر النموذج الحيّ.
///
/// يقرأ الصنفَ المحفوظَ من القاعدة (النسبةُ التي سجّلها حوارُ الصنف على الصنف)
/// ليُدرَج سطراً بنسبته — فتُحفَظ النسبةُ على الصنف **وعلى السطر** معاً.
library;

import '../data/database/database.dart';
import '../domain/models/picpos_invoice_draft.dart';

/// `null` إن لم يُوجَد الصنفُ (لا يحدث بعد حفظٍ ناجح، لكن لا نفترض).
Future<PicPosProductOption?> purchaseOptionForNewProduct(
  AppDatabase db, {
  required int productId,
  required double costPrice,
}) async {
  final product = await db.getProductById(productId);
  if (product == null) return null;
  final exempt =
      (await db.getTaxExemptProductIds([productId])).contains(productId);
  return PicPosProductOption(
    id: product.id,
    name: product.name,
    sub: product.barcode ?? '',
    salePrice: product.salePrice,
    costPrice: costPrice,
    categoryId: product.categoryId,
    taxRate: product.taxRate,
    taxExempt: exempt,
    barcode: product.barcode ?? '',
    trackExpiry: product.trackExpiry,
  );
}
