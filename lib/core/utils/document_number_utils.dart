// DEFECT-011 — ترقيم المستندات بـ«أكبر لاحقة رقمية + 1» لا بـ`count(*) + 1`.
//
// `count+1` يكرّر رقماً قائماً بعد حذف مستند قديم (3 مستندات ثم حذف الأول ⇒
// العدّ 2 ⇒ الرقم التالي 3 وهو محجوز). والحلّ: أكبر لاحقة رقمية بين الأرقام
// الموجودة تحت نفس البادئة + 1. ولا فهرس فريد على أعمدة الأرقام (تغيير مخطّط
// ممنوع هنا)، فالفرادةُ تُفرض في المستودع/الخادم داخل المعاملة.

/// أكبر لاحقةٍ رقميةٍ بين [existing] التي تبدأ بـ[prefix] (0 إن لم يوجد).
/// تُتجاهل الأرقامُ التي لاحقتُها ليست أرقاماً خالصة (`Q-1-x`، بادئاتٌ أطول…).
int maxNumericSuffix(Iterable<String?> existing, String prefix) {
  var max = 0;
  final digits = RegExp(r'^\d+$');
  for (final number in existing) {
    if (number == null || !number.startsWith(prefix)) continue;
    final tail = number.substring(prefix.length);
    if (!digits.hasMatch(tail)) continue;
    final n = int.tryParse(tail) ?? 0;
    if (n > max) max = n;
  }
  return max;
}

/// الرقم التالي: `<prefix><max+1>` بحشوٍ بالأصفار حتى [width] خاناتٍ، بحيث لا
/// يتطابق مع أيٍّ من [existing] أبداً (حلقةُ تخطٍّ دفاعيةٌ لو اختلف الحشو).
String nextDocumentNumber(
  Iterable<String?> existing,
  String prefix, {
  int width = 0,
}) {
  final taken = existing.whereType<String>().toSet();
  var n = maxNumericSuffix(taken, prefix) + 1;
  String format(int v) => '$prefix${v.toString().padLeft(width, '0')}';
  while (taken.contains(format(n))) {
    n++;
  }
  return format(n);
}
