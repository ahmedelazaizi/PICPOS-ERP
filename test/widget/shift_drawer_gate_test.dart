// LOCK-1: what a cashier without a drawer sees, the manager's way out on the
// spot, and the manager's notice after an upgrade.
import 'package:drift/drift.dart' hide isNull, isNotNull, Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/manager_approval_provider.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/shared_widgets/shift_drawer_gate.dart';
import 'package:picpos_erp/presentation/treasury/widgets/missing_drawers_notice.dart';
import 'package:picpos_erp/services/approval/manager_approval_flow.dart';
import 'package:picpos_erp/services/login_rate_limiter.dart';
import 'package:picpos_erp/services/manager_approval_cache.dart';
import 'package:picpos_erp/services/manager_approval_ledger.dart';

import '../integration_pg/_support/lock1_shift_drawer_cases.dart'
    show lock1Message;

class _SignedIn extends AuthNotifier {
  _SignedIn(this.user);
  final UserWithRole user;
  @override
  AuthState build() => AuthState(isAuthenticated: true, userWithRole: user);
}

class _NoWire implements ApprovalWirePort {
  @override
  Future<ApprovalWireResult> grant(Map<String, dynamic> body) =>
      throw StateError('a standalone device never asks another');
}

class _ManagerPassword implements LocalApproverPort {
  _ManagerPassword(this.managerId);
  final int managerId;
  @override
  Future<LocalApprover?> authenticate(String input) async => input == 'boss'
      ? LocalApprover(
          id: managerId,
          name: 'boss',
          permissions: const [PermissionCodes.treasuryManage])
      : null;
}

void main() {
  late AppDatabase db;
  late int manager, cashier, clerk;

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

  Future<void> prepare(WidgetTester tester) => tester.runAsync(() async {
        db = AppDatabase.forTesting();
        await db.syncDefaultAccounts();
        await db.ensureCentralSafe();
        await db.linkUnlinkedSafesToSubAccounts();
        manager = await user('g-mgr',
            [PermissionCodes.posShiftOpen, PermissionCodes.treasuryManage]);
        cashier = await user('g-cashier', [PermissionCodes.posShiftOpen]);
        clerk = await user('g-clerk', const []);
        ManagerApprovalCache.instance.clear();
        ManagerApprovalLedger.instance.clear();
        LoginRateLimiter.reset();
      });

  /// Lets the database answer, then draws.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pumpAs(WidgetTester tester, int userId,
      Future<void> Function(BuildContext, WidgetRef) onGo) async {
    late UserWithRole session;
    await tester.runAsync(() async {
      session = (await db.getAllUsersWithRoles())
          .firstWhere((u) => u.user.id == userId);
    });
    await tester.binding.setSurfaceSize(const Size(1000, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        databaseProvider.overrideWithValue(db),
        authProvider.overrideWith(() => _SignedIn(session)),
        managerApprovalFlowProvider.overrideWithValue(ManagerApprovalFlow(
          wire: _NoWire(),
          local: _ManagerPassword(manager),
          requesterId: () => userId,
          isClientMode: () => false,
          isMirror: () => false,
        )),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => onGo(context, ref),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await settle(tester);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    await tester.runAsync(() => db.close());
  }

  testWidgets('the cashier reads why, and closing opens nothing',
      (tester) async {
    await prepare(tester);
    bool? answer;
    await pumpAs(tester, cashier, (context, ref) async {
      answer = await ensureShiftDrawer(context, ref, cashier);
    });
    expect(find.text(lock1Message), findsOneWidget);
    await tester.tap(find.text('إغلاق'));
    await settle(tester);
    expect(answer, isFalse);
    await finish(tester);
  });

  testWidgets('the manager creates the drawer there and the shift goes on',
      (tester) async {
    await prepare(tester);
    bool? answer;
    await pumpAs(tester, cashier, (context, ref) async {
      answer = await ensureShiftDrawer(context, ref, cashier);
    });
    await tester.tap(find.text('إنشاء الصندوق الآن بموافقة المدير'));
    await settle(tester);
    await tester.enterText(
        find.byKey(const ValueKey('managerApprovalPassword')), 'boss');
    await tester.tap(find.text('تأكيد'));
    await settle(tester);

    expect(answer, isTrue);
    await tester.runAsync(() async {
      expect(await db.userCashDrawer(cashier), isNotNull);
      await db.openShift(cashier, 0);
      expect(await db.getCurrentOpenShift(cashier), isNotNull);
    });
    expect(
        ManagerApprovalLedger.instance.approverFor(
            PermissionCodes.treasuryManage,
            requesterId: cashier),
        isNull,
        reason: 'the approval was for this drawer only');
    await finish(tester);
  });

  testWidgets('at sign-in a clerk who never opens shifts is not told',
      (tester) async {
    await prepare(tester);
    bool? answer;
    await pumpAs(tester, clerk, (context, ref) async {
      answer = await ensureShiftDrawer(context, ref, clerk, automatic: true);
    });
    expect(answer, isFalse);
    expect(find.text(lock1Message), findsNothing);
    await finish(tester);
  });

  testWidgets('after an upgrade the manager is told once, a cashier never',
      (tester) async {
    await prepare(tester);
    const notice = Key('missing_drawers_notice');
    await pumpAs(tester, cashier, showMissingDrawersNotice);
    expect(find.byKey(notice), findsNothing);

    await pumpAs(tester, manager, showMissingDrawersNotice);
    expect(find.byKey(notice), findsOneWidget);
    expect(find.textContaining('g-cashier'), findsOneWidget);
    expect(find.textContaining('g-clerk'), findsNothing);
    await tester.tap(find.text('لاحقاً'));
    await settle(tester);

    await pumpAs(tester, manager, showMissingDrawersNotice);
    expect(find.byKey(notice), findsNothing);

    await tester.runAsync(() => user('g-new', [PermissionCodes.posShiftOpen]));
    await pumpAs(tester, manager, showMissingDrawersNotice);
    expect(find.byKey(notice), findsOneWidget, reason: 'a new cashier');
    await tester.tap(find.byKey(const Key('missing_drawers_open')));
    await settle(tester);
    expect(find.byKey(const Key('user_drawers_create_all')), findsOneWidget);
    await finish(tester);
  });
}
