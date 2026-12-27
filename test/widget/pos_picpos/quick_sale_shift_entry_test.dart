import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart' as dbm;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/cashier_open_shift_provider.dart';
import 'package:picpos_erp/presentation/pos_picpos/screens/picpos_pos_screen.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/quick_sale_shift_notice.dart';
import 'package:picpos_erp/services/shift_dialog_session_guard.dart';

import '../../helpers/shift_drawer_fixture.dart';
import '../../scenarios/scenario_world.dart';

class _CashierAuth extends AuthNotifier {
  _CashierAuth(this.userId, {this.admin = false});
  final int userId;
  final bool admin;
  @override
  AuthState build() => AuthState(isAuthenticated: true, userWithRole: dbm.UserWithRole(
    user: dbm.User(id: userId, username: 'cashier', passwordHash: '', passwordSalt: '',
      displayName: 'كاشير', defaultScreen: '0', isLocked: false, isActive: true,
      discountLimitIsPercent: true, forcePasswordChange: false,
      createdAt: DateTime(2026), rowVersion: 1),
    role: admin ? dbm.Role(id: 1, name: 'admin', isSystemRole: true,
      createdAt: DateTime(2026), rowVersion: 1) : null,
  ));
}

void main() {
  testWidgets('359: admin and cashier with open shift see no warning', (tester) async {
    for (final admin in [true, false]) {
      await tester.pumpWidget(ProviderScope(
        key: ValueKey(admin),
        overrides: [
          authProvider.overrideWith(() => _CashierAuth(1, admin: admin)),
          cashierHasOpenShiftProvider.overrideWith((ref) => Stream.value(!admin)),
        ],
        child: const MaterialApp(home: Scaffold(body: QuickSaleShiftNotice())),
      ));
      await tester.pump();
      expect(find.text('افتح الوردية أولاً قبل البيع'), findsNothing);
    }
  });

  testWidgets('359: cashier entering without shift gets a direct opening action', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ScenarioWorld world;
    await tester.runAsync(() async {
      world = await ScenarioWorld.create(openShift: false);
      await giveTill(world.db, world.userId);
    });
    shiftDialogPromptedUserIds.add(world.userId);
    addTearDown(() => shiftDialogPromptedUserIds.remove(world.userId));
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(world.db),
      authProvider.overrideWith(() => _CashierAuth(world.userId)),
      currentUserPermissionsProvider.overrideWith((ref) async => const ['system_admin']),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container,
      child: const MaterialApp(home: PicPosPosScreen())));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('افتح الوردية أولاً قبل البيع'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(QuickSaleShiftNotice),
      matching: find.text('فتح الوردية')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('افتتاح وردية جديدة'), findsOneWidget);
    await tester.tap(find.text('بدء الوردية'));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('افتح الوردية أولاً قبل البيع'), findsNothing);
    expect(await tester.runAsync(() => world.db.getCurrentOpenShift(world.userId)), isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
