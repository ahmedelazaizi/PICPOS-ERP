// مسارات إذن التسليم على المضيف (schema 201، §2-ج، أ-12).
// الكتابة على المضيف فقط (العميل يستدعي المضيف مباشرة): **لا صف في الصندوق
// الصادر**. والقواعد في `DeliveryNoteService` (مصدرٌ واحد مع المستودع المحلي).
//
//  GET  /api/delivery-notes                      القائمة            delivery_notes_view
//  GET  /api/delivery-notes/<id>                 إذنٌ بأسطره        delivery_notes_view (بفرع الإذن)
//  POST /api/delivery-notes                      إصدار              delivery_notes_issue (بفرع الفاتورة)
//  POST /api/delivery-notes/<id>/confirm         تأكيد تسليم        delivery_notes_confirm (بفرع الفاتورة)
//  POST /api/delivery-notes/<id>/cancel          إلغاء بسبب         delivery_notes_cancel (بفرع الفاتورة)
//  GET  /api/delivery-notes/invoice-search       بحث فواتير الإصدار delivery_notes_issue
//  GET  /api/delivery-notes/invoice/<id>         فاتورةٌ بمتبقّياتها delivery_notes_issue (بفرعها)
//
// **لا `PUT` ولا `DELETE`**: لا تعديلَ بعد الإصدار ولا مسارَ حذف. وكلُّ كودٍ
// يُفحص بفرع المستند عبر `documentBranchId` (فرعُ الفاتورة لا فرعُ الجهاز).
//
// 🔴 لا أثرَ مخزنيّاً ولا ماليّاً: لا يستدعي هذا الملفُّ المخزونَ ولا القيود.

import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/permissions/permission_codes.dart';
import '../delivery_note_service.dart';
import 'api_errors.dart';
import 'api_handler_base.dart';
import 'api_user_context.dart';

class ApiDeliveryNotesHandler extends ApiHandlerBase {
  ApiDeliveryNotesHandler(super.db, super.wsClients)
      : _service = DeliveryNoteService(db);

  final DeliveryNoteService _service;

  Response _fail(DeliveryNoteException e) => Response(
        e.status,
        body: json.encode({'error': e.message, 'code': e.code}),
        headers: const {'content-type': 'application/json'},
      );

  Future<Response> _guard(String label, Future<Response> Function() run) async {
    try {
      return await run();
    } on DeliveryNoteException catch (e) {
      return _fail(e);
    } on FormatException {
      return _fail(const DeliveryNoteException(
          400, kDeliveryBadRequest, 'جسم الطلب غير صالح'));
    } catch (e, st) {
      return ApiErrors.fail(e, label, st: st);
    }
  }

  Future<Map<String, dynamic>> _body(Request request) async {
    final raw = await request.readAsString();
    final Object? decoded = raw.trim().isEmpty ? <String, dynamic>{} : json.decode(raw);
    if (decoded is! Map<String, dynamic>) throw const FormatException('body');
    return decoded;
  }

  Future<Response> list(Request request) => _guard('Failed to list delivery notes', () async {
        final denied = await ApiUserCtx.requirePermission(
            request, db, PermissionCodes.deliveryNotesView);
        if (denied != null) return denied;
        final q = request.url.queryParameters['q'] ?? '';
        return Response.ok(
          json.encode({'notes': await _service.listNotes(query: q)}),
          headers: const {'content-type': 'application/json'},
        );
      });

  Future<Response> get(Request request, String id) =>
      _guard('Failed to read delivery note', () async {
        final noteId = int.tryParse(id);
        if (noteId == null) {
          return _fail(const DeliveryNoteException(
              404, kDeliveryNoNote, 'إذن التسليم غير موجود'));
        }
        final branch = await _service.noteBranch(noteId);
        final denied = await ApiUserCtx.requirePermission(
            request, db, PermissionCodes.deliveryNotesView,
            documentBranchId: branch);
        if (denied != null) return denied;
        final note = await _service.loadNote(noteId);
        if (note == null) {
          return _fail(const DeliveryNoteException(
              404, kDeliveryNoNote, 'إذن التسليم غير موجود'));
        }
        return Response.ok(json.encode(note),
            headers: const {'content-type': 'application/json'});
      });

  Future<Response> searchInvoices(Request request) =>
      _guard('Failed to search invoices for delivery notes', () async {
        final denied = await ApiUserCtx.requirePermission(
            request, db, PermissionCodes.deliveryNotesIssue);
        if (denied != null) return denied;
        final q = request.url.queryParameters['q'] ?? '';
        return Response.ok(
          json.encode({'invoices': await _service.searchInvoices(q)}),
          headers: const {'content-type': 'application/json'},
        );
      });

