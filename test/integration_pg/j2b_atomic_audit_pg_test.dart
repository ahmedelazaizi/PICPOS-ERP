// ج2-ب على PostgreSQL مؤقت: الذرية الموحّدة (ج2-02) + تعبئة الإقلاع + جرد المخزن
// المختار ومعاينة الفروق (ج2-06/07). نفس سيناريوهات SQLite حرفياً.
// يُتخطّى بلا PG_TEST_DSN (127.0.0.1:55432/picpos_qa_<suite> فقط).
@Tags(['qa'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../pg_e2e/pg_world.dart';
import '../scenarios/atomic_scenarios.dart';
import '../scenarios/backfill_scenarios.dart';
import '../scenarios/stock_audit_warehouse_scenarios.dart';

void main() {
  final skip = (Platform.environment['PG_TEST_DSN'] ?? '').isEmpty
      ? 'يتطلب PG_TEST_DSN.'
      : false;
  const to = Timeout(Duration(minutes: 8));

  group('PG ج2-02: فشل القيد ⇒ لا أثر', () {
    for (final s in kAtomicScenarios) {
      test(s.name, skip: skip, timeout: to, () async {
        await runAtomicScenario(await freshPg(), s);
      });
    }
  });

  group('PG ج2-02: تعبئة الإقلاع', () {
    for (final e in kBackfillChecks.entries) {
      test(e.key, skip: skip, timeout: to, () async {
        await e.value(await freshPg());
      });
    }
  });

  group('PG ج2-06/07: الجرد على المخزن المختار', () {
    for (final e in kStockAuditChecks.entries) {
      test(e.key, skip: skip, timeout: to, () async {
        await e.value(await freshPg());
      });
    }
  });
}
