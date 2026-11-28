// الاعتماد الذاتي لطلب البيع (P5-أ) — دوالُّ **نقيّة** بلا تبعيات، **غير موصَّلة**.
//
// 🔴 قرار الشركة (ردّها الموقَّع، م-14): «إذا كان المحرك معطّلاً يُسمح بالإنشاء والاعتماد
// حسب الصلاحيات؛ ويُمنع الاعتماد الذاتي فقط حين المحرك مفعَّلاً». محركُ الموافقات (202)
// غيرُ موجود الآن، فلا يُفرض المنع لا على المضيف ولا في DAO الطلب ولا في الواجهة. هذا
// الملف شيفرةٌ جاهزة للمحرك القادم (مرجع: schema_202_design.md §1-أ، ق-م7 الذي
// سبقه هذا القرار)، ولا يستورده أحدٌ في lib اليوم.
//
// القاعدة المقترحة للمحرك: من أنشأ الطلب (`sales_orders.user_id`، يُختم من الجلسة
// عند الإنشاء) لا يعتمده؛ ومدير النظام (`isSystemRole && name == 'مدير النظام'`)
// مستثنى بسببٍ مكتوب يُسجَّل في `field_audit_logs` (`fieldKey == kSelfApprovalFieldKey`).
// فاعلٌ مجهول أو منشئٌ مجهول (طلبٌ قديم) لا يُعدّ اعتماداً ذاتياً: لا يمكن إثباته.
/// مفتاح الحقل في `field_audit_logs` لاستثناء الاعتماد الذاتي.
const String kSelfApprovalFieldKey = 'self_approval';

/// `activity_logs.action` لاستثناء الاعتماد الذاتي (نمط `wh_self_approval`).
const String kSelfApprovalAction = 'so_self_approval';

/// أقصى طول لسبب الاستثناء (كسبب الإلغاء).
const int kSelfApprovalReasonMaxLength = 500;

/// هل المنشئ هو الفاعل؟
bool isSelfApproval(int? orderCreatorUserId, int? actorUserId) =>
    orderCreatorUserId != null &&
    actorUserId != null &&
    orderCreatorUserId == actorUserId;

/// يقصّ السبب؛ `null` إن كان فارغاً أو أطول من الحد.
String? normalizeSelfApprovalReason(String? raw) {
  final r = raw?.trim() ?? '';
  if (r.isEmpty || r.length > kSelfApprovalReasonMaxLength) return null;
  return r;
}

/// رموز الرفض على المضيف (`code` في الرد).
const String kSelfApprovalForbiddenCode = 'self_approval_forbidden';

/// رسالةُ رفض الاعتماد الذاتي لغير مدير النظام.
const String kSelfApprovalForbiddenMessageAr =
    'لا يجوز اعتماد طلب بيع أنشأتَه بنفسك — يعتمده مستخدمٌ آخر يملك الصلاحية';

/// رسالةُ طلب السبب من مدير النظام.
const String kSelfApprovalReasonRequiredMessageAr =
    'اعتماد طلبٍ أنشأتَه بنفسك يتطلب سبباً مكتوباً (استثناء مدير النظام)';
