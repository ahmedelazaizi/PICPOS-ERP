// LITE-3f: contract between the desktop's signed `admin.devices` snapshot and
// the real parser in packages/picpos_api_client. The desktop used to put the
// bare string 'lite'/'full' in `edition`, which the package reads as "full"
// (so the admin app never hid blocked categories).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/edition/license_claims.dart' show kEditionFull;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/admin_snapshots/admin_snapshot_builder.dart';
import 'package:picpos_erp/services/api/edition_route_gate.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late PayloadSigner signer;
  final at = DateTime(2026, 2, 10, 12);

  setUp(() async {
    db = AppDatabase.forTesting();
    signer = await PayloadSigner.fromSeed(
      List<int>.generate(32, (index) => index + 1),
    );
  });

  tearDown(() async {
    EffectiveEdition.debugOverride = null;
    await db.close();
  });

  Future<Map<String, Object?>> build() =>
      AdminSnapshotBuilder(db, signer).adminDevices(at);

  test('lite: the package parser reads isLite and the blocked modules', () async {
    EffectiveEdition.debugOverride = kEditionLite;
    final snapshot = await build();
    final payload = snapshot['payload'];
    expect((payload as Map)['edition'], isA<Map>());

    final parsed = AdminDevicesSnapshot.fromPayload(payload);
    expect(parsed.edition.isLite, isTrue);
    expect(parsed.edition.blockedModules, containsAll(['hr', 'accounting']));
    expect(parsed.edition.blockedModules, kLiteBlockedModules);
    expect(parsed.edition.isBlocked(EditionModule.hr), isTrue);
    expect(parsed.commandsV2, isTrue);
  });

  test('full: not lite and nothing blocked', () async {
    EffectiveEdition.debugOverride = kEditionFull;
    final snapshot = await build();
    final parsed = AdminDevicesSnapshot.fromPayload(snapshot['payload']);
    expect(parsed.edition.isLite, isFalse);
    expect(parsed.edition.blockedModules, isEmpty);
  });

  test('the signature still verifies with the map field', () async {
    EffectiveEdition.debugOverride = kEditionLite;
    final snapshot = await build();
    final ok = await verifySnapshot(
      SignedPayload.fromJson(snapshot),
      PayloadVerifier.fromBase64(await signer.publicKeyBase64()),
    );
    expect(ok, isTrue);
  });
}
