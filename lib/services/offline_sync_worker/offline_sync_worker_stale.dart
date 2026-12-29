// OfflineSyncWorker - rows that wait too long.
part of '../offline_sync_worker.dart';

/// How long a row may wait in the queue before the operator is told.
const Duration kStaleOutboxAge = Duration(days: 1);

/// ن4: a row the main answers with its own trouble is kept and sent again, and
/// only a counter shows it. After a day it is said aloud, once a day.
extension OfflineSyncWorkerStale on OfflineSyncWorker {
  Future<void> _announceStaleRows() async {
    final now = DateTime.now();
    if (_staleSaidAt != null &&
        now.difference(_staleSaidAt!) < kStaleOutboxAge) {
      return;
    }
    try {
      final rows = await (_db!.select(_db!.syncOutbox)
            ..where((o) =>
                o.status.equals('pending') &
                o.createdAt.isSmallerThanValue(now.subtract(kStaleOutboxAge)))
            ..orderBy([(o) => OrderingTerm.asc(o.createdAt)]))
          .get();
      if (rows.isEmpty) return;
      _staleSaidAt = now;
      staleNotice.value = tr(
          'عمليات لم تصل إلى الجهاز الرئيسي منذ أكثر من يوم: {p0}. راجعها في شاشة المزامنة.',
          {'p0': rows.length});
      await DiagnosticLogger.log(
          'SYNC-WARN',
          '⏰ ${rows.length} row(s) waiting for more than a day; oldest '
              '${rows.first.targetTable}/${rows.first.operation} '
              'id=${rows.first.id} since ${rows.first.createdAt} '
              'reason=${rows.first.lastError}');
    } catch (e) {
      debugPrint('[OfflineSyncWorker] stale rows check failed: $e');
    }
  }
}
