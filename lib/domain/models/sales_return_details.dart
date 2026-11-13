// تفاصيلُ مرتجع مبيعاتٍ للعرض — بنودٌ، قيودٌ مرتبطة، وسجلُّ الإلغاء.
//
// أنواعٌ نقيّةٌ: الشاشاتُ لا تستورد `data/database` (حارسُ
// `presentation_db_import_guard`) فتأتي القيمُ جاهزةً من
// `SalesReturnDetailsRepository`.
import 'return_draft.dart';

/// بندٌ مرتجَع.
class SalesReturnDetailItem {
  const SalesReturnDetailItem({
    required this.name,
    required this.quantity,
    required this.unitAmount,
  });

  final String name;
  final double quantity;
  final double unitAmount;
}

/// قيدٌ محاسبيٌّ مرتبطٌ بالمرتجع (قيد الترحيل أو قيد الإلغاء العكسيّ).
class SalesReturnJournalLink {
  const SalesReturnJournalLink({
    required this.id,
    required this.number,
    required this.date,
    this.referenceType,
  });

  final int id;
  final String number;
  final DateTime date;

  /// `sales_return` أو `return_cancel`…
  final String? referenceType;

  bool get isCancellation => referenceType == 'return_cancel';
}

/// سطرٌ في سجلّ إلغاء المرتجع (من سجلّ النشاط).
class SalesReturnCancelEvent {
  const SalesReturnCancelEvent({
    required this.at,
    required this.userName,
    required this.description,
  });

  final DateTime at;
  final String userName;

  /// يحمل «السبب: …» كما كُتب عند الإلغاء.
  final String description;
}

class SalesReturnDetails {
  const SalesReturnDetails({
    this.items = const [],
    this.journalEntries = const [],
    this.cancelHistory = const [],
  });

  final List<SalesReturnDetailItem> items;
  final List<SalesReturnJournalLink> journalEntries;
  final List<SalesReturnCancelEvent> cancelHistory;
}

/// طلبُ تفاصيل: صفٌّ من السجلّ (الفاتورة الأصل + معرّف مستند المرتجع إن وُجد).
class SalesReturnDetailsKey {
  const SalesReturnDetailsKey({
    required this.originalInvoiceId,
    this.documentId,
    this.isDraft = false,
  });

  factory SalesReturnDetailsKey.of(ReturnRecordRow r) =>
      SalesReturnDetailsKey(
        originalInvoiceId: r.originalInvoiceId,
        documentId: r.documentId,
        isDraft: r.status == ReturnRecordStatus.draft,
      );

  final int originalInvoiceId;
  final int? documentId;
  final bool isDraft;

  @override
  bool operator ==(Object other) =>
      other is SalesReturnDetailsKey &&
      other.originalInvoiceId == originalInvoiceId &&
      other.documentId == documentId &&
      other.isDraft == isDraft;

  @override
  int get hashCode => Object.hash(originalInvoiceId, documentId, isDraft);
}
