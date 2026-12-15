// CON-C: a command the desktop cannot finish must leave a trace in the
// diagnostics file, not only in `developer.log` (which reaches no file in a
// release build). Secrets never reach that line.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_api.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_relay_worker.dart';

class _Handler implements AdminCommandHandler {
  _Handler(this.handler);
  final Future<Map<String, Object?>> Function(Map<String, dynamic>) handler;

  @override
  Future<Map<String, Object?>> execute(Map<String, dynamic> command) =>
      handler(command);
}

CloudRelayWorker _worker(AdminCommandHandler executor) => CloudRelayWorker(
  api: CloudLinkApi(
    const CloudLinkCredentials(
      baseUrl: 'https://cloud.example',
      linkId: 'desktop-link',
      secret: 'link-secret-value',
    ),
    client: MockClient((request) async {
      if (request.url.path == '/desktop/relay/next') {
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 'cloud-command-diag',
                'type': 'approve.sales_return_draft',
                'params': {'draftId': '1'},
                'user': {'globalId': 'remote-user'},
              },
            ],
          }),
          200,
        );
      }
      return http.Response('{"results":[]}', 200);
    }),
  ),
  executor: executor,
);

Future<List<String>> _relayLines(Future<void> Function() act) async {
  DiagnosticLogger.enableTestMode();
  await act();
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return DiagnosticLogger.testLog.where((l) => l.contains('[RELAY]')).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an executor error is written to the diagnostics log, masked and cut', () async {
    final entered = Completer<void>();
    final lines = await _relayLines(() async {
      final worker = _worker(
        _Handler((_) async {
          entered.complete();
          throw StateError(
            'upstream failed password=hunter2 owner@example.com '
            '${List.filled(120, 'word').join(' ')}',
          );
        }),
      );
      worker.start();
      await entered.future.timeout(const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      worker.stop();
    });

    expect(lines, hasLength(1));
    final line = lines.single;
    expect(line, contains('relay command execution failed'));
    expect(line, contains('item=cloud-command-diag'));
    expect(line, contains('StateError'));
    expect(line, isNot(contains('hunter2')));
    expect(line, isNot(contains('owner@example.com')));
    expect(line, isNot(contains('link-secret-value')));
    expect(line.split('error=').last.length, lessThanOrEqualTo(200));
  });

  test('a non-final status is written to the diagnostics log', () async {
    final entered = Completer<void>();
    final lines = await _relayLines(() async {
      final worker = _worker(
        _Handler((_) async {
          if (!entered.isCompleted) entered.complete();
          return AdminCommandExecutor.deferredWhileOffline;
        }),
      );
      worker.start();
      await entered.future.timeout(const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      worker.stop();
    });

    expect(lines, isNotEmpty);
    expect(lines.first, contains('non-final status'));
    expect(lines.first, contains('deferred/offline_fallback'));
    expect(lines.first, contains('cloud-command-diag'));
  });
}
