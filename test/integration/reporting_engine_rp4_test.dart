// «ت3-ج» على SQLite.
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/reporting_rp4_cases.dart';

void main() {
  late AppDatabase db;
  reportingRp4Cases(
    boot: () async => db = AppDatabase.forTesting(),
    dispose: () => db.close(),
  );
}
