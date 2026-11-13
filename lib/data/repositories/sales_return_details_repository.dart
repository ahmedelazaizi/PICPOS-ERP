// قراءاتُ تفاصيل مرتجع المبيعات ومرشِّحاته — بنودٌ، قيودٌ، سجلُّ إلغاء،
// وأسماءُ المستخدمين/الفروع لقوائم المرشِّحات، ومرتجعاتُ فاتورةٍ بعينها.
//
// ⚠️ قراءةٌ فقط: لا ترحيلَ ولا تعديلَ ولا تغييرَ مخطّط.
import 'package:drift/drift.dart';

import '../../domain/models/sales_return_details.dart';
import '../database/database.dart';
import 'return_drafts_repository.dart';

/// أسماءُ المرجعيّات لقوائم المرشِّحات (مستخدمون · فروع).
class ReturnRecordLookups {
  const ReturnRecordLookups({this.users = const {}, this.branches = const {}});
  final Map<int, String> users;
  final Map<int, String> branches;
}

class SalesReturnDetailsRepository {
  SalesReturnDetailsRepository(this._db);

  final AppDatabase _db;

  Future<SalesReturnDetails> details(SalesReturnDetailsKey key) async {
    if (key.isDraft) return const SalesReturnDetails();

    final rawItems = await _db.getSalesReturnItemDetails(key.originalInvoiceId);
    final items = [
      for (final m in rawItems)
        SalesReturnDetailItem(
          name: (m['product_name'] as String?) ?? '#${m['product_id']}',
          quantity: (m['returned_qty'] as num?)?.toDouble() ?? 0,
          unitAmount: (m['unit_cost'] as num?)?.toDouble() ?? 0,
        ),
    ];

    final refIds = <int>{
      key.originalInvoiceId,
      if (key.documentId != null) key.documentId!,
    }.toList();
    final jes =
        await (_db.select(_db.journalEntries)
              ..where(
                (j) =>
                    j.referenceType.isIn(const [
                      'sales_return',
                      'sales_return_damaged',
                      'return_cancel',
                    ]) &
                    j.referenceId.isIn(refIds) &
                    j.isDeleted.equals(false),
              )
              ..orderBy([(j) => OrderingTerm.asc(j.entryDate)]))
            .get();

    final logs =
        await (_db.select(_db.activityLogs)
              ..where(
                (a) =>
                    a.action.equals('cancel_return') &
                    a.entityType.equals('invoice') &
                    a.entityId.equals(key.originalInvoiceId),
              )
              ..orderBy([(a) => OrderingTerm.desc(a.createdAt)]))
            .get();

    return SalesReturnDetails(
      items: items,
      journalEntries: [
        for (final j in jes)
          SalesReturnJournalLink(
            id: j.id,
            number: j.entryNumber,
            date: j.entryDate,
            referenceType: j.referenceType,
          ),
      ],
      cancelHistory: [
        for (final a in logs)
          SalesReturnCancelEvent(
            at: a.createdAt,
            userName: a.userName,
            description: a.description,
          ),
      ],
    );
  }

  Future<ReturnRecordLookups> lookups() async {
    final users = await _db.select(_db.users).get();
    final branches = await _db.select(_db.branches).get();
    return ReturnRecordLookups(
      users: {for (final u in users) u.id: u.displayName},
      branches: {for (final b in branches) b.id: b.name},
    );
  }

  /// مرتجعاتُ فاتورةٍ بعينها (مرحَّلةٌ + ملغاةٌ + مسوّدات) — لرابط «عرض المرتجعات»
  /// في شاشة الفاتورة. تقرأ كاملَ المدى ثم تصفّي بالفاتورة.
  Future<List<SalesReturnRecordEntry>> forInvoice(
    ReturnDraftsRepository drafts,
    int invoiceId, {
    Set<int>? branchIds,
  }) async {
    final all = await drafts.salesRecords(
      from: DateTime(2000),
      to: DateTime.now().add(const Duration(days: 1)),
      branchIds: branchIds,
    );
    return [
      for (final e in all)
        if (e.row.originalInvoiceId == invoiceId) e,
    ];
  }
}
