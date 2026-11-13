// إلغاءُ مرتجع مشتريات معتمَد — بلاغ المختبِر: «لا يمكن عرضه أو حذفه».
//
// الإلغاءُ = **تعديلُ المرتجع إلى صفر** عبر `editPurchaseReturn` القائم
// (عكسُ المخزون + قيدٌ مقابل + عكسُ رصيد المورّد/الخزنة + إبطالُ مستند
// `purchase_returns`) — لا مسارَ عكسٍ ثانٍ (مصيدةُ النسخ). ويضيف هذا الملفُّ
// ما ينقص: سببٌ إلزاميّ، رفضُ الإلغاء المزدوج، وسجلُّ نشاط.
//
// ⚠️ مفتاحُ المرتجع في المحرّك هو **الفاتورة**: الإلغاءُ يعكس صافيَ ما رُدّ
// على الفاتورة (كلَّ مرتجعاتها). وسياسةُ تكلفة المنتج لم تُمسّ — المسارُ نفسُه.
import '../core/permissions/permission_codes.dart';
import '../data/database/database.dart';
import '../domain/repositories/purchases_repository.dart';

class PurchaseReturnCancelException implements Exception {
  const PurchaseReturnCancelException(this.message);
  final String message;
  @override
  String toString() => message;
}

class PurchaseReturnCancelService {
  PurchaseReturnCancelService(this._db, this._repo);
  final AppDatabase _db;
  final PurchasesRepository _repo;

  /// يلغي صافيَ مرتجعات [invoiceId]. يرمي [PurchaseReturnCancelException]
  /// بلا سبب أو بلا مرتجعٍ قائم (إلغاءٌ مزدوج)، وتُرمى رسالةُ الفترة المقفلة
  /// من `editPurchaseReturn`.
  Future<void> cancel({
    required int invoiceId,
    required String reason,
    required int? userId,
    String userName = '',
  }) async {
    // AUTHZ: الإلغاءُ يتطلّب purchases_return_delete على مستوى الخدمة لا الزرّ فقط.
    // userId null/0 = مسارُ النظام/المزامنة (اصطلاحُ BookingActionsService)؛ المدير يمرّ
    // عبر userHasPermission. يُفحص قبل أيّ قراءةٍ أو كتابة فلا أثرَ جانبيّ عند الرفض.
    if (userId != null && userId != 0 &&
        !await _db.userHasPermission(
            userId, PermissionCodes.purchasesReturnDelete)) {
      throw PermissionDeniedException(
        PermissionCodes.purchasesReturnDelete,
        'ليست لديك صلاحية إلغاء مرتجع المشتريات ().',
      );
    }
    final why = reason.trim();
    if (why.isEmpty) {
      throw const PurchaseReturnCancelException('سبب إلغاء المرتجع مطلوب');
    }
    final invoice = await _db.getPurchaseInvoiceById(invoiceId);
    if (invoice == null) {
      throw const PurchaseReturnCancelException('الفاتورة الأصلية غير موجودة');
    }
    final net = await _db.getPurchaseReturnedQtyByProduct(invoiceId);
    final before = net.values.fold<double>(0, (s, q) => s + q);
    if (before <= 0.0000001) {
      throw const PurchaseReturnCancelException(
        'لا مرتجع قائم على هذه الفاتورة (ملغى مسبقاً أو لم يُنفَّذ)',
      );
    }
    final items = await _db.getPurchaseInvoiceItemsWithProduct(invoiceId);
    final zero = [
      for (final pi in items)
        PurchaseReturnItem(
          itemId: pi.item.id,
          productId: pi.item.productId,
          returnQuantity: 0,
          unitCost: pi.item.unitCost,
          taxAmount: pi.item.taxAmount,
          originalQuantity: pi.item.quantity,
          quantityInBase: 1.0,
        ),
    ];
    await _repo.editPurchaseReturn(invoice: invoice, newReturnItems: zero);
    await _db.logActivity(
      userId: userId,
      userName: userName,
      action: 'cancel_purchase_return',
      entityType: 'purchase_return',
      entityId: invoiceId,
      description:
          'إلغاء مرتجع مشتريات فاتورة ${invoice.invoiceNumber} — السبب: $why',
      amount: before,
      branchId: null,
    );
  }
}
