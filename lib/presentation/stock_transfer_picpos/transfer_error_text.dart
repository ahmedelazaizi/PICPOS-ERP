import 'package:picpos_erp/core/i18n/tr.dart';

/// Arabic reason for a refusal of the transfer approval flow. The services throw
/// `WhError(code)`; its `toString()` is `WhError(<code>)`, so the code is read
/// from the text (keeps the presentation layer off the services' types).
String transferErrorText(Object e) {
  final code = RegExp(r'WhError\((\w+)\)').firstMatch('$e')?.group(1);
  if (code == null) {
    return '$e'.replaceFirst(RegExp(r'^(Bad state|Exception): '), '');
  }
  // Built per call (not static) so tr() follows the active locale; a switch/case
  // body would be flagged by i18n_runtime_safety_test.
  final messages = <String, String>{
    'permission_denied': tr('ليست لديك صلاحية لهذا الإجراء'),
    'self_approval': tr('لا يجوز لمنشئ الطلب أو منفّذه اعتماده بنفسه'),
    'location_mismatch': tr('الموقع لا يتبع المستودع المحدد'),
    'insufficient_stock': tr('الكمية المطلوبة أكبر من المتاح في موقع الإرسال'),
    'location_stock_insufficient': tr('رصيد موقع الإرسال لا يكفي'),
    'same_warehouse': tr('لا يمكن التحويل لنفس المستودع'),
    'invalid_transition': tr('لا يمكن تنفيذ هذا الإجراء في الحالة الحالية للتحويل'),
    'stale': tr('تغيّر المستند من جهاز آخر، حدّث القائمة وأعد المحاولة'),
    'over_receipt': tr('الكمية المستلمة أكبر من المرسلة'),
    'accounts_not_mapped': tr('حسابات المخزون أو بضاعة بالطريق غير مربوطة في الإعدادات'),
    'period_closed': tr('الفترة المحاسبية مغلقة'),
    'host_unreachable': tr('تعذّر الاتصال بالجهاز الرئيسي'),
    'warehouse_forbidden': tr('هذا المستودع خارج نطاق صلاحياتك'),
    'doc_not_found': tr('مستند التحويل غير موجود'),
  };
  return messages[code] ?? tr('تعذّر تنفيذ العملية ({p0})', {'p0': code});
}
