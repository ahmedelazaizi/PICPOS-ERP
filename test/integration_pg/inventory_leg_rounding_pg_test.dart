// قيود المخزون متعددة الأنواع على PostgreSQL مؤقت — نفس سيناريوهات SQLite.
// يُتخطّى بلا PG_TEST_DSN (127.0.0.1:55432/picpos_qa_<suite> فقط).
@Tags(['qa'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../pg_e2e/pg_world.dart';
import '../scenarios/inventory_leg_rounding_scenarios.dart';

void main() {
  final skip = (Platform.environment['PG_TEST_DSN'] ?? '').isEmpty
      ? 'يتطلب PG_TEST_DSN.'
      : false;

  // قاعدةٌ واحدة لكل السيناريوهات (بناءُ المخطط دقائق)؛ كلٌّ في عالمه.
  test('PG: قيود المخزون متعددة الأنواع تتوازن', skip: skip,
      timeout: const Timeout(Duration(minutes: 20)), () async {
    final db = await freshPg();
    final failures = <String>[];
    for (final e in kInventoryLegRoundingChecks.entries) {
      try {
        await e.value(db, 10.0004);
        printOnFailure('PG OK ${e.key}');
      } catch (x) {
        failures.add('${e.key}: $x');
      }
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}
