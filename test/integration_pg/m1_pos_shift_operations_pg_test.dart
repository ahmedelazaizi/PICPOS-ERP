@Tags(['pg'])
library;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fixture;
  late AppDatabase secondConnection;

  setUpAll(() async {
    fixture = await bootPgTestSchema();
    await fixture.db.customSelect('SELECT 1').get();
    await fixture.db.ensureM1PosShiftOperationsSchema();
    secondConnection = openExtraPgConnection();
    await secondConnection.ensureM1PosShiftOperationsSchema();
  });

  tearDownAll(() async {
    await secondConnection.close();
    await fixture.tearDown();
  });

  test('PostgreSQL unique claim serializes simultaneous user/branch opens', () async {
    Future<void> claim(AppDatabase db, String gid) => db.customStatement(
      'INSERT INTO m1_pos_shift_open_claims(actor_user_id, branch_id, shift_global_id, terminal_id, device_id, claimed_at) '
      'VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT(actor_user_id, branch_id) DO NOTHING',
      [
        41,
        7,
        gid,
        'terminal-$gid',
        'device-$gid',
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
    await Future.wait([
      claim(fixture.db, 'pg-shift-a'),
      claim(secondConnection, 'pg-shift-b'),
    ]);
    final rows = await fixture.db
        .customSelect(
          'SELECT shift_global_id FROM m1_pos_shift_open_claims WHERE actor_user_id = ? AND branch_id = ?',
          variables: const [Variable<int>(41), Variable<int>(7)],
        )
        .get();
    expect(rows, hasLength(1));
    expect({
      'pg-shift-a',
      'pg-shift-b',
    }, contains(rows.single.data['shift_global_id']));
  });

  test('operation journal stores request hashes and rejects key reuse by hash', () async {
    await fixture.db.customStatement(
      'INSERT INTO m1_pos_shift_operations(operation_id, operation_type, actor_user_id, branch_id, terminal_id, device_id, shift_global_id, request_hash, phase, outcome, created_at, updated_at) '
      'VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(device_id, actor_user_id, operation_type, operation_id) DO NOTHING',
      [
        'same-key',
        'open',
        51,
        8,
        'terminal',
        'device',
        'gid-1',
        'hash-a',
        'complete',
        'committed',
        1,
        1,
      ],
    );
    await fixture.db.customStatement(
      'INSERT INTO m1_pos_shift_operations(operation_id, operation_type, actor_user_id, branch_id, terminal_id, device_id, shift_global_id, request_hash, phase, outcome, created_at, updated_at) '
      'VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(device_id, actor_user_id, operation_type, operation_id) DO NOTHING',
      [
        'same-key',
        'open',
        51,
        8,
        'terminal',
        'device',
        'gid-2',
        'hash-b',
        'complete',
        'committed',
        2,
        2,
      ],
    );
    final row = await fixture.db
        .customSelect(
          'SELECT request_hash, shift_global_id FROM m1_pos_shift_operations WHERE device_id = ? AND actor_user_id = ? AND operation_type = ? AND operation_id = ?',
          variables: [
            const Variable<String>('device'),
            const Variable<int>(51),
            const Variable<String>('open'),
            const Variable<String>('same-key'),
          ],
        )
        .getSingle();
    expect(row.data['request_hash'], 'hash-a');
    expect(row.data['shift_global_id'], 'gid-1');
  });
}
