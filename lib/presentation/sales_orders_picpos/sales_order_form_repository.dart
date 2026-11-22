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
}
