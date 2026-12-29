// «ت3-أ وت3-ب» على SQLite.
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/reporting_rp3_cases.dart';

void main() {
  late AppDatabase db;
  reportingRp3Cases(
    boot: () async => db = AppDatabase.forTesting(),
    dispose: () => db.close(),
  );
}
