// م-ح-49 / ج2-06 + ج2-07 على SQLite: الجرد على المخزن المختار + معاينة الفروق.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../scenarios/stock_audit_warehouse_scenarios.dart';

void main() {
  for (final e in kStockAuditChecks.entries) {
    test(e.key, () async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      await e.value(db);
    });
  }
}
