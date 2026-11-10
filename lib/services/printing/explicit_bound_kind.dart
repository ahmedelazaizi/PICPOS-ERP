/// نوعُ وفئةُ القالب الذي **ربطه المستخدمُ صراحةً** بمستندٍ — أو المطلوبُ إن لم
/// توجد رابطةٌ صريحة.
///
/// ── العطبُ الذي يسدّه ────────────────────────────────────────────────────
/// «حفظ وطباعة» وكشفُ الحساب وتقريرُ المبيعات وعروضُ الأسعار تطلب قالبَ
/// `type='a4'` صلباً؛ فمن ربط `sales_invoice` بقالبٍ حراريٍّ ٨٠مم رأى
/// «نوع القالب المحدد لا يطابق نوع الطباعة». الرابطةُ الصريحةُ تغلب: يُطبع
/// القالبُ بنوعه وفئته هو (ويُقسَّم على ورقات إن كانت الوجهةُ ورقةً مقطوعة).
///
/// من لا رابطةَ له يبقى على الطلب الأصليّ بحرفه (المستوياتُ ٥..٧ لا تُستشار).
library;

import '../../data/database/database.dart';

Future<({String type, String category})> explicitBoundKind(
  AppDatabase db, {
  required String documentType,
  required String type,
  required String category,
  int? printerId,
  int? branchId,
  String locale = 'ar',
}) async {
  try {
    final r = await db.resolveTemplateFor(
      documentType: documentType,
      category: category,
      branchId: branchId,
      printerId: printerId,
      locale: locale,
      paperType: type,
    );
    if (r.templateId != null && r.level <= 4) {
      final t = await db.getTemplateById(r.templateId!);
      if (t != null) return (type: t.type, category: t.templateCategory);
    }
  } catch (_) {
    // حسمٌ منهارٌ يبقي الطلبَ الأصليّ — البوّابةُ التالية تُبلغ بالخطأ.
  }
  return (type: type, category: category);
}
