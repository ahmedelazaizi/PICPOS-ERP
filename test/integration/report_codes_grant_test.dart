// «ت9» على SQLite، ومعه الكتالوج القائم: لا يفقد دورٌ مزروع تقريراً يراه اليوم.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/reports_picpos_screen.dart';

import '../helpers/report_codes_grant_cases.dart';

void main() {
  late AppDatabase db;
  reportCodesGrantCases(
    boot: () async => db = AppDatabase.forTesting(),
    dispose: () => db.close(),
  );

  test('كل دور مزروع له reports_view يفتح في المسجّل كل ما يفتحه اليوم',
      () async {
    final seeded = AppDatabase.forTesting();
    addTearDown(seeded.close);
    Future<Map<String, Set<String>>> codes() async => {
          for (final role in await seeded.getAllRoles())
            role.name: {
              for (final p in await seeded.getPermissionsForRole(role.id))
                p.code,
            },
        };

    await seeded.syncAllPermissions();
    final before = await codes();
    await seeded.customStatement(
        'DELETE FROM settings WHERE key = ?', [kReportCodesGrantFlag]);
    await seeded.grantReportCodesToViewersOnce();
    final after = await codes();
    final viewers = [
      for (final MapEntry(:key, :value) in before.entries)
        if (value.contains(PermissionCodes.reportsView)) key,
    ];
    expect(viewers, containsAll(['محاسب', 'مدير مالي', 'مدير فرع']));

    final entries = [
      for (final c in buildPicposReportCatalog(
          actions: PicposReportActions.inert, eInvoicePlatform: 'jofotara'))
        ...c.mainReports,
    ];
    for (final role in viewers) {
      final access = ReportAccess(can: after[role]!.contains);
      for (final e in entries) {
        final permission = e.permission;
        if (permission != null && !before[role]!.contains(permission)) continue;
        for (final d in ReportRegistry.standard.resolveLegacy(e.id)) {
          expect(access.canOpen(d), isTrue, reason: '$role: ${e.id} -> ${d.id}');
        }
      }
    }
  });
}
