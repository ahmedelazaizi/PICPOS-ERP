// م-ح-47 (ب) / ج2-02 على SQLite: فشل القيد المحاسبي يُرجع كل أثر العملية.
import 'package:flutter_test/flutter_test.dart';

import '../pg_e2e/pg_world.dart';
import '../scenarios/atomic_scenarios.dart';

void main() {
  for (final s in kAtomicScenarios) {
    test('ذرية: فشل القيد ⇒ لا أثر — ${s.name}',
        timeout: const Timeout(Duration(minutes: 3)), () async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      await runAtomicScenario(db, s);
    });
  }
}