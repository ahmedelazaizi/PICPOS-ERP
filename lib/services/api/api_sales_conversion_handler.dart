// مسارات التحويل الجزئي والإلغاء بسبب للطلب والعرض على المضيف (schema 201 P3-ج2).
// الكتابة على المضيف فقط. القواعدُ في الـDAO (`convertSalesOrderToInvoice` و
// `cancelSalesOrder` و`convertQuotationToSalesOrderPartial` و`cancelQuotation`
// و`setQuotationFollowup`) فهنا فحصُ الصلاحية **بفرع المستند** وتحويلُ الأخطاء.
//
//  POST /api/sales-orders/<id>/convert          تحويل (جزئي/كلي) إلى فاتورة  sales_orders_convert
//  POST /api/sales-orders/<id>/cancel           إلغاء بسبب                   sales_orders_cancel
//  POST /api/quotations/<id>/convert-to-order   تحويل جزئي إلى طلب بيع       quotes_manage
//  POST /api/quotations/<id>/cancel             إلغاء بسبب                   quotes_manage
//  PUT  /api/quotations/<id>/followup           المتابعة التجارية            quotes_manage
//
// 🔴 مسارُ التحويل لا يعيد حسابَ المخزون ولا الائتمان: الفاتورةُ تمرّ بـ
// `createSalesInvoice` بفحصيها القائمين.

import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import '../../domain/models/sales_conversion_rules.dart';
import '../credit_limit_guard.dart';
import 'api_errors.dart';
import 'api_handler_base.dart';
import 'api_user_context.dart';

/// المسارُ القديم `PUT /api/quotations/<id>/status` بقيمة `cancelled`: يُحوَّل إلى
/// إلغاءٍ بسببٍ إلزامي (400 بلا سبب) بصلاحية `quotes_manage` وختم cancelled_at/by.
Future<Response> cancelQuotationViaStatusRoute(
    Request request, AppDatabase db, String id, Map<String, dynamic> data) async {
  Response out(int s, Map<String, dynamic> b) => Response(s,
      body: json.encode(b), headers: const {'content-type': 'application/json'});
  final qid = int.tryParse(id);
  if (qid == null || await db.getQuotationById(qid) == null) {
    return out(404, {'success': false, 'error': 'عرض السعر غير موجود'});
  }
  final denied = await ApiUserCtx.requirePermission(
      request, db, PermissionCodes.quotesManage);
  if (denied != null) return denied;
  final reason = normalizeCancelReason('${data['reason'] ?? ''}');
  if (reason == null) {
    return out(400, {
      'success': false,
      'code': 'cancel_reason_required',
      'error': 'سبب الإلغاء إلزامي',
    });
  }
  try {
    await db.cancelQuotation(qid,
        reason: reason, userId: ApiUserCtx.userIdOf(request));
  } on Exception catch (e) {
    return out(409, {
      'success': false,
      'error': e.toString().replaceFirst('Exception: ', ''),
    });
  }
  ApiHandlerBase.notifyTableChangedFromAdmin('quotations');
  return out(200, {'success': true});
}

class ApiSalesConversionHandler extends ApiHandlerBase {
  ApiSalesConversionHandler(super.db, super.wsClients);

  Response _err(int status, String code, String message) => Response(
        status,
        body: json.encode({'success': false, 'error': message, 'code': code}),
        headers: const {'content-type': 'application/json'},
      );

  String _clean(Object e) => e.toString().replaceFirst('Exception: ', '');

  /// يحوّل أخطاءَ القواعد المعروفة إلى رمزٍ وحالةٍ؛ وما عداها داخليٌّ.
  Response _mapError(Object e, StackTrace st, String label) {
    if (e is CreditLimitExceededException) {
      return _err(409, 'credit_limit_exceeded', e.toString());
    }
    if (e is Exception) {
      final m = _clean(e);
      if (m.contains('غير موجود')) return _err(404, 'not_found', m);
      if (m.contains('تم تحويله مسبقاً')) return _err(409, 'already_converted', m);
      if (m.contains('سبب الإلغاء')) return _err(400, 'cancel_reason_required', m);
      return _err(409, 'sales_conversion_rejected', m);
    }
    return ApiErrors.fail(e, label, st: st);
  }

