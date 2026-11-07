part of 'database.dart';

/// M1 POS holds are separate from legacy `held_orders`; they are branch- and
/// owner-scoped, soft-archived records and never participate in sync/posting.
extension M1PosHoldsSchema on AppDatabase {
  Future<void> ensureM1PosHoldsSchema() async {
    await customStatement(
      _isPostgres
          ? '''CREATE TABLE IF NOT EXISTS m1_pos_holds (
          id SERIAL PRIMARY KEY, global_id TEXT NOT NULL UNIQUE, branch_id INTEGER NOT NULL,
          owner_user_id INTEGER NOT NULL, payload_json TEXT NOT NULL, status TEXT NOT NULL,
          created_at BIGINT NOT NULL, expires_at BIGINT NOT NULL, version INTEGER NOT NULL DEFAULT 1,
          lock_token TEXT, lock_owner INTEGER, lock_expires_at BIGINT, origin_hold_id INTEGER,
          updated_at BIGINT NOT NULL, cancelled_reason TEXT)'''
          : '''CREATE TABLE IF NOT EXISTS m1_pos_holds (
          id INTEGER PRIMARY KEY AUTOINCREMENT, global_id TEXT NOT NULL UNIQUE, branch_id INTEGER NOT NULL,
          owner_user_id INTEGER NOT NULL, payload_json TEXT NOT NULL, status TEXT NOT NULL,
          created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL, version INTEGER NOT NULL DEFAULT 1,
          lock_token TEXT, lock_owner INTEGER, lock_expires_at INTEGER, origin_hold_id INTEGER,
          updated_at INTEGER NOT NULL, cancelled_reason TEXT)''',
    );
    await customStatement('''CREATE TABLE IF NOT EXISTS m1_pos_hold_events (
      id ${_isPostgres ? 'SERIAL' : 'INTEGER'} PRIMARY KEY, hold_global_id TEXT NOT NULL,
      branch_id INTEGER NOT NULL, actor_user_id INTEGER NOT NULL, event_type TEXT NOT NULL,
      reason TEXT, occurred_at BIGINT NOT NULL)''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_m1_pos_holds_branch_status ON m1_pos_holds(branch_id, status, expires_at)',
    );
  }
}
