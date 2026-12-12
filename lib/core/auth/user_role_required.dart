// SEC-1 (ن-18): «بلا دور = بلا صلاحيات».
//
// مستخدمٌ بلا دورٍ لا يملك شيئاً، فإنشاؤه خطأُ إدخالٍ لا حالةٌ مشروعة، ونزعُ
// دورٍ قائمٍ يحوّل مستخدماً عاملاً إلى مستخدمٍ بلا صلاحيات. ولا يُسنَد دورٌ
// افتراضيّ في أيّ موضع: اختيارُ الدور قرارٌ صريحٌ ممّن يملك إدارةَ المستخدمين.
//
// ملفٌّ نقيّ (لا قاعدة بيانات) كي تستعمله طبقةُ الـDAO والمستودع وواجهةُ
// المضيف معاً، ولا تنمو ملفاتُ الـDAO التي عند سقف الحجم.

/// تُرمى حين يُطلب إنشاءُ مستخدمٍ بلا دور، أو نزعُ دورِ مستخدمٍ قائم.
class UserRoleRequiredException implements Exception {
  const UserRoleRequiredException([this.roleId]);

  /// الدورُ المرفوض: `null`/`0` = لم يُحدَّد، وغيرُهما = دورٌ غير موجود.
  final int? roleId;

  /// رمزٌ ثابتٌ تقرؤه واجهةُ المضيف والعملاء.
  static const String code = 'role_required';

  @override
  String toString() => isMissingUserRole(roleId)
      ? 'يجب اختيار دور للمستخدم: المستخدم بلا دور لا يملك أي صلاحية.'
      : 'الدور المحدد (#$roleId) غير موجود: اختر دوراً قائماً للمستخدم.';
}

/// هل [roleId] «لا دور»؟ (`null` أو `0`).
bool isMissingUserRole(int? roleId) => roleId == null || roleId == 0;

/// يرمي [UserRoleRequiredException] إن كان [roleId] «لا دور».
void requireUserRole(int? roleId) {
  if (isMissingUserRole(roleId)) throw UserRoleRequiredException(roleId);
}

/// يرمي إن كان الحفظُ ينزع دوراً قائماً. من هو بلا دورٍ سلفاً يبقى كما هو
/// (لا صلاحيات) حتى يُسنَد له دورٌ صراحةً.
void requireRoleKept({required int? currentRoleId, required int? newRoleId}) {
  if (isMissingUserRole(newRoleId) && !isMissingUserRole(currentRoleId)) {
    throw UserRoleRequiredException(newRoleId);
  }
}
