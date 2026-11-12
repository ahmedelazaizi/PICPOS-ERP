import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/data/database/database.dart';

/// رسالةٌ عربيةٌ واضحةٌ (بالأعداد) لسبب منع حذف التصنيف — بدل نصّ الاستثناء الخام.
String categoryDeleteBlockMessage(CategoryDeleteBlockedException e) {
  final a = e.analysis;
  final parts = <String>[];
  for (final r in e.reasons) {
    switch (r) {
      case CategoryDeleteBlock.systemDefault:
        parts.add(tr('التصنيف الافتراضي للنظام لا يمكن حذفه'));
      case CategoryDeleteBlock.locked:
        parts.add(tr('التصنيف مقفل — افتح القفل أولاً'));
      case CategoryDeleteBlock.hasChildren:
        parts.add(tr('يحتوي على {n} تصنيف فرعي — احذفها أو انقلها أولاً',
            {'n': a.activeChildren}));
      case CategoryDeleteBlock.hasProducts:
        parts.add(tr('يحتوي على {n} صنف', {'n': a.totalProducts}));
      case CategoryDeleteBlock.badDestination:
        parts.add(tr('تصنيف النقل المختار غير صالح'));
    }
  }
  return tr('تعذّر حذف التصنيف «{name}»: {reasons}',
      {'name': a.category?.name ?? '', 'reasons': parts.join('، ')});
}
