// ب1: مزامنة مخطط 203 والرئيسي على PostgreSQL والفرع على SQLite. الحالات في
// `_support/schema_v203_sync_cases.dart`.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../pg_e2e/pg_world.dart' show AppDatabase, extraPg, rawPg;
import '_support/schema_v203_sync_cases.dart';

/// قاعدة نظيفة يغلقها الرئيسي نفسه.
Future<AppDatabase> _freshMain() async {
  final admin = await rawPg();
  try {
    await admin.execute('DROP SCHEMA public CASCADE');
    await admin.execute('CREATE SCHEMA public');
  } finally {
    await admin.close();
  }
  final db = extraPg();
  await db.customSelect('SELECT 1').get();
  return db;
}

void main() => schemaV203SyncCases(mainDb: _freshMain);