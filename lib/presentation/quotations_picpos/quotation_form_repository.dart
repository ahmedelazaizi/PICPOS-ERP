// واجهةُ المستودع المجرَّدة لشاشة عرض السعر. لا تستورد `data/database`؛
// التنفيذُ الحقيقيُّ عند الربط (S6C.3).
import '../../domain/models/quotation_draft.dart';

abstract class QuotationFormRepository {
  Future<QuotationDraft> saveDraft(QuotationDraft draft);

  /// «حفظ واعتماد»: يحفظ ويضع الحالة «معتمد».
  Future<QuotationDraft> saveAndApprove(QuotationDraft draft);

  /// «تحويل إلى طلب بيع»: يُرجع معرّفَ الطلب (ويرفض التكرار).
  Future<int> convertToSalesOrder(int quotationId);

  /// «تحويل إلى فاتورة» (التحويل القائم): يُرجع معرّفَ الفاتورة.
  Future<int> convertToInvoice(int quotationId);

  /// «نسخ العرض»: صفٌّ جديد برقمٍ جديد؛ يُرجع المسودةَ المحفوظة.
  Future<QuotationDraft> copyQuotation(QuotationDraft source);
}
