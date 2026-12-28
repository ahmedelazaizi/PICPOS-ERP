// MTOOL: only a system administrator enters the tool.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/maintenance/maintenance_access.dart';

void main() {
  late AppDatabase db;
  late MaintenanceAccess access;

  setUp(() async {
    db = AppDatabase.forTesting();
    access = MaintenanceAccess(db);
    for (final (name, role) in [('boss', 'مدير النظام'), ('till', 'كاشير')]) {
      final roleId = (await (db.select(db.roles)
                ..where((r) => r.name.equals(role)))
              .getSingle())
          .id;
      await db.createUser(
          username: name,
          password: 'pass-$name',
          displayName: 'user $name',
          roleId: roleId);
    }
  });
  tearDown(() => db.close());

  test('the system administrator gets the operations under their own name',
      () async {
    final (service, refusal) = await access.signIn(' boss ', 'pass-boss');
    expect(refusal, isNull);
    expect(service!.userName, 'user boss');
    expect(service.userId, isNotNull);
  });

  test('another role is refused even with the right password', () async {
    final (service, refusal) = await access.signIn('till', 'pass-till');
    expect(service, isNull);
    expect(refusal, contains('مدير النظام'));
  });

  test('a wrong password is refused, and slower each time', () async {
    final watch = Stopwatch()..start();
    expect((await access.signIn('boss', 'wrong')).$1, isNull);
    expect((await access.signIn('boss', 'wrong')).$1, isNull);
    expect(watch.elapsed, greaterThanOrEqualTo(const Duration(seconds: 3)));
  });
}
