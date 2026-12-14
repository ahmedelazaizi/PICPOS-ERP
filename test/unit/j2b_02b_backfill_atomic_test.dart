// م-ح-47 (ب) / ج2-02 على SQLite: تعبئة الأرصدة عند الإقلاع بلا رصيد بلا قيد.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../scenarios/backfill_scenarios.dart';

void main() {
  for (final e in kBackfillChecks.entries) {
    test(e.key, () async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      await e.value(db);
    });
  }
}
