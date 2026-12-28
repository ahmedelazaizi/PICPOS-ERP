// DEL-1: answers of the product endpoints about deleting a product.
// Kept out of `api_product_handler.dart` (file-size ratchet).
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import '../../data/database/product_deletion.dart';
import 'api_handler_base.dart';

Response _conflict(String code, String message) => Response(
      409,
      body: jsonEncode({
        'success': false,
        'error': message,
        'message': message,
        'code': code,
      }),
      headers: {'Content-Type': 'application/json'},
    );

/// Deletes [productId] on the main and announces it; the 409 naming the
/// documents that use it when it must stay, `null` when it is gone.
Future<Response?> deleteProductOnHost(AppDatabase db, int productId) async {
  try {
    await ApiHandlerBase.withBroadcast<void>(
      endpointLabel: 'deleteProduct',
      tables: const {
        'products',
        'product_barcodes',
        'product_units',
        'warehouse_prices',
      },
      body: () => db.deleteProduct(productId),
    );
    return null;
  } on ProductInUseException catch (e) {
    return _conflict(ProductInUseException.code, e.message);
  }
}

/// An edit that arrives after the product was deleted is refused: writing it
/// would bring back half of the item.
Response productDeletedResponse() => _conflict(
      'PRODUCT_DELETED',
      tr('هذا الصنف محذوف من الجهاز الرئيسي ولا يمكن تعديله.'),
    );
