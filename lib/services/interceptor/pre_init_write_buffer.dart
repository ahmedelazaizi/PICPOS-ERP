// Writes attempted before `ClientWriteInterceptor.initialize(db)` ran used to be
// DROPPED with only a log line ("WRITE LOST — _db null"): at client startup the
// failed-autopost retry posted sale journals before the interceptor had its
// database. They are now held here and replayed into the outbox the moment the
// database arrives, so a write can never be lost silently.
import 'package:flutter/foundation.dart';

import '../../core/logging/diagnostic_logger.dart';
import '../../data/database/database.dart';

class PreInitWriteBuffer {
  PreInitWriteBuffer._();

  static const int maxItems = 1000;
  static final List<PendingWrite> _items = [];

  static int get length => _items.length;
  static List<PendingWrite> get items => List.unmodifiable(_items);

  /// Holds a write for later. Beyond [maxItems] it THROWS (never silent).
  static void add(PendingWrite w) {
    if (_items.length >= maxItems) {
      throw StateError('PreInitWriteBuffer full ($maxItems): '
          'ClientWriteInterceptor.initialize(db) was never called');
    }
    _items.add(w);
    debugPrint('[ClientInterceptor] write ${w.tableName}/${w.operation} held '
        'until initialize(db) (${_items.length} pending)');
    DiagnosticLogger.log('CLIENT-WRITE',
        'held ${w.tableName}/${w.operation} until initialize(db) '
        '(${_items.length} pending)');
  }

  /// Replays every held write into the outbox. Returns how many were queued.
  static Future<int> flush(AppDatabase db) async {
    final batch = List<PendingWrite>.of(_items);
    _items.clear();
    var queued = 0;
    for (final w in batch) {
      try {
        await db.addToSyncOutbox(
          tableName: w.tableName,
          recordId: w.recordId,
          operation: w.operation,
          payload: w.payload,
          idempotencyKey: w.idempotencyKey,
        );
        queued++;
      } catch (e) {
        _items.add(w); // keep it: retried on the next flush, never dropped
        DiagnosticLogger.log('CLIENT-WRITE',
            'flush of ${w.tableName}/${w.operation} failed: $e');
      }
    }
    if (batch.isNotEmpty) {
      DiagnosticLogger.log('CLIENT-WRITE',
          'replayed $queued/${batch.length} held write(s) into the outbox');
    }
    return queued;
  }

  @visibleForTesting
  static void clearForTest() => _items.clear();
}

class PendingWrite {
  const PendingWrite({
    required this.tableName,
    required this.operation,
    required this.recordId,
    required this.payload,
    required this.idempotencyKey,
  });
  final String tableName;
  final String operation;
  final String recordId;
  final Map<String, dynamic> payload;
  final String idempotencyKey;
}
