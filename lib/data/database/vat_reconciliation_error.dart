// م-ح-55 (أ) / ج2-05 — تسوية ضريبة المبيعات: لا تخطٍّ صامت لمكوّن فاشل.
//
// كان استعلام مرتجعات المشتريات وقراءة أرصدة الأستاذ يُلتقطان بـ`debugPrint`
// ويكمل التقرير برقمٍ ناقص (فرق ضريبي وهمي لا أثر يدلّ على سببه). الآن أي
// مكوّن يفشل يرفع [VatReconciliationException] فتعرضه شاشة التقرير برسالة
// صريحة بدل أرقام ناقصة. لا تغيير في حسابات التسوية نفسها.
import 'package:flutter/foundation.dart';

class VatReconciliationException implements Exception {
  VatReconciliationException(this.component, this.cause);

  /// اسم المكوّن الفاشل بالعربية (يظهر في الرسالة).
  final String component;
  final Object cause;

  @override
  String toString() => 'تعذّر إكمال تسوية ضريبة المبيعات: فشل حساب '
      '$component، فلا تُعرض أرقام ناقصة. أعد المحاولة أو تواصل مع الدعم. '
      '($cause)';
}

/// ينفّذ مكوّناً من التسوية؛ أي فشل يُعاد رميه بنوع صريح (لا ابتلاع).
Future<T> runVatReconciliationComponent<T>(
  String component,
  Future<T> Function() query,
) async {
  try {
    return await query();
  } on VatReconciliationException {
    rethrow;
  } catch (e, st) {
    debugPrint('[VAT-RECON] تعذّر حساب $component: $e\n$st');
    throw VatReconciliationException(component, e);
  }
}
