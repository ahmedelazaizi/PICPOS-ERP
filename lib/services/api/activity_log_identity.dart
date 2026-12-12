// SEC-1 (ن-13، ق-6): هويّةُ الجلسة تُفرض على سجلّ النشاط المدفوع من العميل.
//
// `POST /api/activity-logs/push` معفًى من فحص الصلاحية (الحظرُ يصنع حلقة:
// كاشيرٌ مرفوضٌ يدفع سجلَّ الرفض فيُرفض السجلّ). لكنّه كان يأخذ **الفاعل**
// (`userId`/`userName`) من جسم الطلب: أيُّ جلسةٍ تكتب سطرَ تدقيقٍ باسم مستخدمٍ
// آخر. الآن:
//   * مع جلسة: الفاعلُ في السطر هو صاحبُ الجلسة. وإن ادّعى الجسمُ غيرَه
//     يُحفظ الادّعاءُ نصّاً داخل الوصف (لا يضيع أثرُ سجلٍّ قديمٍ أُعيد دفعُه
//     من الطابور بجلسةِ مستخدمٍ آخر)، ولا يصير هو الفاعل.
//   * بلا جلسة (حدثٌ قبل الدخول، أو إعادةُ دفعٍ بعد الخروج): لا هويّةَ تُفرض،
//     فيُحفظ السطرُ بما ادّعاه ويُوسَم بأنّ هويّتَه غير موثَّقة بجلسة.
import '../../data/database/database.dart';

/// وسمُ سطرٍ ادّعى فاعلاً يخالف صاحبَ الجلسة.
const String kActivityLogClaimMarker = 'هوية مُدَّعاة تخالف الجلسة';

/// وسمُ سطرٍ وصل بلا جلسة.
const String kActivityLogNoSessionMarker = 'هوية غير موثَّقة بجلسة';

/// ما يُكتب في السطر بعد فرض هويّة الجلسة.
class ActivityLogActor {
  const ActivityLogActor(this.userId, this.userName, this.description);
  final int? userId;
  final String userName;
  final String description;
}

/// يحسم فاعلَ السطر. [claimedUserId] هو رقمُ الخادم بعد حلّ رقم العميل.
Future<ActivityLogActor> enforceActivityLogSessionIdentity(
  AppDatabase db, {
  required int? sessionUserId,
  required int? claimedUserId,
  required String claimedUserName,
  required String description,
}) async {
  if (sessionUserId == null) {
    return ActivityLogActor(
      claimedUserId,
      claimedUserName,
      '$description [$kActivityLogNoSessionMarker]',
    );
  }
  final session = await (db.select(db.users)
        ..where((u) => u.id.equals(sessionUserId))
        ..limit(1))
      .getSingleOrNull();
  final sessionName = session?.displayName ?? 'user#$sessionUserId';
  final claim = claimedUserName.trim();
  final sameName = claim.isEmpty ||
      claim == sessionName ||
      (session != null && claim == session.username);
  final differs = claimedUserId != null
      ? claimedUserId != sessionUserId
      : !sameName;
  return ActivityLogActor(
    sessionUserId,
    sessionName,
    differs
        ? '$description [$kActivityLogClaimMarker: '
            '#${claimedUserId ?? '-'} ${claim.isEmpty ? '-' : claim}]'
        : description,
  );
}
