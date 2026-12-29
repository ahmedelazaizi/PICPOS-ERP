part of '../client_write_interceptor.dart';

/// Keeps in sight what HQ refused after the till stopped waiting for its answer.
class _LateRefusal {
  _LateRefusal._();

  /// Set in the zone of a [_CwiCoreSupport.dispatchWrite] submit that shows its rejection:
  /// answers whether the caller has stopped waiting for it.
  static const Object _key = #picposLateVerdict;

  static const _savedFirst = {'sales', 'sales_returns', 'sales_exchanges'};

  /// BLK-1: a sale or a collection HQ refused after [_CwiCoreSupport.dispatchWrite] stopped
  /// waiting is already saved here, and the throw reaches nobody. It takes its
  /// place among the refused rows of the sync screen, with its reason, where it
  /// can be retried or deleted and where a shift close finds it. A void keeps
  /// its own late refusals (`void_on_host.dart`). BUGS-1: a return and an
  /// exchange as well; an exchange is saved here before it is sent at all.
  static Future<void> keep(
      String tableName,
      String operation,
      Map<String, dynamic> payload,
      String idempotencyKey,
      Object error) async {
    final gaveUp = Zone.current[_key] as bool Function()?;
    final db = _CwiCoreSupport.database;
    if (gaveUp == null || !gaveUp() || db == null || WriteRouter.isWebClient) {
      return;
    }
    if (!_savedFirst.contains(tableName) || operation == 'void') return;
    final rejection = serverRejectionOf(error);
    if (rejection == null) return;
    final reason = '$rejection';
    // ز1: «حدّث هذا الجهاز» ليس رفضاً للبيع: ينتظر في الصادر ويصل بعد الترقية.
    final waits = outboxConflictOf(error) == OutboxConflict.waitsForUpgrade;
    try {
      // One transaction: the worker must not see the row pending and resend it.
      await db.transaction(() async {
        final id = await db.addToSyncOutbox(
          tableName: tableName,
          recordId: _CwiCoreSupport._recordIdOf(payload),
          operation: operation,
          payload: payload,
          idempotencyKey: idempotencyKey,
        );
        if (!waits) return db.markAsSyncDeadLetter(id, reason);
        await (db.update(db.syncOutbox)..where((o) => o.id.equals(id)))
            .write(SyncOutboxCompanion(lastError: Value(reason)));
      });
      if (waits) return;
      OfflineSyncWorker.instance.lastDeadLetterEvent.value = DeadLetterEvent(
        table: tableName,
        operation: operation,
        reason: reason,
        timestamp: DateTime.now(),
      );
    } catch (failure, stack) {
      await DiagnosticLogger.logError('SYNC-REJECT',
          'late refusal of $tableName/$operation not kept', failure, stack);
    }
  }

  /// Runs [submit]; [gaveUp] tells [keep] whether its caller went on without it.
  static Future<Object?> watch(
          Future<Object?> Function() submit, bool Function() gaveUp) =>
      runZoned(submit, zoneValues: {_key: gaveUp});
}
