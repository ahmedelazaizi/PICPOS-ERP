import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/admin_snapshots/admin_user_mirror.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_api.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_controller.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_sync_service.dart';
import 'package:picpos_erp/services/secure_storage_service.dart';

class _Accounting implements AccountingService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Secure implements SecureStorageService {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async { values[key] = value; }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('activation is hashed locally and delivered before pairing issuance', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await db.into(db.users).insert(UsersCompanion.insert(
      username: 'activation-user', passwordHash: 'desktop-hash', displayName: 'Activation',
      globalId: const Value('activation-id')));
    const code = 'ABCDEFGHJKLMNPQR';
    await AdminUserMirror(db).setMobilePassword('activation-id', code);
    final settings = await db.getAllSettings();
    final hash = (await db.getSettingValue('mobile_admin_user_activation-id'))!;
    expect(await verifyMobilePassword(code, hash), isTrue);
    expect(settings.map((s) => s.value).whereType<String>().any((s) => s.contains(code)), isFalse);
    await db.saveSettings({CloudLinkKeys.enabled: 'true', CloudLinkKeys.url: 'https://example.test',
      CloudLinkKeys.linkId: 'link', CloudLinkKeys.postingUserId: '1'});
    final secure = _Secure()..values[CloudLinkConfigStore.secretKey] = 'secret';
    final requests = <String>[];
    final controller = CloudLinkController(db, _Accounting(), secure,
      apiFactory: (credentials) => CloudLinkApi(credentials, client: MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path == '/desktop/users') {
          final users = (jsonDecode(request.body) as Map)['users'] as List;
          final user = users.cast<Map>().singleWhere((u) => u['globalId'] == 'activation-id');
          expect(user['mobilePasswordHash'], hash);
        }
        return http.Response(request.url.path == '/desktop/admin-pairing-codes'
          ? jsonEncode({'code': 'ABCDEFGH'}) : '{}', 200,
          headers: {'content-type': 'application/json'});
      })));
    await controller.issueAdminPairingCode('activation-id');
    expect(requests, ['/desktop/link/signing-key', '/desktop/users', '/desktop/admin-pairing-codes']);
  });
}
