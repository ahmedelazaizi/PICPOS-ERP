import '../../services/generators/base_generator.dart' show InvoiceItem;
import '../../data/database/database.dart';
import '../../domain/entities/product_entity.dart';
import '../models/document_record.dart';
import '../models/sales_return_refund_split.dart' show ReturnRefundMode;

/// Data structure for return receipt printing
class ReturnPrintData {
  final ReceiptSettingData receiptSettings;
  final List<InvoiceItem> items;
  final String paymentMethod;
  final double cashRefund;
  final double bankRefund;
  final String? customerName;
  final String? loyaltyDetails;

  String? notesFor(String? reason) {
    final parts = [
      reason,
      loyaltyDetails,
    ].whereType<String>().where((text) => text.isNotEmpty).toList();
    return parts.isEmpty ? null : parts.join('\n');
  }

  /// The actual SRET-N voucher number produced by this return — looked up
  /// from the ledger rows written during `processSalesReturn`. When a
  /// print is triggered from history this still resolves correctly to the
  /// latest voucher for the invoice. Falls back to `'SRET-<invoice>'` if
  /// no voucher row exists yet (shouldn't happen in normal flows).
  final String? returnVoucherNumber;

  ReturnPrintData({
    required this.receiptSettings,
    required this.items,
    required this.paymentMethod,
    required this.cashRefund,
    required this.bankRefund,
    this.customerName,
    this.loyaltyDetails,
    this.returnVoucherNumber,
  });
}

/// Interface for Sales and Purchase Returns repository
abstract class IReturnsRepository {
  /// Load sales invoices for return with filters
  ///
  /// [allowedBranchIds] — سقفُ نطاق الفرع، كما في [getSalesReturnHistory]
  /// (‏Spec 151 Track-3). بدونه يرى كاشيرُ فرعٍ فواتيرَ فرعٍ آخرَ ويرتجعها،
  /// فيعود المخزونُ لمخزنِ الفاتورة الأصليّة بينما يخرج النقدُ من درجِ فرعِ
  /// ورديّته هو — مخزونٌ في فرعٍ ونقدٌ في آخر (مواصفة 2026-08-18 §٣‑١٢).
  /// `null` = وصولٌ كامل (مديرُ نظام).
  Future<List<SalesInvoiceData>> getInvoicesForReturn({
    required DateTime fromDate,
    required DateTime toDate,
    Set<int>? allowedBranchIds,
  });

  /// Load purchase invoices for return with filters.
  ///
  /// البند 7 — [supplierId] / [productId] / [invoiceNumberLike] are applied in
  /// SQL, not over an already-truncated page (see PurchaseDao docs).
  Future<List<PurchaseInvoiceData>> getInvoicesForPurchaseReturn({
    required DateTime fromDate,
    required DateTime toDate,
    int? supplierId,
    int? productId,
    String? invoiceNumberLike,
  });

  /// Get items for a specific sales invoice
  Future<List<SalesInvoiceItem>> getSalesInvoiceItems(int invoiceId);

  /// Get items for a specific purchase invoice
  Future<List<PurchaseInvoiceItem>> getPurchaseInvoiceItems(int invoiceId);

  /// Get already returned quantity for an invoice item
  Future<double> getReturnedQuantityForInvoiceItem({
    required int invoiceId,
    required int productId,
  });

  /// Batch version — returns `{productId: totalReturnedQty}` for ALL items of
  /// the invoice in a single query. Use this when loading the sales-returns
  /// invoice picker to avoid the N+1 freeze.
  Future<Map<int, double>> getReturnedQuantitiesForInvoice(int invoiceId);

  Future<bool> processSalesReturn({
    required SalesInvoiceData invoice,
    required Map<int, double> returnQuantities,
    required Map<int, ProductEntity> productCache,
    String? reason,
    required int userId,
    required String userName,
    bool isFullReturn = false,
    bool isDamaged = false,
    // DEFECT-006 — الإنفاذ في الخدمة: `pos_return` (أو `pos_exchange` لشقّ
    // مردود الاستبدال). [approverUserId] موافقةُ مسؤول؛ [permissionsPreVerified]
    // لمساراتٍ خادميةٍ أُقِرّت صلاحيتُها قبل الوصول (سحابة/أوامر إدارة).
    int? approverUserId,
    bool permissionsPreVerified = false,
    bool viaExchange = false,
    // البند 8: deferred = اعتمادٌ بلا صرف نقديّ (الافتراضيّ immediate).
    ReturnRefundMode refundMode = ReturnRefundMode.immediate,
  });

  /// Cancel an existing sales return
  Future<void> cancelSalesReturn({
    required SalesInvoiceData invoice,
    required int userId,
    required String userName,
    String? reason,
  });

  /// Get sales return history (invoices with return status)
  ///
  /// [allowedBranchIds] — authoritative branch-scope cap (Spec 151 Track-3):
  /// null = full access, {} = fail-closed (no rows), {ids} = those branches
  /// OR NULL-branch (shared/head-office) rows.
  Future<List<SalesInvoiceData>> getSalesReturnHistory({
    required DateTime fromDate,
    required DateTime toDate,
    Set<int>? allowedBranchIds,
  });

  /// Sales return history for the «سجل المرتجعات» dialog — normalised over
  /// BOTH persisted return shapes (separate `sale_type='return'` document, or
  /// a flipped original + `safe_transactions`), so a return processed on a
  /// standalone/server install shows up the same way a purchase return does.
  ///
  /// [getSalesReturnHistory] above only sees the return-document shape and is
  /// therefore empty on standalone installs; prefer this method for any
  /// user-facing "list the returns" view.
  Future<List<SalesReturnHistoryEntry>> getSalesReturnHistoryEntries({
    required DateTime fromDate,
    required DateTime toDate,
    Set<int>? allowedBranchIds,
  });

  /// Get purchase return history
  ///
  /// [allowedBranchIds] — authoritative branch-scope cap (Spec 151 Track-3):
  /// null = full access, {} = fail-closed (no rows), {ids} = those branches
  /// OR NULL-branch (shared/head-office) rows.
  /// سجلُّ مردودات المشتريات — **من `purchase_returns` بتاريخ المردود**.
  ///
  /// ⚠️ **ولا تُستبدَل بها [getPurchaseReturnHistory] أدناه بلا قياس**:
  /// تلك تقرأ **فواتيرَ** لها مردودات (وتُستعمل في تقرير المردودات
  /// وحوارِ السجلّ القديم)، وهذه تقرأ **المردوداتِ** أنفسَها. المخرَجان
  /// مختلفان لا نسختان.
  Stream<List<PurchaseReturnRecord>> watchPurchaseReturnRecords({
    DateTime? from,
    DateTime? to,
    Set<int>? branchIds,
    String? search,
  });

  Future<List<PurchaseInvoiceData>> getPurchaseReturnHistory({
    required DateTime fromDate,
    required DateTime toDate,
    Set<int>? allowedBranchIds,
  });

  /// Get print data for a sales return
  Future<ReturnPrintData?> getSalesReturnPrintData({
    required String invoiceNumber,
    required double returnTotal,
    SalesInvoiceData? selectedInvoice,
    List<SalesInvoiceItem>? invoiceItems,
    Map<int, ProductEntity>? productCache,
    Map<int, double>? returnQuantities,
  });
}
