// ApiHandler - التحويل الجزئي والإلغاء بسبب للطلب والعرض (schema 201 P3-ج2).
part of '../api_handler.dart';

/// الكتابةُ على المضيف فقط. المسارُ `.../<id>/convert` وأخواتُه لا تتعارض مع
/// `PUT /api/sales-orders/<id>/status` (مسارُ تغيير الحالة القائم).
extension ApiHandlerSalesConversionRoutes on ApiHandler {
  void _registerSalesConversionRoutes(Router router) {
    final h = ApiSalesConversionHandler(_db, _wsClients);
    router.post('/api/sales-orders/<id>/convert', h.convertOrder);
    router.post('/api/sales-orders/<id>/cancel', h.cancelOrder);
    router.post('/api/quotations/<id>/convert-to-order', h.convertQuotation);
    router.post('/api/quotations/<id>/cancel', h.cancelQuotation);
    router.put('/api/quotations/<id>/followup', h.setFollowup);
  }
}
