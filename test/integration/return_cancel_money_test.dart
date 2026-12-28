// إلغاء المرتجعات على SQLite: الخزنة والأستاذ والتقارير بالفلس.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/return_cancel_money_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  defineReturnCancelMoneyCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}