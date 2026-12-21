// اقتراحُ رمز الفرع — **عرضٌ فقط**: دالةٌ خالصةٌ تُظهر للمستخدم الرمزَ الذي
// سيُشتقّ للفرع الرئيسيّ إن تركه فارغاً. لا تُرسَل إلى المنطق ولا تُغيّر
// `branchCode` في المسودّة (قرار المالك 5).
//
// القاعدةُ منقولةٌ حرفياً من `BranchesDao.insertBranchWithDefaultCode`
// (`lib/data/database/daos/branches_dao.dart`): تُحذف المسافاتُ من الاسم، ثم
// أوّلُ **3** أحرفٍ بحروفٍ كبيرة؛ فإن طابقت `^[A-Z0-9]{1,3}$` فهي الرمز، وإلا
// `B<id>` (الأسماءُ العربيّة وكلُّ ما فيه رموزٌ غيرُ لاتينيّة).
library;

/// رمزُ الفرع المقترَح لـ[name]. `''` إن كان الاسم فارغاً.
///
/// [nextId] معرّفُ الصفّ الذي سيُنشأ (`B<id>` للأسماء غير اللاتينيّة)؛ المعرّفُ
/// الحقيقيّ لا يُعرف قبل الإدراج فالافتراضيّ `1` (أوّل فرعٍ في قاعدةٍ جديدة).
String suggestBranchCode(String name, {int nextId = 1}) {
  final compact = name.replaceAll(' ', '');
  if (compact.isEmpty) return '';
  final derived = String.fromCharCodes(compact.runes.take(3)).toUpperCase();
  return RegExp(r'^[A-Z0-9]{1,3}$').hasMatch(derived) ? derived : 'B$nextId';
}
