// م-ح-59 (أ) (ج2-13): تعديلُ حدّ ائتمان الطرف (عميلاً أو مورداً) يُسجَّل في
// طبقة البيانات بالقيمتين (الحدّ القديم والجديد) والمستخدم.
//
// كان السجلُّ في الحوار (`add_party_dialog_picpos.dart`) عامّاً «تعديل بيانات»
// بلا القيمتين، وخطؤه يُبتلع (`catch (_) {}`). والآن يكتبه `updateParty` نفسُه
// داخل معاملة الحفظ: فشلُ كتابة السجل **يُفشل الحفظَ** ولا يمرّ صامتاً، ولا
// يعتمد على أيّ واجهةٍ (الحوار، مسارُ API، الاستيراد من Excel).
import '../../core/constants/app_constants.dart';
import '../../core/utils/financial_utils.dart';
import 'database.dart';

/// إجراءُ `activity_logs.action` لتغيير حدّ الائتمان.
const String kCreditLimitChangeAction = 'credit_limit_change';

extension PartyCreditLimitAudit on AppDatabase {
  /// هل تغيّر الحدُّ بدقّة العملة؟ (`1000` و`1000.0004` بالدينار حدٌّ واحد).
  bool creditLimitChanged(double before, double after) =>
      FinancialUtils.writerMinorUnits(before) !=
      FinancialUtils.writerMinorUnits(after);

  String _creditLimitLabel(double v) => FinancialUtils.round(v)
      .toStringAsFixed(AppConstants.decimalPlaces);

  /// يكتب سطرَ التدقيق؛ يُستدعى داخل معاملة الحفظ ولا يبتلع خطأً.
  Future<void> auditCreditLimitChange({
    required Party party,
    required double before,
    required double after,
    required int? actorUserId,
  }) async {
    final user = actorUserId == null
        ? null
        : await (select(users)..where((u) => u.id.equals(actorUserId)))
            .getSingleOrNull();
    await logActivity(
      userId: actorUserId,
      userName: user?.displayName ??
          (actorUserId == null ? 'system' : 'user#$actorUserId'),
      action: kCreditLimitChangeAction,
      entityType: 'party',
      entityId: party.id,
      description: 'تعديل حد الائتمان: ${party.name}',
      oldValue: _creditLimitLabel(before),
      newValue: _creditLimitLabel(after),
    );
  }
}
