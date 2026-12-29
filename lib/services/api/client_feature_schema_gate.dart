import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import 'client_schema_gate.dart';
import 'web_session_guard.dart';

/// التصميم §2-هـ: بعد تفعيل ميزات 203 على الرئيسي تُرفض كتابة البيع وأوامر
/// الطاولات من جهاز مخططه أقدم (426). جهاز 202 لا يعرف قائمة القناة فيبيع بسعر
/// آخر، ولا يفك الكومبو ولا يخصم الصنف المرتبط بالإضافة. السحب لا يُمنع.
class ClientFeatureSchemaGate {
  ClientFeatureSchemaGate._();

  static const int requiredSchema = 203;

  /// مفعّلة = في القاعدة قائمة قناة، أو مجموعة كومبو، أو إضافة مرتبطة بصنف.
  /// تُقرأ من البيانات نفسها، فلا علم يبقى قائماً بعد حذفها ولا كاتب ينساه.
  static Future<bool> isActive(AppDatabase db) async => (await db
          .customSelect(
              'SELECT 1 FROM price_lists WHERE channel IS NOT NULL '
              "AND channel <> '' AND deleted_at IS NULL "
              'UNION ALL SELECT 1 FROM combo_groups WHERE deleted_at IS NULL '
              'UNION ALL SELECT 1 FROM modifier_items '
              'WHERE linked_product_id IS NOT NULL AND deleted_at IS NULL '
              'LIMIT 1')
          .get())
      .isNotEmpty;

  /// هل المرسل جهاز مكتبي مخططه أقدم من [requiredSchema]؟ الهاتف والمتصفح لا
  /// يعلنان مخططاً، والرئيسي يسعّر لهما بنفسه؛ أما جهاز مكتبي بلا ترويسة فهو
  /// نسخة سبقت الإعلان.
  static bool isOlderDevice(Request request) {
    final announced = ClientSchemaGate.announced(
        request.headers[ClientSchemaGate.headerName]);
    if (announced != null) return announced < requiredSchema;
    final kind = request.context['lanDeviceKind'];
    return (kind == null || kind == 'client' || kind == 'mirror') &&
        !WebSessionGuard.isWebRequest(request);
  }

  /// الرفض 426، أو `null` إن جاز الطلب.
  static Future<Response?> denial(Request request, AppDatabase db) async {
    if (!isOlderDevice(request) || !await isActive(db)) return null;
    return Response(
      426,
      body: jsonEncode({
        'error': tr('حدّث هذا الجهاز: ميزات الإصدار 203 مفعّلة على الرئيسي'),
        'code': ClientSchemaGate.upgradeRequiredCode,
        'minClientSchema': requiredSchema,
        'hostSchema': db.schemaVersion,
      }),
      headers: const {'content-type': 'application/json'},
    );
  }

  /// يلف مسار كتابة واحداً بـ[denial].
  static Handler guard(AppDatabase db, Handler inner) =>
      (request) async => await denial(request, db) ?? await inner(request);
}