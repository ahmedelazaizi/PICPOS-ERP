// Round 2 / P6: builds the REAL admin dashboard snapshots (AdminSnapshotBuilder,
// the same code the desktop uses) from the phone QA PostgreSQL data, signed with a
// QA-only Ed25519 seed. Output is consumed by tool/phone_e2e/cloud_host.dart.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/services/admin_snapshots/admin_snapshot_builder.dart';
import '../../test/pg_e2e/pg_world.dart' show extraPg, safePgConfig;

void main() {
  test('build signed admin snapshots from phone QA data', () async {
    if (Platform.environment['PHONE_HOST'] != '1') {
      fail('Opt in with PHONE_HOST=1 and PG_TEST_DSN for picpos_qa_phone');
    }
    expect(safePgConfig().database, 'picpos_qa_phone');
    final dir = Directory(Platform.environment['PICPOS_DATA_DIR'] ?? '');
    expect(dir.absolute.path.startsWith(r'D:\qa\phone-tmp\'), isTrue);
    DiagnosticLogger.enableTestMode();
    final db = extraPg();
    addTearDown(db.close);
    final signer = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => 100 + i));
    final items = await AdminSnapshotBuilder(db, signer).buildAll(DateTime.now().toUtc());
    File('${dir.path}/snapshots.json').writeAsStringSync(jsonEncode({
      'publicKey': await signer.publicKeyBase64(),
      'items': items,
    }));
    // ignore: avoid_print
    print('SNAPSHOTS_READY count=${items.length}');
    expect(items, isNotEmpty);
  },
      timeout: Timeout.none,
      // Harness, not a regression test: runs only with PHONE_HOST=1 (same
      // opt-in as serve_phone_test.dart / resume_pos_test.dart).
      skip: Platform.environment['PHONE_HOST'] != '1' ? 'PHONE_HOST!=1' : false);
}
