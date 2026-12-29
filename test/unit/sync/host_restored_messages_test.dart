// ن10: ما يُرفض والمزامنة موقوفة بعد استعادة على الرئيسي يقول السبب نفسه.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/sync/host_epoch_wire.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('أمر طاولة: 425 تُترجم إلى سبب الاستعادة', () {
    final e = TableApiException.fromResponse(kHostDataRestoredStatus,
        jsonEncode({'error': kHostDataRestoredCode, 'code': kHostDataRestoredCode}));
    expect(e.message, contains('استُعيدت نسخة احتياطية'));
    expect(e.message, contains('الطاولات'));
  });

  test('بيع بنقاط ولاء: السبب الاستعادة لا «يحتاج اتصالاً»', () async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (_) async => null);
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await db.setSetting(kKnownHostEpochSettingKey, 'old');
    await db.setSetting(kPendingHostEpochSettingKey, 'new');
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    addTearDown(() =>
        NetworkService.instance.debugSetModeForTests(NetworkMode.standalone));
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(db);
    await expectLater(
        ClientWriteInterceptor.submitSaleOnlineOnly(
            {'globalId': 'loyal', 'items': <Map<String, dynamic>>[]}),
        throwsA(isA<ServerRejectedException>()
            .having((e) => e.message, 'message', contains('استُعيدت نسخة'))
            .having((e) => e.code, 'code', kHostDataRestoredCode)));
  });
}