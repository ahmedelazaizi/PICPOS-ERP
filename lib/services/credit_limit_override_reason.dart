// تسجيلُ «سبب» تجاوز الحدّ الائتماني بإذن مدير — يُنادى من شريط الفاتورة قبل
// الحفظ مباشرةً. لا يغيّر `enforceCreditLimit` ولا مسارَ الحفظ: الحارسُ في الـDAO
// يبقى يسجّل `credit_limit_override` بنفسه عند الحفظ (بلا سبب)؛ وهذا السطرُ
// يضيف ما لا يعرفه الحارس: **سببَ** التجاوز الذي أدخله المدير في الواجهة.
import '../data/database/database.dart';

/// الإجراءُ المسجَّل في سجلّ النشاط.
const String kCreditLimitOverrideReasonAction = 'credit_limit_override_reason';

Future<void> logCreditLimitOverrideReason(
  AppDatabase db, {
  required int? userId,
  required String userName,
  required bool isSupplier,
  required int partyId,
  required String reason,
  required double exceededBy,
}) async {
  await db.logActivity(
    userId: userId,
    userName: userName,
    action: kCreditLimitOverrideReasonAction,
    entityType: isSupplier ? 'supplier' : 'customer',
    entityId: partyId,
    description: 'تجاوز الحد الائتماني بإذن مدير — السبب: $reason',
    amount: exceededBy,
  );
}
