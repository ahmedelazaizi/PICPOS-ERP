// PERM-1 — جهازُ العميل: فاتورةُ الشراء لا تصير ملغاةً إلا بجواب الجهاز الرئيسي.
// ما لم يصل (انقطاع أو تأخّر) يبقى «بانتظار الجهاز الرئيسي»، والرفضُ المتأخّر
// يظهر في شاشة المزامنة كرفض الصندوق الصادر.
import 'package:drift/drift.dart';

import '../../core/i18n/tr.dart';
import '../../core/utils/uuid_v7.dart';
import '../../services/offline_sync_worker.dart';
import '../database/database.dart';

class PurchaseVoidPendingException implements Exception {
  PurchaseVoidPendingException(this.invoiceNumber);
  final String invoiceNumber;

  @override
  String toString() => tr(
      'إلغاء الفاتورة {p0} بانتظار الجهاز الرئيسي — تبقى قائمة حتى يقبله.',
      {'p0': invoiceNumber});
}

extension PurchaseVoidOnHost on AppDatabase {
  /// A void of this [voidGlobalId] is still in the outbox, unanswered.
  Future<bool> purchaseVoidWaiting(String voidGlobalId) async {
    final rows = await (select(syncOutbox)
          ..where((o) =>
              o.targetTable.equals('purchase_invoices') &
              o.operation.equals('void') &
              o.status.isNotIn(const ['synced', 'dead_letter'])))
        .get();
    return rows.any((r) => r.payload.contains(voidGlobalId));
  }

  /// The host accepted the void in [payload]: mark the invoice here.
  Future<void> markPurchaseVoidAccepted(Map<String, dynamic> payload) async {
    final gid = payload['purchaseGlobalId'] as String?;
    final number = payload['invoiceNumber'] as String?;
    var invoice = gid == null
        ? null
        : await (select(purchaseInvoices)..where((i) => i.globalId.equals(gid)))
            .getSingleOrNull();
    if (invoice == null && number != null) {
      invoice = await (select(purchaseInvoices)
            ..where((i) => i.invoiceNumber.equals(number)))
          .getSingleOrNull();
    }
    if (invoice == null) return;
    await updatePurchaseInvoiceStatus(invoice.id, 'voided');
  }

  /// A refusal that arrived after the screen stopped waiting.
  Future<void> recordLateVoidRefusal(
      Map<String, dynamic> payload, String reason) async {
    final id = await addToSyncOutbox(
      tableName: 'purchase_invoices',
      recordId: '${payload['purchaseGlobalId'] ?? payload['invoiceNumber']}',
      operation: 'void',
      payload: payload,
      idempotencyKey: UuidV7.generate(),
    );
    await markAsSyncDeadLetter(id, reason);
    OfflineSyncWorker.instance.lastDeadLetterEvent.value = DeadLetterEvent(
      table: 'purchase_invoices',
      operation: 'void',
      reason: reason,
      timestamp: DateTime.now(),
    );
  }
}
