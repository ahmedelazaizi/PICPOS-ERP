// مرشِّحاتُ سجلّ مرتجعات المبيعات: عميلٌ · رقمُ الفاتورة الأصل · مستخدمٌ ·
// فرعٌ · حالةٌ (فعّال/ملغى) · نوعُ المرتجع (بفاتورة/سريع/بلا فاتورة).
// (المدى الزمنيُّ يُطبَّق عند القراءة بمدى السجلّ نفسِه.)
import 'return_draft.dart';

/// حالةُ المرتجع للترشيح: كلّها · فعّالةٌ (مسوّدةٌ أو معتمدة) · ملغاة.
enum ReturnActiveFilter { all, active, cancelled }

class SalesReturnFilter {
  const SalesReturnFilter({
    this.customerId,
    this.invoiceQuery = '',
    this.userId,
    this.branchId,
    this.status = ReturnActiveFilter.all,
    this.type,
  });

  final int? customerId;
  final String invoiceQuery;
  final int? userId;
  final int? branchId;
  final ReturnActiveFilter status;
  final ReturnRecordType? type;

  bool get isEmpty =>
      customerId == null &&
      invoiceQuery.trim().isEmpty &&
      userId == null &&
      branchId == null &&
      status == ReturnActiveFilter.all &&
      type == null;

  /// `copyWith` يسمح بمسح حقلٍ بـ`clear*`.
  SalesReturnFilter copyWith({
    int? customerId,
    bool clearCustomer = false,
    String? invoiceQuery,
    int? userId,
    bool clearUser = false,
    int? branchId,
    bool clearBranch = false,
    ReturnActiveFilter? status,
    ReturnRecordType? type,
    bool clearType = false,
  }) => SalesReturnFilter(
    customerId: clearCustomer ? null : (customerId ?? this.customerId),
    invoiceQuery: invoiceQuery ?? this.invoiceQuery,
    userId: clearUser ? null : (userId ?? this.userId),
    branchId: clearBranch ? null : (branchId ?? this.branchId),
    status: status ?? this.status,
    type: clearType ? null : (type ?? this.type),
  );

  bool matches(ReturnRecordRow r) {
    if (customerId != null && r.partyId != customerId) return false;
    final q = invoiceQuery.trim().toLowerCase();
    if (q.isNotEmpty &&
        !(r.originalInvoiceNumber ?? '').toLowerCase().contains(q)) {
      return false;
    }
    if (userId != null && r.userId != userId) return false;
    if (branchId != null && r.branchId != branchId) return false;
    final cancelled =
        r.status == ReturnRecordStatus.cancelled ||
        r.status == ReturnRecordStatus.rejected;
    switch (status) {
      case ReturnActiveFilter.all:
        break;
      case ReturnActiveFilter.active:
        if (cancelled) return false;
      case ReturnActiveFilter.cancelled:
        if (!cancelled) return false;
    }
    if (type != null && r.returnType != type) return false;
    return true;
  }

  List<T> apply<T>(Iterable<T> items, ReturnRecordRow Function(T) rowOf) => [
    for (final i in items)
      if (matches(rowOf(i))) i,
  ];
}
