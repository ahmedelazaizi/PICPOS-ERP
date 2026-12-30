// الخزنة الافتراضية على SQLite.
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/safe_default_order_cases.dart';

void main() {
  late AppDatabase db;
  safeDefaultOrderCases(
    boot: () async => db = AppDatabase.forTesting(),
    dispose: () => db.close(),
  );
}
