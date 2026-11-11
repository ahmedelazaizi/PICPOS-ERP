import 'dart:async';

/// Each caller receives its own outcome; one failed lookup cannot wedge the
/// tail or prevent later scans from running.
class SerialScanQueue {
  Future<void> _tail = Future<void>.value();

  Future<void> submit(FutureOr<void> Function() scan) {
    final completed = Completer<void>();
    _tail = _tail.then((_) async {
      try {
        await scan();
        completed.complete();
      } catch (error, stack) {
        completed.completeError(error, stack);
      }
    });
    return completed.future;
  }
}
