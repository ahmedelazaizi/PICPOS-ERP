part of 'activity_log_picpos_screen.dart';

/// نطاقاتُ تقارير السجلّ في مركز التقارير.
///
/// كلُّ قائمةٍ مشتقّةٌ من تسميات `_ActivityLogPicposScreenState.actionLabels`
/// نفسِها لا من تخمين: أُخذت المفاتيحُ التي تحمل الفعلَ العربيَّ المقصود
/// («إلغاء/حذف» لمستند · «طباعة» · تعديلٌ على مستندٍ صادر). فإن أُضيف فعلٌ
/// جديدٌ إلى `actionLabels` بنفس المعنى فمكانُه هنا أيضاً — ويحرسه
/// `test/unit/activity_log_presets_test.dart`.
abstract final class ActivityLogPresets {
  /// «الفواتير الملغاة وأسبابها» — إلغاءُ مستندٍ صادرٍ أو حذفُه.
  static const List<String> voided = [
    'void',
    'delete_invoice',
    'cancel_return',
    'delete_purchase',
    'table_order_cancel',
  ];

  /// «متى طُبع كل مستند ومن قبل من» — كلُّ فعلٍ تسميتُه تبدأ بـ«طباعة».
  ///
  /// كانت الفجوةُ هنا مقيسةً ومعلَنة: `print_report` و`print_return` تسميتان
  /// موروثتان من UralCash **بلا كاتب**، فطباعةُ الفواتير والتقارير لم تكن
  /// تُسجَّل إطلاقاً. وقد بُنيت (‏أمرُ المالك 2026-08-26): `PrintingServiceImpl`
  /// يكتب الفواتيرَ من مَخنقها الوحيد، و`PdfComputeHelper.onPrinted` يكتب
  /// التقارير. فالمفاتيحُ الأربعةُ الأولى صارت حيّةً ولها كاتبٌ حقيقيّ —
  /// ويحرس ذلك `activity_log_presets_test`.
  static const List<String> printed = [
    'print_invoice',
    'print_return',
    'print_purchase_invoice',
    'print_report',
    'table_print_bill',
    'offer_print',
  ];

  /// «الفواتير والمستندات المعدلة» — تعديلٌ يقع على مستندٍ **صادرٍ** لا على
  /// بياناتٍ أساسيّة. تعديلُ صنفٍ أو مستخدمٍ ليس منها عمداً.
  /// ⚠️ و`update_payment` مستبعَدٌ للسبب نفسِه: تسميةٌ بلا كاتب.
  static const List<String> documentEdits = [
    'price_override',
    'table_discount',
    'table_tax',
    'table_transfer',
    'table_partial_transfer',
    'table_merge',
  ];
}
