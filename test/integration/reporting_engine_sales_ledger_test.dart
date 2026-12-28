// «ت2» — مطابقة الأستاذ على SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/reporting_sales_ledger_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  reportingSalesLedgerCases(
    boot: () async => db = AppDatabase.forTesting(),
    dispose: () => db.close(),
  );
}
