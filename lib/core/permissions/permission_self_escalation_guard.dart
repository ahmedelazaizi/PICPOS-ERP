// منع التصعيد الذاتي (schema 201، §3-ج الصف 3 والملحق أ-12). دالة نقية.
//
// قاعدتان على الخادم:
//  (أ) لا يعدّل المستخدم منحه الفردي ولا مجموعته هو (يُسمح لمدير النظام فقط).
//  (ب) لا يمنح أحدٌ صلاحية لا يملكها هو في ذلك الفرع (مدير النظام مستثنى).

/// من يفعل: هويته وهل هو مدير النظام وأكواده الفعلية في الفرع المعني.
class EscalationActor {
  const EscalationActor({
    required this.userId,
    required this.isSystemAdmin,
    required this.effectiveCodes,
  });

  final int userId;
  final bool isSystemAdmin;

  /// أكواده الفعلية في فرع الطلب (قد تحوي علامات `cond:` وتُتجاهل).
  final Set<String> effectiveCodes;
}

/// المستهدَف بالتعديل.
class EscalationTarget {
  const EscalationTarget({required this.userId});
  final int userId;
}

/// سبب الرفض.
enum SelfEscalationReason {
  /// (أ) تعديل المستخدم لمنحه/مجموعته.
  ownGrant,

  /// (ب) منح صلاحية لا يملكها الفاعل.
  notHeldByActor,
}

class SelfEscalationException implements Exception {
  SelfEscalationException(this.reason, this.code);
  final SelfEscalationReason reason;
  final String code;

  @override
  String toString() => reason == SelfEscalationReason.ownGrant
      ? 'لا يعدّل المستخدم صلاحياته أو مجموعته بنفسه'
      : 'لا يمنح أحدٌ صلاحية لا يملكها: $code';
}

/// يرمي [SelfEscalationException] عند الرفض. [branchId] للتوثيق فقط: الفاعل
/// يحمل أكواده الفعلية في ذلك الفرع أصلاً.
void assertNoSelfEscalation(
  EscalationActor actor,
  EscalationTarget target,
  String code,
  int? branchId,
) {
  final denied = checkNoSelfEscalation(actor, target, code, branchId);
  if (denied != null) throw SelfEscalationException(denied, code);
}

/// نفس القواعد بلا استثناء: يعيد سبب الرفض أو `null` عند القبول.
SelfEscalationReason? checkNoSelfEscalation(
  EscalationActor actor,
  EscalationTarget target,
  String code,
  int? branchId,
) {
  if (actor.isSystemAdmin) return null;
  if (actor.userId == target.userId) return SelfEscalationReason.ownGrant;
  if (!actor.effectiveCodes.contains(code)) {
    return SelfEscalationReason.notHeldByActor;
  }
  return null;
}
