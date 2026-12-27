// العيب 376 (الدفعة B): شاشة الإغلاق تكشف وردية الهاتف عند فتحها: رسالة واضحة،
// ولا زر «إغلاق الوردية» العادي، وزر الاسترداد للمدير فقط.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/domain/repositories/reporting_repository.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/shift_recovery_provider.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_closing_controller.dart';
import 'package:picpos_erp/presentation/shift_close_picpos/screens/shift_close_picpos_screen.dart';

const _message =
    'هذه الوردية فُتحت من هاتف كاشير ولا تُغلق من هنا: استخدم الإغلاق بالاسترداد (مدير)';

// لوحةُ «ورديات سابقة» صارت بجانب الوردية الحالية فتُبنى فورَ فتح الشاشة.
class _NoPastShifts implements IReportingRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<List<ShiftReportDto>>.value(const []);
}

class _Closing extends PosClosingController {
  @override
  PosClosingState build() =>
      const PosClosingState(isLoading: false, resolvedShiftId: 5, resolvedShiftUserId: 2);
}

class _Auth extends AuthNotifier {
  @override
  AuthState build() => const AuthState();
}

Future<void> _pump(
  WidgetTester tester, {
  required bool phoneShift,
  required bool manager,
}) async {
  await tester.binding.setSurfaceSize(const Size(1400, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        reportingRepositoryProvider.overrideWithValue(_NoPastShifts()),
        branchScopeProvider.overrideWith(
          (ref) async => const BranchScope.fullAccess(),
        ),
        authProvider.overrideWith(_Auth.new),
        currentUserPermissionsProvider.overrideWith(
          (ref) async => [
            PermissionCodes.posShiftClose,
            if (manager) PermissionCodes.posShiftForceClose,
          ],
        ),
        hasPermissionProvider.overrideWith(
          (ref, code) async =>
              code == PermissionCodes.posShiftClose ||
              (manager && code == PermissionCodes.posShiftForceClose),
        ),
        posClosingControllerProvider.overrideWith(_Closing.new),
        requiresShiftRecoveryProvider.overrideWith((ref, id) async => phoneShift),
      ],
      child: const MaterialApp(home: ShiftClosePicposScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a phone shift shows the message and the manager button, not the ordinary close', (
    tester,
  ) async {
    await _pump(tester, phoneShift: true, manager: true);
    expect(find.text(_message), findsOneWidget);
    expect(find.byKey(const Key('shift_recovery_open')), findsOneWidget);
    // العنوان فقط: لا زر «إغلاق الوردية» العادي.
    expect(find.text('إغلاق الوردية'), findsOneWidget);
  });

  testWidgets('a non-manager sees the message without the recovery button', (tester) async {
    await _pump(tester, phoneShift: true, manager: false);
    expect(find.text(_message), findsOneWidget);
    expect(find.byKey(const Key('shift_recovery_open')), findsNothing);
  });

  testWidgets('an ordinary shift shows no message', (tester) async {
    await _pump(tester, phoneShift: false, manager: true);
    expect(find.text(_message), findsNothing);
    expect(find.byKey(const Key('shift_recovery_open')), findsNothing);
    expect(find.text('إغلاق الوردية'), findsNWidgets(2)); // العنوان + الزر
  });
}
