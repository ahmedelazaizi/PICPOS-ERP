// واجهةُ المستودع المجرَّدة لشاشة عرض السعر. لا تستورد `data/database`؛
// التنفيذُ الحقيقيُّ عند الربط (S6C.3).
import '../../domain/models/quotation_draft.dart';

abstract class QuotationFormRepository {
  Future<QuotationDraft> saveDraft(QuotationDraft draft);

  /// «حفظ واعتماد»: يحفظ ويضع الحالة «معتمد».
  Future<QuotationDraft> saveAndApprove(QuotationDraft draft);

  /// «تحويل إلى طلب بيع»: يُرجع معرّفَ الطلب (ويرفض التكرار).
  Future<int> convertToSalesOrder(int quotationId);

  /// «تحويل جزئي إلى طلب بيع» (P3-ج2، م-7: عرض ← طلب فقط): lineId ← الكمية.
  /// المنفذُ الحقيقيّ: `POST /api/quotations/{id}/convert-to-order` بجسمٍ lines.
  Future<int> convertToSalesOrderPartially(int quotationId, Map<int, double> qtyByLineId);

  /// المتابعةُ التجاريّة (sent/accepted/rejected أو null): `PUT /api/quotations/{id}/followup`.
  Future<void> setFollowup(int quotationId, String? followup);

  /// «تحويل إلى فاتورة» (التحويل القائم): يُرجع معرّفَ الفاتورة.
  Future<int> convertToInvoice(int quotationId);

  /// «نسخ العرض»: صفٌّ جديد برقمٍ جديد؛ يُرجع المسودةَ المحفوظة.
  Future<QuotationDraft> copyQuotation(QuotationDraft source);

  /// «إلغاء العرض» بسببٍ تجمعه الواجهة: يُسجَّل في سجلّ النشاط لا في أعمدة
  /// (قرار المالك س-1). الصلاحيةُ `quotes_manage`.
  Future<QuotationDraft> cancel(QuotationDraft draft, String reason);

  /// رقمُ الطلب/الفاتورة الناتجين للعرض والفتح (أو `null` إن تعذّر).
  Future<String?> salesOrderNumberOf(int orderId);
  Future<String?> invoiceNumberOf(int invoiceId);
}

