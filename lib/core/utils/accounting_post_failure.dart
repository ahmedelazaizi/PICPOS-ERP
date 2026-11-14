// ═══════════════════════════════════════════════════════════════════════════
// Accounting post failure + post-commit queue (R5 / DEFECT-019)
// ═══════════════════════════════════════════════════════════════════════════
//
// A document (sale, return, shift close …) and its journal entry are ONE unit:
// the entry is written inside the document's transaction and a failure
// PROPAGATES so everything rolls back (nested `transaction()` is a SAVEPOINT on
// the same connection — see test/qa_e2e/tx_semantics_test.dart; it is neither a
// deadlock nor SQLite 517, which only appears between TWO connections).
// [AccountingPostFailedException] is the single, recognisable failure that the
// POS orchestrator, the API handler and the UI map to a clear message.

import 'dart:async';

/// Stable machine code returned by the API / matched by the UI.
const String kAccountingPostFailedCode = 'accounting_post_failed';

class AccountingPostFailedException implements Exception {
  /// What was being posted: `sale`, `sales_return`, `shift_close` …
  final String documentKind;

  /// The underlying error (kept for logs; its text is appended to [message]).
  final Object cause;

  AccountingPostFailedException(this.documentKind, this.cause);

  /// Cashier-facing text. Nothing was saved.
  String get message =>
      'تعذّر ترحيل القيد المحاسبي — لم يُحفظ المستند ولم يتغيّر المخزون '
      'أو الخزنة. ($kAccountingPostFailedCode: $cause)';

  @override
  String toString() => message;
}

/// Runs [body] (a journal posting). Any failure is rethrown as
/// [AccountingPostFailedException] with the original stack trace; an already
/// wrapped failure passes through unchanged.
Future<T> guardAccountingPost<T>(
  String documentKind,
  Future<T> Function() body,
) async {
  try {
    return await body();
  } on AccountingPostFailedException {
    rethrow;
  } catch (e, st) {
    Error.throwWithStackTrace(AccountingPostFailedException(documentKind, e), st);
  }
}

/// True when [error] (or its text) is an accounting post failure.
bool isAccountingPostFailure(Object error) =>
    error is AccountingPostFailedException ||
    error.toString().contains(kAccountingPostFailedCode);

// ── post-commit queue ───────────────────────────────────────────────────────

final Object _postCommitKey = Object();

/// Work that must run only AFTER the OUTERMOST transaction commits (network
/// pushes: holding the write lock during HTTP freezes every writer, and a
/// rolled-back document must never be pushed). Collected through a [Zone]
/// value so nested DAO calls enqueue without knowing about their caller.
class PostCommitQueue {
  final List<Future<void> Function()> _jobs = [];

  /// Enqueues [job] on the active queue and returns true; returns false when no
  /// queue is active (the caller then runs it immediately, as before).
  static bool tryEnqueue(Future<void> Function() job) {
    final q = Zone.current[_postCommitKey];
    if (q is PostCommitQueue) {
      q._jobs.add(job);
      return true;
    }
    return false;
  }

  /// Runs [transactional] with a fresh queue; the queued jobs run after it
  /// returns (i.e. after COMMIT). Jobs are logged-and-isolated: one failing job
  /// never fails the already-committed document nor skips the others. If
  /// [transactional] throws, the queued jobs are DISCARDED.
  static Future<T> run<T>(
    Future<T> Function() transactional, {
    void Function(Object error, StackTrace st)? onJobError,
  }) async {
    // A queue is already active: join it (the outer owner flushes).
    if (Zone.current[_postCommitKey] is PostCommitQueue) {
      return transactional();
    }
    final queue = PostCommitQueue();
    final result = await runZoned(
      transactional,
      zoneValues: {_postCommitKey: queue},
    );
    for (final job in queue._jobs) {
      try {
        await job();
      } catch (e, st) {
        onJobError?.call(e, st);
      }
    }
    return result;
  }
}
