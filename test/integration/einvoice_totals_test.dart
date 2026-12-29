// الفاتورة الإلكترونية تساوي الفاتورة بالفلس، على SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/einvoice_totals_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  defineEInvoiceTotalsCases(
    open: () async => db = AppDatabase.forTesting(),
    close: () => db.close(),
  );
}
