part of 'database.dart';

/// Durable M1 cashier shift command journal and open-shift claims.
/// Raw SQL keeps SQLite and PostgreSQL schema evolution aligned with the
/// existing M1 POS schema extensions.
extension M1PosShiftOperationsSchema on AppDatabase {
  Future<void> ensureM1PosShiftOperationsSchema() async {
    await customStatement('''
      CREATE TABLE IF NOT EXISTS m1_pos_shift_operations (
        operation_id TEXT NOT NULL,
        operation_type TEXT NOT NULL,
        actor_user_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        terminal_id TEXT NOT NULL,
        device_id TEXT NOT NULL,
        shift_global_id TEXT NOT NULL,
        request_hash TEXT NOT NULL,
        execution_token TEXT,
        phase TEXT NOT NULL,
        outcome TEXT NOT NULL,
        response_json TEXT,
        created_at BIGINT NOT NULL,
        updated_at BIGINT NOT NULL,
        completed_at BIGINT,
        PRIMARY KEY (device_id, actor_user_id, operation_type, operation_id)
      )
    ''');
    await customStatement('''
      CREATE TABLE IF NOT EXISTS m1_pos_shift_open_claims (
        actor_user_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        shift_global_id TEXT NOT NULL UNIQUE,
        terminal_id TEXT NOT NULL,
        device_id TEXT NOT NULL,
        closing_operation_id TEXT,
        claimed_at BIGINT NOT NULL,
        PRIMARY KEY (actor_user_id, branch_id)
      )
    ''');
    if (_isPostgres) {
      await customStatement(
        'ALTER TABLE m1_pos_shift_operations ADD COLUMN IF NOT EXISTS execution_token TEXT',
      );
      await customStatement(
        'ALTER TABLE m1_pos_shift_open_claims ADD COLUMN IF NOT EXISTS closing_operation_id TEXT',
      );
    } else {
      final operationColumns = await customSelect(
        'PRAGMA table_info(m1_pos_shift_operations)',
      ).get();
      if (!operationColumns.any(
        (row) => row.data['name'] == 'execution_token',
      )) {
        await customStatement(
          'ALTER TABLE m1_pos_shift_operations ADD COLUMN execution_token TEXT',
        );
      }
      final columns = await customSelect(
        'PRAGMA table_info(m1_pos_shift_open_claims)',
      ).get();
      if (!columns.any((row) => row.data['name'] == 'closing_operation_id')) {
        await customStatement(
          'ALTER TABLE m1_pos_shift_open_claims ADD COLUMN closing_operation_id TEXT',
        );
      }
    }
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_m1_pos_shift_operations_subject '
      'ON m1_pos_shift_operations(shift_global_id, updated_at)',
    );
  }
}
