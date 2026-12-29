// مخزونُ الإضافات المرتبطة على SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/addon_stock_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  defineAddOnStockCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
