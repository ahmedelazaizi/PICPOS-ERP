// تغيير حالة عرض السعر على المضيف: `PUT /api/quotations/<id>/status` (P5-أ، خ-11).
//
// قبل P5-أ كان المسارُ يكتب `status` كما وصل بصلاحية `sales_edit` وحدها ويقبل
// `convertedToInvoiceId` اعتباطياً: فمن يملك تعديل المبيعات يجعل أيَّ عرضٍ
// «معتمداً» أو «محوَّلاً» بفاتورةٍ وهمية. الآن:
//   * 404 عرضٌ غير موجود (بعد بوابة الصلاحية فلا يُكشف وجودُه لغير المخوَّل)؛
//   * 400 حالةٌ غير معروفة؛
//   * 409 `invalid_transition` (مع from/to) خارج خريطة `quotationTransitionAllowed`؛
//   * `approved` تتطلب `quotes_manage` (هو ما يحرس الإلغاءَ والتحويلَ الجزئي
//     على المضيف) بفرع المستند؛
//   * `converted` تتطلب `convertedToInvoiceId` يشير إلى **فاتورة مبيعاتٍ قائمةٍ
//     غير محذوفة/ملغاة** (هذا ما يدفعه عميلُ التحويل المباشر عرض ← فاتورة:
//     `QuotationConversionService._pushStatus`)، ولا تُبدَّل فاتورةُ عرضٍ محوَّل؛
//   * `convertedToInvoiceId` مع أيّ حالةٍ غير `converted` ⇒ 400؛
//   * `cancelled` يبقى كما هو: يُحوَّل إلى مسار الإلغاء بسبب.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:shelf/shelf.dart';

import '../../../core/permissions/permission_codes.dart';
import '../../../data/database/database.dart';
import '../../../domain/models/quotation_flow.dart';
import '../api_sales_conversion_handler.dart';
import '../api_user_context.dart';
import '../document_identity.dart';

Response _out(int status, Map<String, dynamic> body) => Response(status,
    body: json.encode(body),
    headers: const {'content-type': 'application/json'});

Response _fail(int status, String code, String message) =>
    _out(status, {'success': false, 'error': code, 'code': code, 'message': message});

int? _asInt(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

/// فرعُ العرض: `quotations.branch_id` وإلا فرعُ مخزنه.
Future<int?> _branchOf(AppDatabase db, QuotationData? q) async {
  if (q == null) return null;
  if (q.branchId != null) return q.branchId;
  final wh = await (db.select(db.warehouses)
        ..where((w) => w.id.equals(q.warehouseId)))
      .getSingleOrNull();
  return wh?.branchId;
}

/// ينفّذ تغيير الحالة ويعيد الرد (200 عند النجاح، والمنادي يبثّ `quotations`).
Future<Response> changeQuotationStatusOnHost(
    Request request, AppDatabase db, String id) async {
  Object? decoded;
  try {
    decoded = json.decode(await request.readAsString());
  } on FormatException {
    decoded = null; // يُرفض أدناه، بعد بوابة الصلاحية
  }
  final qid = await resolveDocumentId(
      db, 'quotations', id, decoded is Map ? decoded['globalId'] : null);
  final q = qid == null ? null : await db.getQuotationById(qid);
  final branch = await _branchOf(db, q);
  final perm = await ApiUserCtx.requirePermission(
      request, db, PermissionCodes.salesEdit,
      documentBranchId: branch);
  if (perm != null) return perm;

  if (decoded is! Map<String, dynamic>) {
    return _fail(400, 'bad_request', 'جسم الطلب غير صالح');
  }
  final target = decoded['status'];
  if (target is! String || !kQuotationStatuses.contains(target)) {
    return _fail(400, 'invalid_status', 'حالة عرض السعر غير معروفة');
  }
  if (q == null || qid == null) {
    return _fail(404, 'not_found', 'عرض السعر غير موجود');
  }
  if (target == 'cancelled') {
    return cancelQuotationViaStatusRoute(request, db, '$qid', decoded);
  }

  var link = _asInt(decoded['convertedToInvoiceId']);
  if (link != null && target != 'converted') {
    return _fail(400, 'converted_link_not_allowed',
        'رقم الفاتورة المحوَّل إليها لا يُقبل إلا مع الحالة «converted»');
  }
  // PO-1: الفاتورةُ بهويّتها لا برقمها على الجهاز. لم تصل بعد (بيعٌ في صندوق
  // العميل) ⇒ 425: يُعاد الإرسال، ولا يُربط العرضُ بفاتورةٍ أخرى.
  final linkGid = decoded['convertedToInvoiceGlobalId'];
  if (target == 'converted' && hasGlobalId(linkGid)) {
    link = await resolveDocumentId(db, 'sales_invoices', '', linkGid);
    if (link == null) {
      return _fail(425, 'converted_invoice_not_here_yet',
          'الفاتورة المحوَّل إليها لم تصل الجهاز الرئيسي بعد');
    }
  }
  if (!quotationTransitionAllowed(q.status, target)) {
    return _out(409, {
      'success': false,
      'error': 'invalid_transition',
      'code': 'invalid_transition',
      'from': q.status,
      'to': target,
      'message': 'لا يمكن نقل عرض السعر من «${q.status}» إلى «$target»',
    });
  }
  if (q.status == target) {
    if (target == 'converted' && link != null && link != q.convertedToInvoiceId) {
      return _fail(409, 'already_converted', 'عرض السعر محوَّل سابقاً إلى فاتورةٍ أخرى');
    }
    return _out(200, {'success': true, 'unchanged': true});
  }
  if (target == 'approved') {
    final denied = await ApiUserCtx.requirePermission(
        request, db, PermissionCodes.quotesManage,
        documentBranchId: branch);
    if (denied != null) return denied;
  }
  if (target == 'converted') {
    if (link == null) {
      return _fail(400, 'converted_invoice_required',
          'التحويل يتطلب convertedToInvoiceId لفاتورة مبيعات قائمة');
    }
    final invoiceId = link;
    final inv = await (db.select(db.salesInvoices)
          ..where((i) => i.id.equals(invoiceId)))
        .getSingleOrNull();
    if (inv == null || inv.isDeleted || inv.deletedAt != null) {
      return _fail(400, 'invalid_converted_invoice',
          'الفاتورة المحوَّل إليها غير موجودة أو ملغاة');
    }
  }
  await (db.update(db.quotations)..where((t) => t.id.equals(qid))).write(
    QuotationsCompanion(
      status: Value(target),
      convertedToInvoiceId:
          target == 'converted' ? Value(link) : const Value.absent(),
    ),
  );
  return _out(200, {'success': true});
}
