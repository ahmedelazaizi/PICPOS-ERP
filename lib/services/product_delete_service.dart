// DEL-1: deleting a product from the items screen, on every kind of device.
//
//  * main / standalone: the permission, then check and delete in one transaction;
//  * client: this device's own documents first (they may not have reached the
//    main yet), then the main decides, and only its "yes" hides the item here.
import 'dart:async' show TimeoutException;
import 'dart:io' show SocketException;

import 'package:http/http.dart' as http show ClientException;

import '../core/i18n/tr.dart';
import '../core/permissions/permission_codes.dart';
import '../data/database/database.dart';
import '../data/database/product_deletion.dart';
import '../data/database/sync_interceptor.dart';
import '../data/repositories/ambient_permission_gate.dart';
import 'client_write_interceptor.dart';
import 'write_router.dart';

/// A product that stayed, and why.
typedef ProductDeleteFailure = ({int id, String name, String reason});

/// What a bulk delete did.
class ProductBulkDeleteResult {
  const ProductBulkDeleteResult({required this.deleted, required this.failures});

  final Set<int> deleted;
  final List<ProductDeleteFailure> failures;
}

class ProductDeleteService {
  const ProductDeleteService(this._db);

  final AppDatabase _db;

  /// `null` when [productId] was deleted, otherwise the reason to show.
  Future<String?> delete(int productId) async => (await _delete(productId)).reason;

  Future<({String? reason, bool mainIsDown})> _delete(int productId) async {
    try {
      if (SyncInterceptor.isClientMode) {
        await _deleteThroughMain(productId);
      } else {
        await _db.requireAmbientPermission(
            PermissionCodes.productsDelete, 'حذف صنف');
        await _db.deleteProduct(productId);
      }
      return (reason: null, mainIsDown: false);
    } catch (error) {
      return (
        reason: _reasonOf(error),
        mainIsDown: error is SocketException ||
            error is TimeoutException ||
            error is http.ClientException,
      );
    }
  }

  /// Every item is judged on its own: one that must stay does not stop the rest.
  /// Only a main that does not answer does: waiting for its timeout once per
  /// selected item would freeze the screen, so the rest get the same reason.
  Future<ProductBulkDeleteResult> deleteEach(Iterable<int> productIds) async {
    final deleted = <int>{};
    final failures = <ProductDeleteFailure>[];
    String? mainIsDown;
    for (final id in productIds.toList()) {
      var reason = mainIsDown;
      if (reason == null) {
        final outcome = await _delete(id);
        reason = outcome.reason;
        if (outcome.mainIsDown) mainIsDown = reason;
      }
      if (reason == null) {
        deleted.add(id);
      } else {
        final row = await (_db.select(_db.products)
              ..where((p) => p.id.equals(id)))
            .getSingleOrNull();
        failures.add((id: id, name: row?.name ?? '#$id', reason: reason));
      }
    }
    return ProductBulkDeleteResult(deleted: deleted, failures: failures);
  }

  Future<void> _deleteThroughMain(int productId) async {
    // The browser reads the main's own database, read-only.
    final hasLocalCopy = !WriteRouter.isWebClient;
    if (hasLocalCopy) {
      final usages = await _db.findProductUsages(productId);
      if (usages.isNotEmpty) {
        final product = await _db.getProductById(productId);
        throw ProductInUseException(
          productId: productId,
          productName: product?.name ?? '#$productId',
          usages: usages,
        );
      }
    }
    await ClientWriteInterceptor.deleteProduct(productId);
    if (hasLocalCopy) await _db.applyConfirmedProductDeletion(productId);
  }

  static String _reasonOf(Object error) {
    if (error is ProductInUseException) return error.message;
    if (error is PermissionDeniedException) {
      return tr('ليس لديك صلاحية حذف الأصناف.');
    }
    final refusal = serverRejectionOf(error);
    if (refusal != null) {
      return refusal.isPermissionDenied
          ? tr('ليس لديك صلاحية حذف الأصناف.')
          : refusal.message;
    }
    if (SyncInterceptor.isClientMode) {
      return tr(
          'لم يؤكّد الجهاز الرئيسي الحذف فبقي الصنف كما هو. تأكّد من الاتصال ثم أعد المحاولة.');
    }
    return tr('فشل حذف المنتج: {e}', {'e': error});
  }
}
