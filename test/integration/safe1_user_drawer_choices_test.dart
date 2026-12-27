// SAFE-1: what the voucher screens offer, and the «صناديق المستخدمين» dialog.
import 'package:drift/drift.dart' hide isNull, isNotNull, Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/user_cash_drawer_providers.dart';
import 'package:picpos_erp/presentation/treasury/widgets/user_drawers_dialog.dart';

class _RecordingActions implements UserCashDrawerActions {
  final calls = <String>[];
  String? failWith;

  Future<void> _record(String call) async {
    calls.add(call);
    if (failWith != null) throw CashDrawerException(failWith!);
  }

  @override
  Future<void> create(int userId) => _record('create $userId');

  @override
  Future<void> assign(int userId, int? safeId) =>
      _record('assign $userId $safeId');
}

void main() {
  test('the voucher list: own drawer only for a cashier, first for a manager',
      () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final previous = SyncInterceptor.currentUserId;
    addTearDown(() => SyncInterceptor.currentUserId = previous);
    await db.syncDefaultAccounts();
    final container =
        ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);

    Future<int> user(String name, List<String> codes) async {
      final role = await db.into(db.roles).insert(
          RolesCompanion.insert(name: name, isSystemRole: const Value(false)));
      for (final code in codes) {
        final p = await (db.select(db.permissions)
              ..where((x) => x.code.equals(code))
              ..limit(1))
            .getSingle();
        await db.addPermissionToRole(role, p.id);
      }
      return db.createUser(
          username: name, password: 'pw-$name-1', displayName: name, roleId: role);
    }

    final manager = await user('ch-mgr', [PermissionCodes.treasuryManage]);
    final cashier = await user('ch-cashier', []);
    final plain = await user('ch-plain', []);
    final mine =
        await db.createUserCashDrawer(userId: cashier, actorUserId: manager);
    final his =
        await db.createUserCashDrawer(userId: manager, actorUserId: manager);

    Future<List<SafeData>> seenBy(int? userId) {
      SyncInterceptor.currentUserId = userId;
      return container
          .read(treasuryRepositoryProvider)
          .watchSafesForBranches(null)
          .first;
    }

    final everything = (await seenBy(plain)).map((s) => s.id).toList();
    expect((await seenBy(null)).map((s) => s.id), everything);
    expect(everything, containsAll([mine, his]));

    final offered = await seenBy(cashier);
    expect(offered.where((s) => s.safeType == 'cash').map((s) => s.id), [mine]);
    expect(offered.any((s) => s.safeType == 'bank'), isTrue);

    final all = await seenBy(manager);
    expect(all.first.id, his);
    expect(all.map((s) => s.id).toSet(), everything.toSet());
  });

  testWidgets('the dialog creates, assigns, unassigns and shows a refusal',
      (tester) async {
    final actions = _RecordingActions();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userDrawersProvider.overrideWith((ref) async => [
              (userId: 1, userName: 'A', safeId: 9, safeName: 'drawer A', balance: 12.5),
              (userId: 2, userName: 'B', safeId: null, safeName: null, balance: 0.0),
            ]),
        assignableDrawersProvider.overrideWith((ref) async => []),
        allSafesProvider.overrideWith((ref) => Stream.value(const [])),
        userCashDrawerActionsProvider.overrideWithValue(actions),
      ],
      child: const MaterialApp(home: Scaffold(body: UserDrawersDialog())),
    ));
    await tester.pumpAndSettle();
    expect(find.text('drawer A'), findsOneWidget);
    expect(find.text('12.500'), findsOneWidget);

    await tester.tap(find.byKey(const Key('user_drawer_create_2')));
    await tester.pumpAndSettle();
    actions.failWith = 'للمستخدم وردية مفتوحة.';
    await tester.tap(find.descendant(
        of: find.byKey(const Key('user_drawer_1')),
        matching: find.byType(TextButton)));
    await tester.pumpAndSettle();
    expect(actions.calls, ['create 2', 'assign 1 null']);
    expect(find.text('للمستخدم وردية مفتوحة.'), findsOneWidget);
  });
}
