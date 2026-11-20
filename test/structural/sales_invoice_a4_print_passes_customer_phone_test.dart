// حارسُ العقد (DEFECT-098): طباعةُ فاتورة المبيعات A4 **المحفوظة** تمرّر هاتفَ
// العميل إلى المولّد كما تفعل المعاينةُ.
//
// ═══ العيب ═══
// `getSalesPrintData` يحمل `customerPhone` و`adhocCustomerPhone`، و
// `InvoiceGenerator.printSalesInvoice` يقبل `customerPhone` ويمرّره لقالب A4،
// ومعاينةُ A4 تمرّره — أمّا `printSalesInvoiceA4` فكان يُسقطه: فالورقةُ
// المطبوعة بعد الحفظ بلا هاتفٍ حيث تعرضه المعاينةُ قبل الحفظ.
//
// لا مقبسَ وقتَ التشغيل في `InvoiceGenerator` (دالّةٌ ساكنة)، فالحارسُ
// بنيويٌّ على جسم الدالّة وحدَها — نفسُ نمط
// sales_invoice_preview_has_no_number_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _code(String path) => [
      for (final line in File(path).readAsStringSync().split('\n'))
        if (!line.trimLeft().startsWith('//')) line.replaceAll('\r', ''),
    ].join('\n');

void main() {
  test('🔴 printSalesInvoiceA4 تمرّر customerPhone (والعميلُ لمرّةٍ واحدة احتياطاً)', () {
    final code = _code('lib/services/printing_service.dart');
    final start = code.indexOf('Future<bool> printSalesInvoiceA4(int invoiceId) async');
    expect(start, greaterThan(0), reason: 'تنفيذُ طباعة A4 المحفوظة اختفى');
    final end = code.indexOf('Future<bool> printPurchaseInvoiceA4(', start);
    expect(end, greaterThan(start));
    final body = code.substring(start, end);
    expect(
      body.contains(
        'customerPhone: printData.customerPhone ?? printData.adhocCustomerPhone',
      ),
      isTrue,
      reason: '🔴 الورقةُ المحفوظةُ تُسقط هاتفَ العميل الذي تعرضه المعاينة',
    );
  });
}
