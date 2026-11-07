part of 'database.dart';

/// Local exactly-once ledger for cloud approval commands. Raw SQL is used to
/// avoid generated Drift code and keep this schema additive on existing DBs.
extension RemoteCommandsSchema on AppDatabase {
  Future<void> ensureRemoteCommandsSchema() async {
    await customStatement('''CREATE TABLE IF NOT EXISTS remote_commands (
      command_id TEXT PRIMARY KEY,
      type TEXT NOT NULL,
      user_global_id TEXT NOT NULL,
      status TEXT NOT NULL,
      payload_json TEXT NOT NULL,
      result_json TEXT,
      rejection_reason TEXT,
      executed_at BIGINT
    )''');
  }

  Future<Map<String, dynamic>?> remoteCommand(String commandId) async {
    final row = await customSelect(
      'SELECT * FROM remote_commands WHERE command_id = ?',
      variables: [Variable<String>(commandId)],
    ).getSingleOrNull();
    return row?.data;
  }
}
