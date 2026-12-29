// ب1: مزامنة مخطط 203 والتوافق مع جهاز أقدم أو رئيسي أقدم، على SQLite. التوأم على
// PostgreSQL: `test/integration_pg/pg_schema_v203_sync_pg_test.dart`.
import '../integration_pg/_support/schema_v203_sync_cases.dart';

void main() => schemaV203SyncCases(mainDb: () async => null);