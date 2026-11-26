// واجهةُ المستودع المجرَّدة لشاشة طلب البيع. لا تستورد `data/database`:
// الشاشةُ تعمل عليها وحدَها، والتنفيذُ الحقيقيُّ يُكتب عند الربط (S6C.2).
import '../../domain/models/sales_order_draft.dart';

abstract class SalesOrderFormRepository {
  /// يحفظ المسوّدة (إنشاءً أو تحديثاً) ويُرجع معرّفَ الطلب.
  Future<SalesOrderDraft> saveDraft(SalesOrderDraft draft);

  /// «اعتماد طلب البيع»: مسودةٌ ← مؤكَّد. يُرجع المستندَ بعد الاعتماد.
  Future<SalesOrderDraft> approve(SalesOrderDraft draft);

  /// «تحويل إلى فاتورة»: يُرجع معرّفَ الفاتورة الناتجة.
  Future<int> convertToInvoice(int orderId);

  /// «تحويل جزئي» (P3-ج2): lineId ← الكمية (≤ المتبقّي)؛ يعيد الفاتورة الناتجة.
  /// المنفذُ الحقيقيّ يستدعي `POST /api/sales-orders/{id}/convert` بجسمٍ lines.
  Future<int> convertPartially(int orderId, Map<int, double> qtyByLineId);

  /// «إلغاء الطلب» بسببٍ تجمعه الواجهة: يُسجَّل السببُ في سجلّ النشاط
  /// (`activity_logs`، إجراء `cancel`) لا في أعمدة (قرار المالك س-1).
  /// يُرجع المستندَ بعد الإلغاء. الصلاحيةُ `sales_orders_delete`.
  Future<SalesOrderDraft> cancel(SalesOrderDraft draft, String reason);

  /// رقمُ الفاتورة الناتجة للعرض والفتح (أو `null` إن تعذّر).
  Future<String?> invoiceNumberOf(int invoiceId);
}

