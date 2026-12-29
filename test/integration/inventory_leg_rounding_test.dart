// قيود المخزون متعددة الأنواع تتوازن مهما كان تقريب الأرجل — SQLite.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../scenarios/inventory_leg_rounding_scenarios.dart';

void main() {
  for (final cost in [10.0004, 10.0006, 10.25]) {
    group('تكلفة $cost', () {
      for (final e in kInventoryLegRoundingChecks.entries) {
        test(e.key, () async {
          final db = AppDatabase.forTesting();
          addTearDown(db.close);
          await e.value(db, cost);
        });
      }
    });
  }
}
