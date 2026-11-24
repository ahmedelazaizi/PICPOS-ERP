// تغيير حالة طلب البيع على المضيف (مراجعة Fable §2-ح، الملحق أ-2).
//
// كان `PUT /api/sales-orders/<id>/status` يكتب الحالة فقط: يقبل `confirmed`
// بلا حجز مخزون وبصلاحية التعديل. الآن يمرّ على **المسار نفسه** الذي تستعمله
// الواجهة المحلية (`AppDatabase.updateSalesOrderStatus`): الانتقال إلى
// confirmed يحجز (ويُرفض إن لم يكفِ المتاح كما تفعل الواجهة، لا سياسة جديدة)،
// والخروج منه يحرّر، في معاملة واحدة مع كتابة الحالة.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../../core/permissions/permission_codes.dart';
import '../../../data/database/database.dart';
import '../../../domain/models/sales_order_flow.dart';
import '../api_errors.dart';

/// صلاحية اعتماد طلب البيع (الانتقال إلى confirmed أو مغادرته) على المضيف.
///
/// **الثابت الوحيد في lib.** اليوم `sales_edit` لأنّ `sales_orders_approve`
/// (مدير النظام ومدير الفرع فقط، قرار م-12) غير معرَّف في `PermissionCodes`
/// ولا البذرة؛ يُبدَّل هذا السطر وثابت الاختبار
/// `test/support/sales_order_approve_permission.dart` حين يُعرَّف الكود
/// (انظر `.agents/qa/sales_order_reservation_fix_report.md`).
const String kSalesOrderApprovePermission = PermissionCodes.salesEdit;

const _kStatuses = {'draft', 'sent', 'confirmed', 'cancelled'};

Response _json(int status, Map<String, dynamic> body) => Response(status,
    body: jsonEncode(body), headers: {'Content-Type': 'application/json'});

/// ينفّذ تغيير الحالة (بعد اجتياز بوابة الصلاحية في المعالج) ويعيد الرد.
Future<Response> changeSalesOrderStatusOnHost(
    AppDatabase db, String id, Map<String, dynamic> data) async {
  final orderId = int.tryParse(id);
  final target = data['status'];
  if (orderId == null || target is! String || !_kStatuses.contains(target)) {
    return _json(400, {'success': false, 'error': 'invalid_status'});
  }
  final order = await db.getSalesOrderById(orderId);
  if (order == null) {
    return _json(404, {'success': false, 'error': 'طلب بيع غير موجود'});
  }
  if (!salesOrderTransitionAllowed(order.status, target)) {
    return _json(409, {
      'success': false,
      'error': 'لا يمكن نقل طلب البيع من «${order.status}» إلى «$target»',
    });
  }
  try {
    await db.updateSalesOrderStatus(orderId, target);
  } catch (e, st) {
    return ApiErrors.failClean(e,
        code: 'sales_order_status_failed', st: st, statusCode: 409);
  }
  return _json(200, {'success': true});
}
