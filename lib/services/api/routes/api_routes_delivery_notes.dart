// ApiHandler - إذن التسليم (schema 201، §2-ج): الكتابة على المضيف فقط.
part of '../api_handler.dart';

/// مسارات إذن التسليم. **لا PUT ولا DELETE** (لا تعديلَ بعد الإصدار). المساران
/// الثابتان (`invoice-search`، `invoice/<id>`) قبل `/<id>` كي لا يلتقطهما.
extension ApiHandlerDeliveryNoteRoutes on ApiHandler {
  void _registerDeliveryNoteRoutes(Router router) {
    final notes = ApiDeliveryNotesHandler(_db, _wsClients);
    router.get('/api/delivery-notes', notes.list);
    router.get('/api/delivery-notes/invoice-search', notes.searchInvoices);
    router.get('/api/delivery-notes/invoice/<id>', notes.getInvoice);
    router.get('/api/delivery-notes/<id>', notes.get);
    router.post('/api/delivery-notes', notes.issue);
    router.post('/api/delivery-notes/<id>/confirm', notes.confirm);
    router.post('/api/delivery-notes/<id>/cancel', notes.cancel);
  }
}
