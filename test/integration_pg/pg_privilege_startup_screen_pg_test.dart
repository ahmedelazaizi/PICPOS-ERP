// FIX-H (2): a PostgreSQL user without a privilege is not a damaged database.
// The real reconcile on a real 42501, then the screen the start-up shows.
@Tags(['pg'])
@Timeout(Duration(minutes: 8))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/presentation/startup_guard/database_open_failure.dart';
import 'package:picpos_erp/services/deployment/reconcile_result.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../pg_e2e/pg_world.dart' show freshPg, rawPg, safePgConfig;

void main() {
  const role = 'picpos_qa_fixh_limited';
  const pw = 'Limited#Fixh2026';

  testWidgets('42501 shows its own cause, with no button that sets up again',
      (tester) async {
    Object? caught;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      final owner = await freshPg();
      await owner.setSetting('network_mode', 'server');
      final admin = await rawPg();
      final c = safePgConfig();
      Future<void> dropRole() async {
        final there = await admin
            .execute("SELECT 1 FROM pg_roles WHERE rolname = '$role'");
        if (there.isEmpty) return;
        await admin.execute('DROP OWNED BY $role');
        await admin.execute('DROP ROLE $role');
      }

      await dropRole();
      await admin.execute("CREATE ROLE $role LOGIN PASSWORD '$pw'");
      await admin.execute('GRANT USAGE ON SCHEMA public TO $role');
      await admin.execute('GRANT ALL ON ALL TABLES IN SCHEMA public TO $role');
      await admin
          .execute('GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO $role');
      await admin.execute('REVOKE ALL ON settings FROM $role');
      final limited = AppDatabase.withExecutor(
        openPostgresConnection(PostgresConfig(
            host: c.host,
            port: c.port,
            database: c.database,
            username: role,
            password: pw)),
        isPostgres: true,
      );
      try {
        await NetworkService.instance.reconcileWithDb(limited);
      } catch (e) {
        caught = e;
      } finally {
        await limited.close();
        await dropRole();
        await admin.close();
      }
    });

    expect(caught, isNotNull,
        reason: 'returned as a result = shown as a damaged database');
    final screen = databaseOpenFailureApp(caught!, isPostgres: true);
    expect(screen, isNotNull, reason: '$caught');
    expect(screen!.result.kind, ReconcileFatalKind.databasePrivilegeMissing);

    await tester.pumpWidget(screen);
    expect(find.text('تعذّر فتح قاعدة البيانات'), findsOneWidget);
    expect(find.textContaining('42501'), findsWidgets);
    expect(find.textContaining('تالفة'), findsNothing);
    expect(find.textContaining('إعادة اعداد البدء'), findsNothing);
    expect(find.textContaining('إعادة توفير الجهاز'), findsNothing);
  });
}