  Future<Map<String, dynamic>> _body(Request request) async {
    final raw = await request.readAsString();
    final Object? decoded = raw.trim().isEmpty ? <String, dynamic>{} : json.decode(raw);
    if (decoded is! Map<String, dynamic>) throw const FormatException('body');
    return decoded;
  }

  /// `{lines: [{itemId, qty}]}` ← خريطة؛ `null` إن لم تُرسَل `lines` (الكلّي).
  Map<int, double>? _lines(Map<String, dynamic> d) {
    final raw = d['lines'];
    if (raw == null) return null;
    if (raw is! List) throw const FormatException('lines');
    final out = <int, double>{};
    for (final l in raw) {
      if (l is! Map) throw const FormatException('line');
      final id = parseIntNullable(l['itemId']);
      final qty = parseDoubleNullable(l['qty']);
      if (id == null || qty == null) throw const FormatException('line');
      if (out.containsKey(id)) throw const FormatException('dup');
      out[id] = qty;
    }
    return out;
  }

  Future<int?> _orderBranch(int orderId) async {
    final so = await db.getSalesOrderById(orderId);
    if (so == null) return null;
    if (so.branchId != null) return so.branchId;
    final wh = await (db.select(db.warehouses)
          ..where((w) => w.id.equals(so.warehouseId)))
        .getSingleOrNull();
    return wh?.branchId;
  }

  Future<int?> _quotationBranch(int id) async {
    final q = await db.getQuotationById(id);
    if (q == null) return null;
    if (q.branchId != null) return q.branchId;
    final wh = await (db.select(db.warehouses)
          ..where((w) => w.id.equals(q.warehouseId)))
        .getSingleOrNull();
    return wh?.branchId;
  }

  Future<Response> _run(
    String label,
    Future<Response> Function() body,
  ) async {
    try {
      return await body();
    } on FormatException {
      return _err(400, 'bad_request', 'جسم الطلب غير صالح');
    } catch (e, st) {
      return _mapError(e, st, label);
    }
  }

  Future<Response> convertOrder(Request request, String id) =>
      _run('Failed to convert sales order', () async {
        final oid = int.tryParse(id);
        if (oid == null || await db.getSalesOrderById(oid) == null) {
          return _err(404, 'not_found', 'طلب بيع غير موجود');
        }
        final denied = await ApiUserCtx.requirePermission(
            request, db, PermissionCodes.salesOrdersConvert,
            documentBranchId: await _orderBranch(oid));
        if (denied != null) return denied;
        final d = await _body(request);
        final lines = _lines(d);
        final (actor, mismatch) = ApiUserCtx.resolveActor(
            request, parseIntNullable(d['userId']),
            logTag: 'API-SALES-ORDER', context: 'convert');
        if (mismatch != null) return mismatch;
        final invoiceId = await db.convertSalesOrderToInvoice(oid,
            lines: lines, requireApproved: true, userId: actor);
        final so = await db.getSalesOrderById(oid);
        return ApiHandlerBase.withBroadcast<Response>(
          endpointLabel: 'convertSalesOrder',
          tables: const {'sales_orders', 'sales_order_items', 'sales_invoices'},
          body: () async => jsonResponse({
            'success': true,
            'invoiceId': invoiceId,
            'status': so?.status,
          }),
        );
      });

