import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_closing_remote_result.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/tls_trust.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  for (final reported in [true, false]) {
    test('ALERT-371 desktop client reads host cash warning: $reported', () async {
      SharedPreferences.setMockInitialValues({});
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      unawaited(server.forEach((request) async {
        await utf8.decoder.bind(request).drain<void>();
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'success': true,
          'shiftId': 5,
          if (reported) 'cashNotDeliveredAmount': 22.75,
          if (reported) 'cashNotDeliveredReason': 'missing central safe',
        }));
        await request.response.close();
      }));
      ClientWriteInterceptor.setup();
      NetworkService.instance.debugSetModeForTests(NetworkMode.client);
      NetworkService.instance.setServerAddress('http://127.0.0.1:${server.port}');
      addTearDown(() async {
        NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
        SyncInterceptor.instance = null;
        TlsTrust.resetSharedClientForTest();
        await server.close(force: true);
      });
      final notice = await closeShiftOnHost(1, 22.75, 0);
      if (reported) {
        expect(notice?.cashNotDeliveredAmount, 22.75);
        expect(notice?.cashNotDeliveredReason, 'missing central safe');
      } else {
        expect(notice, isNull);
      }
    });
  }
}
