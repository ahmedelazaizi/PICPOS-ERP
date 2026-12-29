// «ت13» على SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/report_dashboard_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  reportDashboardCases(
    boot: () async => db = AppDatabase.forTesting(),
    dispose: () => db.close(),
  );
}
