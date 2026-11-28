import '../../data/database/database.dart';

abstract class ISalesOrdersRepository {
  /// Watch all sales orders
  Stream<List<SalesOrderData>> watchSalesOrders();

  /// Watch sales orders by status
  Stream<List<SalesOrderData>> watchSalesOrdersByStatus(String status);

  /// معرّفاتُ الطلبات المفوترِ بعضُها (`invoiced_qty` > 0) — لتسمية العرض.
  Stream<Set<int>> watchSalesOrderIdsWithInvoicedQty();

  /// Get single SO by ID
  Future<SalesOrderData?> getSalesOrderById(int id);

  /// Get items for a sales order
  Future<List<SalesOrderItem>> getSalesOrderItems(int orderId);

  /// Create a new sales order
  Future<int> createSalesOrder({
    int? customerId,
    required int warehouseId,
    required DateTime orderDate,
    DateTime? expectedDate,
    String? notes,
    int? costCenterId,
    required List<SalesOrderItemsCompanion> items,
    int? userId, // المنشئ (P5-أ: أساس منع الاعتماد الذاتي)
  });

  /// Update SO status
  /// [reason] إلزاميٌّ عند cancelled (يُرفض بدونه قبل أي إرسال)؛ [userId] لختم cancelled_by.
  Future<void> updateSalesOrderStatus(int orderId, String newStatus,
      {String? reason, int? userId});

  /// Delete a draft SO
  Future<void> deleteSalesOrder(int orderId);

  /// Convert SO to Sales Invoice
  Future<int> convertSOToInvoice(int orderId);
}
