import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';

import 'fake_desktop.dart';

void main() {
  late FakeDesktop desktop;
  late MemorySecretStore secrets;

  Future<PosSession> signedIn() async {
    final session = PosSession(
      secrets,
      clientFactory: (uri, fingerprint, credentials) => DeviceLanClient(
        transport: desktop,
        headers: const ApiHeaderBuilder(appVersion: 'test'),
        kind: PosSession.kind,
        credentials: credentials,
      ),
      holdsStoreFactory: (_) async => PosHoldsStore.memory(),
    );
    await session.pair(
      PairingPayload(
        version: 2,
        kind: PairingKind.pos,
        url: Uri.parse('https://192.168.1.10:8443'),
        code: 'ABCD2345',
        fingerprint: 'ab12cd34' * 8,
        expiresAt: DateTime.now().add(const Duration(minutes: 10)),
        branchId: 3,
      ),
    );
    await session.login('cashier', 'pw');
    return session;
  }

  setUp(() {
    desktop = FakeDesktop();
    secrets = MemorySecretStore();
  });

  test('tables are offered only while signed in', () async {
    final session = await signedIn();
    expect(await session.tablesApi!.hostSupportsTables(), isTrue);
    desktop.hostHasTables = false;
    expect(await session.tablesApi!.hostSupportsTables(), isFalse);
    await session.signOut();
    expect(session.tablesApi, isNull);
  });

  test('a cut network stores nothing and the retry keeps the key', () async {
    final session = await signedIn();
    final api = session.tablesApi!;
    final order = (await api.live()).orders.single;
    final stored = {
      for (final key in ['pos.sessionToken', 'pos.username', 'pos.branchId'])
        key: await secrets.read(key),
    };
    final command = M1TableCommands.cart(
      order.gid,
      base: order.quantities,
      lines: const [
        M1TableCartLine(productId: 11, productName: 'Tea', quantity: 2),
      ],
    );
    desktop.tableFailures.add(ApiError.network('cut'));
    Object? failure;
    try {
      await api.send(command);
    } on M1PosApiError catch (e) {
      failure = e;
      await session.handleCallFailure(e);
    }
    expect(posErrorCode(failure!), 'network');
    expect(session.loggedIn, isTrue, reason: 'offline never signs out');
    expect(desktop.tableKeys, hasLength(1), reason: 'nothing is queued');
    for (final entry in stored.entries) {
      expect(await secrets.read(entry.key), entry.value);
    }

    final result = await api.send(command);
    expect(result.allPrinted, isFalse);
    expect(desktop.tableKeys, [command.idempotencyKey, command.idempotencyKey]);
  });
}
