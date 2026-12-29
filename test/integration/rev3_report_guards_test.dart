// ح11 على SQLite؛ توأمه على PostgreSQL في test/integration_pg.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/rev3_report_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  defineRev3ReportCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