  Future<Response> getInvoice(Request request, String id) =>
      _guard('Failed to read invoice for delivery note', () async {
        final invoiceId = int.tryParse(id);
        if (invoiceId == null) {
          return _fail(const DeliveryNoteException(
              404, kDeliveryNoInvoice, 'الفاتورة غير موجودة'));
        }
        final denied = await ApiUserCtx.requirePermission(
            request, db, PermissionCodes.deliveryNotesIssue,
            documentBranchId: await _service.invoiceBranch(invoiceId));
        if (denied != null) return denied;
        final inv = await _service.loadInvoice(invoiceId);
        if (inv == null) {
          return _fail(const DeliveryNoteException(
              404, kDeliveryNoInvoice, 'الفاتورة غير موجودة'));
        }
        return Response.ok(json.encode(inv),
            headers: const {'content-type': 'application/json'});
      });

  Future<Response> issue(Request request) =>
      _guard('Failed to issue delivery note', () async {
        final d = await _body(request);
        final invoiceId = parseIntNullable(d['invoiceId']);
        if (invoiceId == null) {
          return _fail(const DeliveryNoteException(
              400, kDeliveryBadRequest, 'رقم الفاتورة مطلوب'));
        }
        // الصلاحية بفرع الفاتورة (لا فرع الجهاز): أول استعمال لـdocumentBranchId.
        final denied = await ApiUserCtx.requirePermission(
            request, db, PermissionCodes.deliveryNotesIssue,
            documentBranchId: await _service.invoiceBranch(invoiceId));
        if (denied != null) return denied;
        final rawLines = d['lines'];
        if (rawLines is! List) {
          return _fail(const DeliveryNoteException(
              400, kDeliveryBadRequest, 'الأسطر مطلوبة'));
        }
        final lines = <DeliveryIssueLine>[];
        for (final l in rawLines) {
          if (l is! Map) {
            return _fail(const DeliveryNoteException(
                400, kDeliveryBadRequest, 'سطرٌ غير صالح'));
          }
          final item = parseIntNullable(l['invoiceItemId']);
          final qty = parseDoubleNullable(l['qty']);
          if (item == null || qty == null) {
            return _fail(const DeliveryNoteException(
                400, kDeliveryBadRequest, 'سطرٌ غير صالح'));
          }
          lines.add(DeliveryIssueLine(item, qty));
        }
        final (actor, mismatch) = ApiUserCtx.resolveActor(
            request, parseIntNullable(d['userId']),
            logTag: 'API-DELIVERY-NOTE', context: 'issue');
        if (mismatch != null) return mismatch;
        final result = await _service.issue(
          userId: actor!,
          invoiceId: invoiceId,
          lines: lines,
          noteDate: DateTime.tryParse('${d['noteDate'] ?? ''}'),
          notes: d['notes'] as String?,
          deliveryAddress: d['deliveryAddress'] as String?,
          clientRequestId: d['clientRequestId'] as String?,
        );
        return ApiHandlerBase.withBroadcast<Response>(
          endpointLabel: 'issueDeliveryNote',
          tables: const {'delivery_notes', 'delivery_note_items'},
          body: () async =>
              jsonResponse({'success': true, ...result}, statusCode: 201),
        );
      });

  Future<Response> confirm(Request request, String id) =>
      _guard('Failed to confirm delivery note', () async {
        final noteId = int.tryParse(id);
        if (noteId == null) {
          return _fail(const DeliveryNoteException(
              404, kDeliveryNoNote, 'إذن التسليم غير موجود'));
        }
        final denied = await ApiUserCtx.requirePermission(
            request, db, PermissionCodes.deliveryNotesConfirm,
            documentBranchId: await _service.noteBranch(noteId));
        if (denied != null) return denied;
        final (actor, mismatch) = ApiUserCtx.resolveActor(request, null,
            logTag: 'API-DELIVERY-NOTE', context: 'confirm');
        if (mismatch != null) return mismatch;
        final result = await _service.confirm(userId: actor!, noteId: noteId);
        return ApiHandlerBase.withBroadcast<Response>(
          endpointLabel: 'confirmDeliveryNote',
          tables: const {'delivery_notes'},
          body: () async => jsonResponse({'success': true, ...result}),
        );
      });

  Future<Response> cancel(Request request, String id) =>
      _guard('Failed to cancel delivery note', () async {
        final noteId = int.tryParse(id);
        if (noteId == null) {
          return _fail(const DeliveryNoteException(
              404, kDeliveryNoNote, 'إذن التسليم غير موجود'));
        }
        final denied = await ApiUserCtx.requirePermission(
            request, db, PermissionCodes.deliveryNotesCancel,
            documentBranchId: await _service.noteBranch(noteId));
        if (denied != null) return denied;
        final d = await _body(request);
        final (actor, mismatch) = ApiUserCtx.resolveActor(request, null,
            logTag: 'API-DELIVERY-NOTE', context: 'cancel');
        if (mismatch != null) return mismatch;
        final result = await _service.cancel(
          userId: actor!,
          noteId: noteId,
          reason: '${d['reason'] ?? ''}',
        );
        return ApiHandlerBase.withBroadcast<Response>(
          endpointLabel: 'cancelDeliveryNote',
          tables: const {'delivery_notes'},
          body: () async => jsonResponse({'success': true, ...result}),
        );
      });
}