  Future<Response> cancelOrder(Request request, String id) =>
      _run('Failed to cancel sales order', () async {
        final oid = int.tryParse(id);
        if (oid == null || await db.getSalesOrderById(oid) == null) {
          return _err(404, 'not_found', 'طلب بيع غير موجود');
        }
        final denied = await ApiUserCtx.requirePermission(
            request, db, PermissionCodes.salesOrdersCancel,
            documentBranchId: await _orderBranch(oid));
        if (denied != null) return denied;
        final d = await _body(request);
        final (actor, mismatch) = ApiUserCtx.resolveActor(request, null,
            logTag: 'API-SALES-ORDER', context: 'cancel');
        if (mismatch != null) return mismatch;
        await db.cancelSalesOrder(oid,
            reason: normalizeCancelReason('${d['reason'] ?? ''}'), userId: actor);
        return ApiHandlerBase.withBroadcast<Response>(
          endpointLabel: 'cancelSalesOrder',
          tables: const {'sales_orders'},
          body: () async => jsonResponse({'success': true}),
        );
      });

  Future<Response> convertQuotation(Request request, String id) =>
      _run('Failed to convert quotation to sales order', () async {
        final qid = int.tryParse(id);
        if (qid == null || await db.getQuotationById(qid) == null) {
          return _err(404, 'not_found', 'عرض السعر غير موجود');
        }
        final denied = await ApiUserCtx.requirePermission(
            request, db, PermissionCodes.quotesManage,
            documentBranchId: await _quotationBranch(qid));
        if (denied != null) return denied;
        final d = await _body(request);
        final lines = _lines(d);
        if (lines == null) throw const FormatException('lines');
        final (actor, mismatch) = ApiUserCtx.resolveActor(
            request, parseIntNullable(d['userId']),
            logTag: 'API-QUOTATION', context: 'convert-to-order');
        if (mismatch != null) return mismatch;
        final orderId =
            await db.convertQuotationToSalesOrderPartial(qid, lines, userId: actor);
        final q = await db.getQuotationById(qid);
        return ApiHandlerBase.withBroadcast<Response>(
          endpointLabel: 'convertQuotationToOrder',
          tables: const {'quotations', 'quotation_items', 'sales_orders', 'sales_order_items'},
          body: () async => jsonResponse(
              {'success': true, 'orderId': orderId, 'status': q?.status},
              statusCode: 201),
        );
      });

  Future<Response> cancelQuotation(Request request, String id) =>
      _run('Failed to cancel quotation', () async {
        final qid = int.tryParse(id);
        if (qid == null || await db.getQuotationById(qid) == null) {
          return _err(404, 'not_found', 'عرض السعر غير موجود');
        }
        final denied = await ApiUserCtx.requirePermission(
            request, db, PermissionCodes.quotesManage,
            documentBranchId: await _quotationBranch(qid));
        if (denied != null) return denied;
        final d = await _body(request);
        final (actor, mismatch) = ApiUserCtx.resolveActor(request, null,
            logTag: 'API-QUOTATION', context: 'cancel');
        if (mismatch != null) return mismatch;
        await db.cancelQuotation(qid,
            reason: normalizeCancelReason('${d['reason'] ?? ''}'), userId: actor);
        return ApiHandlerBase.withBroadcast<Response>(
          endpointLabel: 'cancelQuotation',
          tables: const {'quotations'},
          body: () async => jsonResponse({'success': true}),
        );
      });

  Future<Response> setFollowup(Request request, String id) =>
      _run('Failed to set quotation follow-up', () async {
        final qid = int.tryParse(id);
        if (qid == null || await db.getQuotationById(qid) == null) {
          return _err(404, 'not_found', 'عرض السعر غير موجود');
        }
        final denied = await ApiUserCtx.requirePermission(
            request, db, PermissionCodes.quotesManage,
            documentBranchId: await _quotationBranch(qid));
        if (denied != null) return denied;
        final d = await _body(request);
        final raw = d['followupStatus'];
        final String? value = raw == null || '$raw'.isEmpty ? null : '$raw';
        if (value != null && !isValidQuotationFollowup(value)) {
          return _err(400, 'invalid_followup', 'قيمة المتابعة التجارية غير صالحة');
        }
        await db.setQuotationFollowup(qid, value);
        return ApiHandlerBase.withBroadcast<Response>(
          endpointLabel: 'setQuotationFollowup',
          tables: const {'quotations'},
          body: () async => jsonResponse({'success': true, 'followupStatus': value}),
        );
      });
}
