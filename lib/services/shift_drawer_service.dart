// LOCK-1 — «هل لهذا المستخدم صندوق يفتح به وردية؟» كما تسألها الشاشات والمستودع.
// القاعدة نفسها في `TreasuryShiftDao.requireShiftDrawer`، ومنها يحرسها المضيف.
import '../data/database/database.dart';
import '../data/database/sync_interceptor.dart';
import 'delta_pull_service.dart';

/// يرمي [CashDrawerException] إن كان المستخدم ملزماً بصندوق وليس له صندوق.
///
/// على جهاز عميل قد يكون المدير خصّص الصندوق على الرئيسي قبل لحظة ولم يصل بعد:
/// تُسحب الصناديق مرة ثم يُعاد السؤال. وبلا اتصال يبقى الرفض.
Future<void> requireShiftDrawerSynced(AppDatabase db, int userId) async {
  try {
    await db.requireShiftDrawer(userId);
  } on CashDrawerException {
    if (!SyncInterceptor.isClientMode) rethrow;
    try {
      // الحسابُ قبل الصندوق: الصندوقُ يشير إليه.
      await DeltaPullService.instance.pullMultiple(['accounts', 'safes']);
    } catch (_) {
      // غيرُ متصل: السؤالُ الثاني يجيب من البيانات المحلية.
    }
    await db.requireShiftDrawer(userId);
  }
}