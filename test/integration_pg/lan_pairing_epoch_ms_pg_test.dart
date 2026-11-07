// PostgreSQL regression coverage for LAN epoch-millisecond columns.
// Run through `dart run scripts/run_pg_tests.dart`.
@Tags(['pg'])
library;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '_support/pg_fixture.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    final fx = await bootPgTestSchema();
    addTearDown(fx.tearDown);
    db = fx.db;
    await db.select(db.accounts).get();
  });

  test(
    'LAN millisecond columns are bigint and legacy int4 columns upgrade',
    () async {
      await db.customStatement(
        'ALTER TABLE lan_paired_devices ALTER COLUMN paired_at TYPE INTEGER',
      );
      await db.customStatement(
        'ALTER TABLE lan_paired_devices ALTER COLUMN last_seen_at TYPE INTEGER',
      );
      await db.customStatement(
        'ALTER TABLE lan_branch_terminal_codes ALTER COLUMN assigned_at TYPE INTEGER',
      );

      await db.ensureLanPairingSchema();
      await db.ensureLanPairingSchema();

      final types = await db.customSelect('''
      SELECT table_name, column_name, data_type FROM information_schema.columns
      WHERE table_schema = current_schema()
        AND ((table_name = 'lan_paired_devices' AND column_name IN ('paired_at', 'last_seen_at'))
          OR (table_name = 'lan_branch_terminal_codes' AND column_name = 'assigned_at'))
    ''').get();
      expect(types, hasLength(3));
      expect(types.map((row) => row.data['data_type']), everyElement('bigint'));

      const epochMs = 1794002698308;
      await db.customStatement(
        'INSERT INTO lan_branch_terminal_codes '
        '(branch_id, terminal_code, device_id, assigned_at) VALUES (?, ?, ?, ?)',
        [1, 'T01', 'pg-regression-device', epochMs],
      );
      final saved = await db
          .customSelect(
            'SELECT assigned_at FROM lan_branch_terminal_codes WHERE device_id = ?',
            variables: [const Variable<String>('pg-regression-device')],
          )
          .getSingle();
      expect(int.parse(saved.data['assigned_at'].toString()), epochMs);
    },
  );
}
