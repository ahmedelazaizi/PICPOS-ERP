// تغيير حالة طلب البيع على المضيف (مراجعة Fable §2-ح، الملحق أ-2).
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
import '../../credit_limit_guard.dart';
import '../api_errors.dart';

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
  // أ-9 (757-758): فحصُ سقف الائتمان عند الاعتماد بقيمة هذا الطلب وحدَه (إن
  // كانت طريقتُه آجلة؛ الفراغُ = آجل لأن التحويل يفرض credit) **بلا تراكم**
  // لطلباتٍ معتمدةٍ أخرى؛ والفحصُ الحاكم عند إصدار الفاتورة.
  if (target == 'confirmed' && order.status != 'confirmed') {
    final pm = order.paymentMethod;
    if (pm == null || pm.isEmpty || pm == 'credit') {
      try {
        await enforceCreditLimit(db,
            partyId: order.customerId,
            newCredit: order.total,
            userId: userId,
            isSupplier: false,
            operation: 'اعتماد طلب بيع ${order.orderNumber}');
      } on CreditLimitExceededException catch (e) {
        return _json(409, {
          'success': false,
          'error': e.toString(),
          'code': 'credit_limit_exceeded',
        });
      }
    }
  }
  try {
    await db.updateSalesOrderStatus(orderId, target, userId: userId);
  } catch (e, st) {
    return ApiErrors.failClean(e,
        code: 'sales_order_status_failed', st: st, statusCode: 409);
  }
  return _json(200, {'success': true});
}
