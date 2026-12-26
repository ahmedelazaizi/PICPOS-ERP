// DUP-1 · `change-password` has its own, longer timeout: the general fast-fail
// timeout must not turn a slow host's answer into «unreachable».
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('an answer slower than requestTimeout is still read', () async {
    SharedPreferences.setMockInitialValues({});
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    host.listen((request) async {
      await Future<void>.delayed(const Duration(seconds: 1));
      request.response
        ..statusCode = 409
        ..write('{"code":"password_rejected"}');
      await request.response.close();
    });
    NetworkService.instance.setServerAddress('127.0.0.1', port: host.port);
    final usual = ServerProxy.requestTimeout;
    ServerProxy.requestTimeout = const Duration(milliseconds: 100);
    addTearDown(() async {
      ServerProxy.requestTimeout = usual;
      await host.close(force: true);
    });

    final result = await ServerProxy.instance.changeOwnPassword(
        username: 'u', currentPassword: 'c', newPassword: 'n');

    expect(result.outcome, PasswordChangeOutcome.rejected);
    expect(result.code, 'password_rejected');
  });
}
