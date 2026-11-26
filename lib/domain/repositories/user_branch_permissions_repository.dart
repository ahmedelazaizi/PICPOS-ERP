import '../models/user_branch_permissions.dart';

/// وصول الواجهة إلى منح المستخدم الفردية لكل فرع. على العميل يستدعي المضيف
/// مباشرة (HTTP)، وعلى المضيف/المستقل يُنفَّذ محلياً بالقواعد نفسها. كل خطأ
/// يُرمى `UserPermissionsFailure` برسالة عربية.
abstract class IUserBranchPermissionsRepository {
  Future<UserBranchPermissionsSnapshot> load(int userId);

  Future<List<EffectiveEntry>> effective(int userId, int branchId);

  /// منح/منع (`allow`/`deny`) على (مستخدم، فرع، كود)؛ [branchId] = 0 كل الفروع.
  Future<void> setGrant({
    required int userId,
    required int branchId,
    required String code,
    required String effect,
    required String reason,
  });

  /// إلغاء المنحة الفردية (العودة لما تمنحه المجموعة).
  Future<void> revokeGrant({
    required int userId,
    required int branchId,
    required String code,
    required String effect,
    required String reason,
  });

  /// مجموعة المستخدم في الفرع؛ [roleId] فارغ = المجموعة العامة.
  Future<void> setBranchRole({
    required int userId,
    required int branchId,
    required int? roleId,
    required String reason,
  });
}
