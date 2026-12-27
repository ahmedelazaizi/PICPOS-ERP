// DEFECT-086 — ملكيّة الوردية عند الإغلاق من سطح المكتب: الكاشير يغلق ورديّته
// هو، ولا يصل كاشيرٌ بلا `pos_shift_force_close` إلى وردية غيره.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_closing_controller.dart';

import '../helpers/shift_drawer_fixture.dart';

class _Auth extends AuthNotifier {
  _Auth(this._state);
  final AuthState _state;

  @override
  AuthState build() => _state;
}

void main() {
  late AppDatabase db;
  late int roleId;
  late int ownerId;
  late int otherId;

  setUp(() async {
    db = AppDatabase.forTesting();
    roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'كاشير ملكية', isSystemRole: const Value(false)),
        );
    ownerId = await db.createUser(
        username: 'own_a', password: 'test123', displayName: 'أ', roleId: roleId);
    otherId = await db.createUser(
        username: 'own_b', password: 'other-Pass-7', displayName: 'ب', roleId: roleId);
  });

  tearDown(() async => db.close());

  Future<ProviderContainer> asUser(int userId) async {
    final user = await (db.select(db.users)..where((u) => u.id.equals(userId))).getSingle();
    final role = await (db.select(db.roles)..where((r) => r.id.equals(roleId))).getSingle();
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      authProvider.overrideWith(() => _Auth(AuthState(
          isAuthenticated: true, userWithRole: UserWithRole(user: user, role: role)))),
    ]);
    c.listen(posClosingControllerProvider, (_, _) {});
    for (var i = 0; i < 200; i++) {
      if (!c.read(posClosingControllerProvider).isLoading) break;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    return c;
  }

  test('الكاشير يغلق ورديّته هو', () async {
    await giveTill(db, ownerId);
    final shiftId = await db.openShift(ownerId, 100.0);
    final c = await asUser(ownerId);
    addTearDown(c.dispose);
    expect(c.read(posClosingControllerProvider).resolvedShiftId, shiftId);
    final ctl = c.read(posClosingControllerProvider.notifier);
    ctl.updateActualCash(100);
    expect(await ctl.handleClosing(printReport: false, password: 'admin'), isTrue);
    final row = await (db.select(db.shifts)..where((s) => s.id.equals(shiftId))).getSingle();
    expect(row.status, 'closed');
  });

  test('كاشير بلا الصلاحية لا يصل إلى وردية غيره ولا يغلقها', () async {
    await giveTill(db, ownerId);
    final shiftId = await db.openShift(ownerId, 100.0);
    final c = await asUser(otherId);
    addTearDown(c.dispose);
    expect(c.read(posClosingControllerProvider).resolvedShiftId, isNull);
    final ctl = c.read(posClosingControllerProvider.notifier);
    ctl.updateActualCash(100);
    await expectLater(ctl.handleClosing(printReport: false, password: 'admin'), throwsException);
    final row = await (db.select(db.shifts)..where((s) => s.id.equals(shiftId))).getSingle();
    expect(row.status, 'open');
  });
}
