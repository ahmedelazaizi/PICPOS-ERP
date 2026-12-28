// «ت0» على SQLite — الحالاتُ في `test/helpers/reports_t0_cases.dart`.
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/reports_t0_cases.dart';

void main() {
  late AppDatabase db;
  reportsT0Cases(
    boot: () async => db = AppDatabase.forTesting(),
    dispose: () => db.close(),
  );
}
