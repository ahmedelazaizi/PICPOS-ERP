// «ت2» على SQLite.
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/reporting_sales_cases.dart';

void main() {
  late AppDatabase db;
  reportingSalesCases(
    boot: () async => db = AppDatabase.forTesting(),
    dispose: () => db.close(),
  );
}
