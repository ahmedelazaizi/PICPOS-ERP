// تغيير حالة طلب البيع على المضيف (مراجعة خارجية §2-ح، الملحق أ-2).
//
// تحقّق الانتقال على المضيف (400/404/409) ومسارُه هو مسارُ الواجهة المحلية
// (`AppDatabase.updateSalesOrderStatus`). قرارُ الشركة 24/11/2026 (ب-1): طلبُ
// البيع **لا يحجز الكميات مطلقاً** ولا ينتج قيداً ولا إخراجاً ولا تكلفة، فالاعتمادُ
// والإلغاءُ يكتبان الحالة فقط؛ والتحقق من توفّر المخزون عند إصدار الفاتورة.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../../core/permissions/permission_codes.dart';
import '../../../data/database/database.dart';
import '../../../domain/models/sales_conversion_rules.dart';
import '../../../domain/models/sales_order_flow.dart';
import '../api_errors.dart';
import '../document_identity.dart';

/// صلاحية اعتماد طلب البيع (الانتقال إلى confirmed أو مغادرته) على المضيف.
///
/// **الثابت الوحيد في lib.** اليوم `sales_edit` لأنّ `sales_orders_approve`
/// (مدير النظام ومدير الفرع فقط، قرار م-12) غير معرَّف في `PermissionCodes`
/// ولا البذرة؛ يُبدَّل هذا السطر وثابت الاختبار
/// `test/support/sales_order_approve_permission.dart` حين يُعرَّف الكود
/// (انظر `.agents/qa/sales_order_reservation_fix_report.md`).
const String kSalesOrderApprovePermission = PermissionCodes.salesOrdersApprove;

const _kStatuses = {'draft', 'sent', 'confirmed', 'cancelled'};

Response _json(int status, Map<String, dynamic> body) => Response(status,
    body: jsonEncode(body), headers: {'Content-Type': 'application/json'});

/// ينفّذ تغيير الحالة (بعد اجتياز بوابة الصلاحية في المعالج) ويعيد الرد.
Future<Response> changeSalesOrderStatusOnHost(
    AppDatabase db, String id, Map<String, dynamic> data,
    {int? userId}) async {
  final target = data['status'];
  if ((int.tryParse(id) == null && !hasGlobalId(data['globalId'])) ||
      target is! String ||
      !_kStatuses.contains(target)) {
    return _json(400, {'success': false, 'error': 'invalid_status'});
  }
  final orderId =
      await resolveDocumentId(db, 'sales_orders', id, data['globalId']);
  final order = orderId == null ? null : await db.getSalesOrderById(orderId);
  if (orderId == null || order == null) {
    return _json(404, {'success': false, 'error': 'طلب بيع غير موجود'});
  }
  if (!salesOrderTransitionAllowed(order.status, target)) {
    return _json(409, {
      'success': false,
      'error': 'لا يمكن نقل طلب البيع من «${order.status}» إلى «$target»',
    });
  }
  // P3-ج2: الإلغاءُ بسببٍ إلزامي **على الخادم** (أ-9) — يكتب cancel_reason
  // وcancelled_at/by؛ والجزءُ غير المفوتر وحدَه (المفوترُ كلياً ممنوعٌ أعلاه).
  if (target == 'cancelled' && order.status != 'cancelled') {
    final reason = normalizeCancelReason('${data['reason'] ?? ''}');
    if (reason == null) {
      return _json(400, {
        'success': false,
        'error': 'سبب الإلغاء إلزامي',
        'code': 'cancel_reason_required',
      });
    }
    try {
      await db.cancelSalesOrder(orderId, reason: reason, userId: userId);
    } catch (e, st) {
      return ApiErrors.failClean(e,
          code: 'sales_order_status_failed', st: st, statusCode: 409);
    }
    return _json(200, {'success': true});
  }
  // قرار الشركة (م-9 وق-ش1): طلب البيع لا يؤثر على السقف الائتماني — يُفحص عند ترحيل
  // الفاتورة فقط (createSalesInvoice). وقرار م-14: الاعتماد الذاتي لا يُمنع ما دام
  // محرك الموافقات معطَّلاً (self_approval.dart جاهز للمحرك القادم ولا يُوصَّل).
  try {
    await db.updateSalesOrderStatus(orderId, target, userId: userId);
  } catch (e, st) {
    return ApiErrors.failClean(e,
        code: 'sales_order_status_failed', st: st, statusCode: 409);
  }
  return _json(200, {'success': true});
}
