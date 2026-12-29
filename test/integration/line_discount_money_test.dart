// خصمُ سطر البيع مالٌ واحدٌ عند كلِّ قارئ، على SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/line_discount_money_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  defineLineDiscountMoneyCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
