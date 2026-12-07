// The newest `user_version` this build can open (BKP-002 / MIG-001).
//
// MUST equal `AppDatabase.schemaVersion` —
// `test/integration/backup_restore_drill_real_test.dart` ("kMaxSupportedSchemaVersion
// equals AppDatabase.schemaVersion") and `test/structural/pre_gen_schema_baseline_test.dart`
// fail the moment they diverge, so bumping the schema forces a bump here.
// Kept separate from `database.dart` (file-size ratchet) and dependency-free so
// `PendingRestore` can use it without importing the database library.
const int kMaxSupportedSchemaVersion = 202;
