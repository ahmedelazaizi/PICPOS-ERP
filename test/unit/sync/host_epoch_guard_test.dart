// خ-1: ما توقفه هوية البيانات القديمة: الكتابة وسحب الدلتا وحدهما. الدخول يقرأ
// المستخدمين وفروعهم من الرئيسي، فإيقاف كل قراءة كان يمنع مستخدماً لم يصل هذا
// الجهاز بعد من الدخول حتى يراجع المدير.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/sync/host_data_epoch.dart';
import 'package:picpos_erp/services/sync/host_epoch_follow.dart';
import 'package:picpos_erp/services/sync/host_epoch_wire.dart';
import 'package:shelf/shelf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() async {
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
    HostDataEpoch.configure(db);
  });
  tearDown(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    await db.close();
  });

  Future<int> answer(String method, String path, String epoch) async =>
      (await HostDataEpoch.guard(
              Request(method, Uri.parse('http://main$path'),
                  headers: {kHostEpochHeader: epoch}),
              (_) => Response.ok('')))
          .statusCode;

  test('هوية قديمة: لا كتابة ولا سحب، والدخول وقراءاته تعمل', () async {
    for (final (method, path) in [
      ('POST', '/api/sales'),
      ('PUT', '/api/products/1'),
      ('DELETE', '/api/sales/1'),
      ('GET', '/api/sync/pull?table=products'),
    ]) {
      expect(await answer(method, path, 'old'), kHostDataRestoredStatus,
          reason: '$method $path');
    }
    for (final (method, path) in [
      ('GET', '/api/users'),
      ('GET', '/api/user-branch-access'),
      ('GET', '/api/settings'),
      ('POST', '/api/auth/session'),
      ('POST', '/api/sync/heartbeat'),
      ('POST', kHostEpochReviewPath),
    ]) {
      expect(await answer(method, path, 'old'), 200, reason: '$method $path');
    }
    final now = (await HostDataEpoch.current(db)).id;
    expect(await answer('POST', '/api/sales', now), 200);
  });

  test('جهاز يُربط من جديد لا يرسل هوية رئيسيه السابق', () async {
    await db.setSetting(kKnownHostEpochSettingKey, 'former-main');
    final follow = HostEpochFollow.instance..attach(db);
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    expect(await follow.halted(), isFalse); // يقرأ الحالة
    expect(follow.header, 'former-main');
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    expect(follow.header, isNull);
  });
}
