// م-ح-58 (ج2-11): بوّابةُ صلاحيةٍ وسجلُّ تدقيقٍ قبل/بعد لتغيير الربط المحاسبي
// (`account_mappings`) في طبقة البيانات.
//
// القاعدة:
//   * الحفظُ والحذفُ وإعادةُ الافتراضي تتطلب `accounting_manage`
//     («إدارة القيود المحاسبية»، رمزٌ قائم) منحاً غير مشروط وبلا تجاوز مدير؛
//   * الفاعلُ = [actorUserId] الصريح (مسارُ API يمرّر هويّةَ الجلسة) وإلا
//     المستخدمُ المسجَّلُ حاليّاً (`SyncInterceptor.currentUserId`)؛
//   * **لا فاعلَ = سياقُ نظام** (بذرُ الحسابات الافتراضية، التهيئةُ الأولى،
//     الاستيراد): يمرّ ولا يُرفض ولا يُدقَّق، فلا تنكسر مساراتُ التهيئة؛
//   * سطرُ `activity_log` بالقيمتين (الحساب القديم/الجديد) على نمط
//     `sensitive_settings_guard.dart`، وفشلُ كتابته يُفشل التغييرَ كلَّه
//     (يُستدعى داخل معاملة التغيير).
import '../../../core/permissions/permission_codes.dart';
import '../database.dart';
import '../sync_interceptor.dart';

/// إجراءاتُ التدقيق الثلاثة (`activity_logs.action`).
const String kAccountMappingChangeAction = 'account_mapping_change';
const String kAccountMappingDeleteAction = 'account_mapping_delete';
const String kAccountMappingResetAction = 'account_mapping_reset';

const String _kUnmappedLabel = 'غير مربوط';

extension AccountMappingChangeGuard on AppDatabase {
  /// يرمي `PermissionDeniedException` إن كان للفاعل هويّةٌ ولا يملك الرمز.
  /// يعيد الفاعلَ الفعليّ أو `null` لسياق النظام.
  Future<int?> gateAccountMappingEdit(int? actorUserId) async {
    final actor = actorUserId ?? SyncInterceptor.currentUserId;
    if (actor == null || actor == 0) return null;
    await permissionEnforcer.requireCode(
      userId: actor,
      code: PermissionCodes.accountingManage,
      what: 'تعديل الربط المحاسبي (إدارة القيود المحاسبية)',
      allowApproval: false,
    );
    return actor;
  }

  /// حسابُ الربط الحاليّ لـ[purpose] (ومركزِ التكلفة) أو `null`.
  Future<int?> currentAccountMappingAccountId(
    String purpose,
    int? costCenterId,
  ) async {
    final q = select(accountMappings)
      ..where((m) => m.purpose.equals(purpose))
      ..where((m) => costCenterId == null
          ? m.costCenterId.isNull()
          : m.costCenterId.equals(costCenterId))
      ..limit(1);
    return (await q.getSingleOrNull())?.accountId;
  }

  Future<String> _describeMappedAccount(int? accountId) async {
    if (accountId == null) return _kUnmappedLabel;
    final a = await (select(accounts)..where((t) => t.id.equals(accountId)))
        .getSingleOrNull();
    return a == null ? '#$accountId' : '${a.code} ${a.name} (#$accountId)';
  }

  /// سطرُ التدقيق بالقيمتين. يُستدعى داخل معاملة التغيير؛ لا يبتلع خطأً.
  Future<void> auditAccountMappingChange({
    required int actor,
    required String action,
    required String purpose,
    int? costCenterId,
    required int? oldAccountId,
    required int? newAccountId,
  }) async {
    final user = await (select(users)..where((u) => u.id.equals(actor)))
        .getSingleOrNull();
    final scope = costCenterId == null ? '' : ' [مركز تكلفة #$costCenterId]';
    final verb = switch (action) {
      kAccountMappingDeleteAction => 'حذف الربط المحاسبي',
      kAccountMappingResetAction => 'إعادة الربط المحاسبي للافتراضي',
      _ => 'تغيير الربط المحاسبي',
    };
    await logActivity(
      userId: actor,
      userName: user?.displayName ?? 'user#$actor',
      action: action,
      entityType: 'account_mapping',
      description: '$verb: $purpose$scope',
      oldValue: await _describeMappedAccount(oldAccountId),
      newValue: await _describeMappedAccount(newAccountId),
    );
  }
}
