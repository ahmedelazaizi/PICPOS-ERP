import 'dart:async';
import 'dart:developer' as developer;

import '../../core/logging/diagnostic_logger.dart';
import '../admin_commands/diagnostic_text.dart';
import '../admin_commands/admin_command_executor.dart';
import 'cloud_link_api.dart';

/// Long-polls the cloud relay on the linked primary desktop only.
class CloudRelayWorker {
  CloudRelayWorker({required this.api, required this.executor});
  final CloudLinkApi api;
  final AdminCommandHandler executor;
  bool _running = false;
  bool _stopped = true;
  Timer? _timer;

  void start() {
    if (!_stopped) return;
    _stopped = false;
    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_poll()),
    );
    unawaited(_poll());
  }

  Future<void> _poll() async {
    if (_stopped || _running) return;
    _running = true;
    try {
      final List<Map<String, dynamic>> items;
      try {
        items = await api.nextRelayItems(waitMs: 20000, max: 20);
      } on CloudLinkException catch (error, stackTrace) {
        _logFailure('relay poll failed', error, stackTrace);
        return;
      }

      final results = <Map<String, Object?>>[];
      for (final item in items) {
        final id = '${item['id'] ?? ''}';
        final Map<String, Object?> result;
        try {
          result = await executor.execute(item);
        } on Object catch (error, stackTrace) {
          // `Object`, not `Exception` (review M3): a TypeError / StateError
          // from one malformed item must not drop the results of the others.
          _logFailure(
            'relay command execution failed; leaving for redelivery',
            error,
            stackTrace,
            itemId: id,
          );
          continue;
        }
        if (result['status'] != 'done' && result['status'] != 'rejected') {
          developer.log(
            'relay executor returned non-final status; leaving for redelivery',
            name: 'CloudRelayWorker',
          );
          // `developer.log` reaches no file in a release build; this line
          // does, so a command that is redelivered forever leaves a trace.
          unawaited(
            DiagnosticLogger.log(
              'RELAY',
              'relay executor returned non-final status '
                  '(${result['status']}/${result['reason']}); '
                  'leaving item $id for redelivery',
            ),
          );
          continue;
        }
        results.add({
          'id': id,
          'status': result['status'],
          if (result['result'] != null) 'payload': result['result'],
          if (result['reason'] != null) 'reason': result['reason'],
        });
      }
      if (results.isNotEmpty && !_stopped) {
        try {
          await api.postRelayResults(results);
        } on CloudLinkException catch (error, stackTrace) {
          _logFailure('relay result post failed', error, stackTrace);
        }
      }
    } finally {
      _running = false;
    }
  }

  void _logFailure(
    String message,
    Object error,
    StackTrace stackTrace, {
    String? itemId,
  }) {
    developer.log(
      message,
      name: 'CloudRelayWorker',
      error: error,
      stackTrace: stackTrace,
    );
    // Also to the diagnostics file; the text is masked and cut (no secrets).
    unawaited(
      DiagnosticLogger.log(
        'RELAY',
        '$message${itemId == null ? '' : ' item=$itemId'} '
            'error=${DiagnosticText.of(error)}',
      ),
    );
  }

  void stop() {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
    api.close();
  }
}
