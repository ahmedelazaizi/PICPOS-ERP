// «يستخدمه: …» — أيُّ إجراءاتِ الواجهة تطبع بهذا النوع من المستندات.
//
// ⚠️ كلُّ سطرٍ **مقروءٌ من الكود** لا مفترَض (مسحُ منادي `printWithTemplate` و
// `InvoiceGenerator`/`PrintingService`):
//  * `sales_invoice`   ← `printSalesInvoiceDocument` (تفاصيل/قائمة الفاتورة)،
//    و`printSalesInvoice` (حفظ وطباعة، كشف الحساب، تقرير المبيعات، عرض السعر
//    — عرضُ السعر لا صفَّ له هنا: `quotations_tab` يمرّر `sales_invoice`).
//  * `sales_receipt`   ← `printReceipt` (إيصال نقطة البيع، آخر فاتورة، إعادة
//    الطباعة، مرتجع بلا فاتورة).
//  * `sales_return`    ← `printSalesReturnReceipt` ومرتجعٌ له رابطةٌ في
//    `printReceipt`.
//  * `purchase_*`      ← `InvoiceGenerator.printPurchaseInvoice(isReturn)`.
//  * `kitchen_order`   ← `printWorkOrderReceipt`.
//  * `shift_closing`   ← `shift_closing_print`.
//  * `party_statement` ← `printPartyStatement`.
//  * `quotation`/`report` بلا مسارٍ خاصٍّ: يُقال ذلك صراحةً بدل ادّعاءِ زرٍّ.
import 'package:picpos_erp/core/i18n/tr.dart';

/// نصُّ «يستخدمه: …» لـ[documentType] — `null` لنوعٍ مجهول.
String? documentUsageLine(String documentType) {
  final actions = switch (documentType) {
    'sales_invoice' => tr(
      'طباعة الفاتورة من تفاصيل الفاتورة، حفظ وطباعة، عرض السعر، طباعة فاتورة من كشف الحساب وتقرير المبيعات',
    ),
    'sales_receipt' => tr(
      'إيصال نقطة البيع، آخر فاتورة، إعادة الطباعة، مرتجع بلا فاتورة',
    ),
    'sales_return' => tr('طباعة المرتجع'),
    'purchase_invoice' => tr('طباعة فاتورة المشتريات'),
    'purchase_return' => tr('طباعة مرتجع المشتريات'),
    'quotation' => tr(
      'لا مسار طباعة خاص — عرض السعر يطبع بقالب فاتورة المبيعات',
    ),
    'kitchen_order' => tr('طباعة طلب المطبخ'),
    'shift_closing' => tr('إقفال الوردية'),
    'party_statement' => tr('كشف الحساب'),
    'report' => tr('لا مسار قوالب — التقارير تُطبع بتصميمها المدمج'),
    _ => null,
  };
  if (actions == null) return null;
  return tr('يستخدمه: {actions}', {'actions': actions});
}
