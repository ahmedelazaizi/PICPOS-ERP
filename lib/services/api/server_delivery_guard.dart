// SEC-3 (ق-10 ن-11): وسمُ بيعٍ طلبَ توصيلٍ على الخادم.
//
// `pos_delivery` كان يُفحص في سلّة البيع على العميل وحدَه
// (`picpos_cart_permissions.dart`)؛ فأيُّ عميلٍ يتجاوز تلك الشاشة (هاتفٌ، سكربت،
// فاتورةُ بيعٍ في وضع العميل) كان يرسل `deliveryCompanyId`/`courierId`/
// `deliveryStatus` إلى `POST /api/sales` بـ`sales_create` وحدَها، فيغيّر مسارَ
// التحصيل (إيرادٌ مؤجَّل حتى التسليم) ورسومَ التوصيل.
//
// البيعُ يُعدّ «طلبَ توصيل» إن حمل شركةَ توصيلٍ أو مندوباً أو حالةَ توصيلٍ غيرَ
// منتهية (`delivered`/فارغة تعني بيعاً عادياً: `sales_transaction_orchestrator`).
import 'package:shelf/shelf.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import 'server_payment_permission_guard.dart' show requireApiPermissionCode;

int? _asInt(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

/// هل حمولةُ البيع طلبُ توصيل؟
bool saleIsDeliveryOrder(Map<String, dynamic> data) {
  if (_asInt(data['deliveryCompanyId']) != null) return true;
  if (_asInt(data['courierId']) != null) return true;
  final status = '${data['deliveryStatus'] ?? ''}'.trim();
  return status.isNotEmpty && status != 'delivered';
}

/// جداولُ تعريفات التوصيل (شركات/مناديب) التي يُشترط لسحبها رمزُ العرض.
const Set<String> kDeliveryDefinitionTables = {'delivery_companies', 'couriers'};

/// الرموزُ التي تكفي لقراءة تعريفات التوصيل: العرضُ، أو الإدارتان، أو `pos_delivery`
/// (نقطةُ البيع تحتاج الشركاتِ والمناديبَ لوسم البيع).
const List<String> kDeliveryDefinitionReadCodes = [
  PermissionCodes.deliveryView,
  PermissionCodes.deliveryManage,
  PermissionCodes.deliveryCourierManage,
  PermissionCodes.posDelivery,
];

/// SEC-3: سحبُ تعريفات التوصيل بلا أيٍّ من الرموز أعلاه ⇒ 403. بلا هويّة جلسة لا
/// يُفحص (التزويدُ الأوّل بلا توكن يقرأ المرجعيّات؛ كباقي الجداول المرجعيّة).
Future<Response?> requireDeliveryDefinitionsRead(
  Request request,
  AppDatabase db,
  int? userId,
) async {
  if (userId == null) return null;
  for (final code in kDeliveryDefinitionReadCodes) {
    if (await db.userHasPermission(userId, code)) return null;
  }
  return requireApiPermissionCode(request, db, PermissionCodes.deliveryView);
}

/// `null` إن جاز البيع، وإلا ردُّ 403 `permission_denied:pos_delivery`.
/// المرتجعُ ليس بيعاً: تحرسه `pos_return`/`sales_return_*`.
Future<Response?> enforceSaleDeliveryPermission(
  Request request,
  AppDatabase db,
  Map<String, dynamic> data,
) async {
  if (data['saleType'] == 'return') return null;
  if (!saleIsDeliveryOrder(data)) return null;
  return requireApiPermissionCode(request, db, PermissionCodes.posDelivery);
}
