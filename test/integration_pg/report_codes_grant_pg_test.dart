// «ت9» على PostgreSQL.
@Tags(['pg'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/report_codes_grant_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  late PgTestFixture fx;
  reportCodesGrantCases(
    boot: () async => (fx = await bootPgTestSchema()).db,
    dispose: () => fx.tearDown(),
  );

  test('التنصيب الجديد: المعالج يزرع الأدوار بعد الإقلاع الأول ومعها الرموز',
      () async {
    final db = fx.db;
    await db.customStatement(
        'DELETE FROM settings WHERE key = ?', [kReportCodesGrantFlag]);
    await db.seedInitialDataPostgresAtomic();
    final accountant =
        (await db.getAllRoles()).firstWhere((r) => r.name == 'محاسب');
    expect({
      for (final p in await db.getPermissionsForRole(accountant.id)) p.code,
    }, containsAll(kReportCodesForViewers));
  });
}
