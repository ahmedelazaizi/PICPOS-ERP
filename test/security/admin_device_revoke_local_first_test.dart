// S3 (admin_security_plan §4.4 mitigation 3): revoking an admin phone untrusts
// its key on THIS desktop before the cloud is asked, so it holds even when the
// cloud is unreachable, refuses, or lies.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/admin_commands/admin_device_keys.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_api.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_controller.dart';
import 'package:picpos_erp/services/secure_storage_service.dart';

class _Accounting implements AccountingService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Secure implements SecureStorageService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late AppDatabase db;
  late CloudLinkController controller;

  setUp(() {
    db = AppDatabase.forTesting();
    controller = CloudLinkController(db, _Accounting(), _Secure());
  });
  tearDown(() => db.close());

  test('the key is untrusted locally even when the cloud call cannot be made', () async {
    final pub = await (await PayloadSigner.fromSeed(List<int>.filled(32, 5))).publicKeyBase64();
    final keys = AdminDeviceKeys(db);
    await keys.confirmManually(
      deviceId: 'd1',
      userGlobalId: 'u1',
      publicKey: pub,
      shownFingerprint: await signingKeyFingerprint(pub),
    );
    expect(await keys.verifiedPublicKey('d1'), pub);

    // The link is not configured → the cloud step throws; the local step
    // already happened.
    await expectLater(controller.revokeAdminDevice('d1'), throwsA(isA<CloudLinkException>()));

    expect(await keys.verifiedPublicKey('d1'), isNull);
    expect((await keys.get('d1'))!.revokedAt, isNotNull);
  });
}
