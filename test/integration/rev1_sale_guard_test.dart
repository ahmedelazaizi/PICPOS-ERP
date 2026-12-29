// أ1 وأ2 وأ3 وأ11 على SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/rev1_sale_guard_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  defineRev1SaleGuardCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
