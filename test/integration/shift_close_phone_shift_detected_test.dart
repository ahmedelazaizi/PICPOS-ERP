// العيب 376 (الدفعة B): وردية فُتحت من هاتف كاشير تُكشف عند تحميل شاشة الإغلاق
// (requiresShiftRecoveryProvider، تقرؤه الشاشة) لا عند «تأكيد الإغلاق»؛ والوردية
// العادية لا تتأثر. المتحكّم المشترك لم يُعدَّل.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/shift_recovery_provider.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_closing_controller.dart';
import 'package:picpos_erp/presentation/shift_close_picpos/widgets/shift_recovery_notice.dart';

import '../helpers/shift_drawer_fixture.dart';

class _Auth extends AuthNotifier {
  _Auth(this._state);
  final AuthState _state;
  @override
  AuthState build() => _state;
}

const _message =
    'هذه الوردية فُتحت من هاتف كاشير ولا تُغلق من هنا: استخدم الإغلاق بالاسترداد (مدير)';

void main() {
  late AppDatabase db;
  late int roleId;
  late int ownerId;

  setUp(() async {
    db = AppDatabase.forTesting();
    roleId = await db.into(db.roles).insert(
      RolesCompanion.insert(name: 'كاشير هاتف', isSystemRole: const Value(false)),
    );
    ownerId = await db.createUser(
      username: 'phone_owner', password: 'test123', displayName: 'أ', roleId: roleId,
    );
  });
  tearDown(() async => db.close());

  Future<bool> detectedOnLoad(int shiftId) async {
    final user = await (db.select(db.users)..where((u) => u.id.equals(ownerId))).getSingle();
    final role = await (db.select(db.roles)..where((r) => r.id.equals(roleId))).getSingle();
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      authProvider.overrideWith(() => _Auth(AuthState(
          isAuthenticated: true, userWithRole: UserWithRole(user: user, role: role)))),
    ]);
    addTearDown(c.dispose);
    c.listen(posClosingControllerProvider, (_, _) {});
    for (var i = 0; i < 200; i++) {
      if (!c.read(posClosingControllerProvider).isLoading) break;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(c.read(posClosingControllerProvider).resolvedShiftId, shiftId);
    return c.read(requiresShiftRecoveryProvider(shiftId).future);
  }

  Future<void> markOpenedFromPhone(int shiftId) async {
    await db.ensureM1PosShiftOperationsSchema();
    final shift = await (db.select(db.shifts)..where((s) => s.id.equals(shiftId))).getSingle();
    await db.customStatement(
      "INSERT INTO m1_pos_shift_operations(operation_id,operation_type,actor_user_id,branch_id,terminal_id,device_id,shift_global_id,request_hash,phase,outcome,created_at,updated_at) VALUES('op-1','open',?,1,'T04','T04',?,'h','committed','committed',1,1)",
      [ownerId, shift.globalId],
    );
  }

  test('a phone-opened shift is detected on load, before any close attempt', () async {
    await giveTill(db, ownerId);
    final shiftId = await db.openShift(ownerId, 100.0);
    await markOpenedFromPhone(shiftId);
    expect(await detectedOnLoad(shiftId), isTrue);
  });

  test('an ordinary shift is not flagged', () async {
    await giveTill(db, ownerId);
    final shiftId = await db.openShift(ownerId, 100.0);
    expect(await detectedOnLoad(shiftId), isFalse);
  });

  for (final canRecover in [true, false]) {
    testWidgets('the notice shows the message; button only for a manager ($canRecover)', (tester) async {
      var opened = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: ShiftRecoveryNotice(canRecover: canRecover, onOpen: () => opened++)),
      ));
      expect(find.text(_message), findsOneWidget);
      expect(find.byKey(const Key('shift_recovery_open')), canRecover ? findsOneWidget : findsNothing);
      if (canRecover) {
        await tester.tap(find.byKey(const Key('shift_recovery_open')));
        expect(opened, 1);
      }
    });
  }
}
