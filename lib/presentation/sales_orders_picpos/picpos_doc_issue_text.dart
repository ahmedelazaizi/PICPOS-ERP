// نصُّ سببِ منع الحفظ لكل [SalesDocumentIssue] (يُترجَم عبر `tr`).
import '../../core/i18n/tr.dart';
import '../../domain/models/sales_document_line.dart';

String picposDocIssueText(SalesDocumentIssue i) {
  if (i == SalesDocumentIssue.missingCustomer) return tr('اختر العميل.');
  if (i == SalesDocumentIssue.missingWarehouse) return tr('اختر المستودع.');
  if (i == SalesDocumentIssue.noLines) return tr('أضف صنفاً واحداً على الأقل.');
  if (i == SalesDocumentIssue.invalidQuantity) {
    return tr('الكمية يجب أن تكون أكبر من صفر.');
  }
  if (i == SalesDocumentIssue.negativePrice) return tr('السعر لا يكون سالباً.');
  if (i == SalesDocumentIssue.invalidDiscount) {
    return tr('نسبة الخصم بين 0 و100.');
  }
  if (i == SalesDocumentIssue.invalidExchangeRate) {
    return tr('سعر الصرف يجب أن يكون أكبر من صفر.');
  }
  if (i == SalesDocumentIssue.customerRefTooLong) {
    return tr('مرجع العميل لا يتجاوز 100 حرف.');
  }
  if (i == SalesDocumentIssue.expectedBeforeDate) {
    return tr('موعد التسليم قبل تاريخ الطلب.');
  }
  if (i == SalesDocumentIssue.validityBeforeDate) {
    return tr('تاريخ الصلاحية قبل تاريخ العرض.');
  }
  if (i == SalesDocumentIssue.unknownDeliveryTerms) {
    return tr('شروط التسليم غير معروفة.');
  }
  return tr('طريقة الدفع غير معروفة.');
}
