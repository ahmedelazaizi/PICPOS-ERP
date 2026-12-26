// PERM-1 / CASH-2 — جهازُ العميل: فاتورةُ البيع أو الشراء لا تصير ملغاةً إلا
// بجواب الجهاز الرئيسي. ما لم يصل (انقطاع أو تأخّر) يبقى «بانتظار الجهاز
// الرئيسي»، والرفضُ المتأخّر يظهر في شاشة المزامنة كرفض الصندوق الصادر.
import 'package:drift/drift.dart';

import '../../core/i18n/tr.dart';
import '../../core/utils/uuid_v7.dart';
import '../../services/client_write_interceptor.dart';
import '../../services/offline_sync_worker.dart';
import '../database/database.dart';

class VoidPendingException implements Exception {
  VoidPendingException(this.invoiceNumber);
  final String invoiceNumber;

  @override
  String toString() => tr(
      'إلغاء الفاتورة {p0} بانتظار الجهاز الرئيسي — تبقى قائمة حتى يقبله.',
      {'p0': invoiceNumber});
}

/// [table]: اسمُ الجدول في الصندوق الصادر؛ [gidKey]: معرّفُ الفاتورة في الحمولة.
enum HostVoid {
  sale('sales', 'salesGlobalId'),
  purchase('purchase_invoices', 'purchaseGlobalId');

  const HostVoid(this.table, this.gidKey);
  final String table;
  final String gidKey;
}

extension VoidOnHost on AppDatabase {
  /// A void of this [voidGlobalId] is still in the outbox, unanswered.
  Future<bool> voidWaiting(HostVoid kind, String voidGlobalId) async {
    final rows = await (select(syncOutbox)
          ..where((o) =>
              o.targetTable.equals(kind.table) &
              o.operation.equals('void') &
              o.status.isNotIn(const ['synced', 'dead_letter'])))
        .get();
    return rows.any((r) => r.payload.contains(voidGlobalId));
  }

  /// The host accepted the void in [payload]: mark the invoice here.
  Future<void> markVoidAccepted(
      HostVoid kind, Map<String, dynamic> payload) async {
    final gid = payload[kind.gidKey] as String?;
    final number = payload['invoiceNumber'] as String?;
    switch (kind) {
      case HostVoid.sale:
        Future<SalesInvoiceData?> by(GeneratedColumn<String> c, String? v) =>
            v == null
                ? Future.value()
                : (select(salesInvoices)..where((_) => c.equals(v)))
                    .getSingleOrNull();
        final invoice = await by(salesInvoices.globalId, gid) ??
            await by(salesInvoices.invoiceNumber, number);
        if (invoice != null) {
          await updateSalesInvoiceStatus(invoice.id, 'voided');
        }
      case HostVoid.purchase:
        Future<PurchaseInvoiceData?> by(GeneratedColumn<String> c, String? v) =>
            v == null
                ? Future.value()
                : (select(purchaseInvoices)..where((_) => c.equals(v)))
                    .getSingleOrNull();
        final invoice = await by(purchaseInvoices.globalId, gid) ??
            await by(purchaseInvoices.invoiceNumber, number);
        if (invoice != null) {
          await updatePurchaseInvoiceStatus(invoice.id, 'voided');
        }
    }
  }

  /// Sends one void and returns only on the host's yes, after [onAccepted].
  /// Unreached or slow, the invoice stays live and [VoidPendingException] says
  /// it waits; a refusal is thrown with its reason. A mirror is awaited by
  /// `dispatchWrite` and its failure propagates.
  ///
  /// [payload] is what the outbox would replay: `globalId`, `invoiceNumber`
  /// and [HostVoid.gidKey] are read from it.
  Future<void> submitVoidToHost(
    HostVoid kind, {
    required Map<String, dynamic> payload,
    required Future<bool> Function() submit,
    required Future<void> Function() onAccepted,
    required String tag,
  }) async {
    final voidGlobalId = payload['globalId'] as String;
    final number = '${payload['invoiceNumber']}';
    if (await voidWaiting(kind, voidGlobalId)) {
      throw VoidPendingException(number);
    }
    var answered = false;
    var stoppedWaiting = false;
    Future<bool> send() async {
      try {
        final done = await submit();
        answered = true;
        if (stoppedWaiting && !await voidWaiting(kind, voidGlobalId)) {
          await onAccepted();
        }
        return done;
      } on ServerRejectedException catch (e) {
        if (stoppedWaiting) {
          await _recordLateVoidRefusal(kind, payload, e.message);
        }
        rethrow;
      }
    }

    await ClientWriteInterceptor.dispatchWrite(
      send,
      tag: tag,
      surfaceRejection: true, // DEFECT-030
    );
    stoppedWaiting = true;
    if (!answered || await voidWaiting(kind, voidGlobalId)) {
      throw VoidPendingException(number);
    }
    await onAccepted();
  }

  /// A refusal that arrived after the screen stopped waiting.
  Future<void> _recordLateVoidRefusal(
      HostVoid kind, Map<String, dynamic> payload, String reason) async {
    final id = await addToSyncOutbox(
      tableName: kind.table,
      recordId: '${payload[kind.gidKey] ?? payload['invoiceNumber']}',
      operation: 'void',
      payload: payload,
      idempotencyKey: UuidV7.generate(),
    );
    await markAsSyncDeadLetter(id, reason);
    OfflineSyncWorker.instance.lastDeadLetterEvent.value = DeadLetterEvent(
      table: kind.table,
      operation: 'void',
      reason: reason,
      timestamp: DateTime.now(),
    );
  }
}
