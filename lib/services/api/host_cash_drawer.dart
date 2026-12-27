// SAFE-1 — صندوقُ المستخدم على المضيف. الـDAO يُلزم من يُنسب إليه المستند
// (`userId` في جسم الطلب)، وهذا الملفُّ يُلزم صاحبَ **الجلسة**: اسمُ مديرٍ في جسم
// طلب كاشيرٍ لا يفتح له خزنةً غير صندوقه.
import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import 'api_user_context.dart';

/// خزنةُ سندٍ أو مصروفٍ نقديّ: [safeId] إن جازت، أو صندوقُ الجلسة حين لم تُسمَّ.
/// صندوقُ [userId] نفسِه مقبول: طابورُ الجهاز يعيد سندَ كاشيرٍ تحت جلسة زميله.
/// وغيرُهما يرمي [CashDrawerException] (‏422).
Future<int?> hostVoucherSafe(Request request, AppDatabase db,
    {required int? userId, required int? safeId}) async {
  final sessionUserId = ApiUserCtx.userIdOf(request);
  if (sessionUserId == userId) return safeId;
  final session = await db.boundCashDrawer(sessionUserId);
  if (session == null) return safeId;
  final owner = await db.userCashDrawer(userId);
  if (safeId == null) return (owner ?? session).id;
  if (safeId == owner?.id) return safeId;
  return (await db.cashMovementSafe(userId: sessionUserId, safeId: safeId))?.id;
}

/// LOCK-1 — رفضُ فتح وردية الهاتف لمن لا صندوقَ له، أو `null`. وردية مفتوحة
/// سلفاً ليست رفضاً هنا (يجيبها المسار). ولا يُسجَّل الردّ كعملية: إعادةُ الطلب
/// بعد التخصيص تنجح بالمفتاح نفسه.
Future<Map<String, Object?>?> hostShiftDrawerDenial(
    AppDatabase db, int userId) async {
  if (await db.getCurrentOpenShift(userId) != null) return null;
  try {
    await db.requireShiftDrawer(userId);
    return null;
  } on CashDrawerException catch (e) {
    return {'error': e.code, 'code': e.code, 'message': e.message};
  }
}

/// صندوقُ النقد لبيعٍ أو مرتجع: يُوجَّه ولا يُرفض، فالبيعةُ وقعت. صندوقُ الجلسة
/// الملتزمة، وإلّا [requested]؛ ومن يُنسب إليه المستند وله صندوقٌ مخصَّص يحسمه
/// الـDAO فوقهما (`_recordSalesReceipt`).
Future<int?> hostSaleCashSafe(Request request, AppDatabase db,
        [Object? requested]) async =>
    (await db.boundCashDrawer(ApiUserCtx.userIdOf(request)))?.id ??
    (requested is num ? requested.toInt() : int.tryParse('$requested'));
