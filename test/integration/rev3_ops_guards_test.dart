// ح12 ور2 على SQLite؛ توأمه على PostgreSQL في test/integration_pg.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/rev3_ops_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  defineRev3OpsCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
