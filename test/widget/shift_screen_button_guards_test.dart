// الدفعة 5 (مراجعة الواجهات): شاشة الوردية لا تُحرَس عند الدخول بل عند الزرّ:
// «فتح وردية» بـ`pos_shift_open` (من يملكها وحدها لا يُطلب منه مدير)،
// و«إغلاق الوردية» بـ`pos_shift_close` (من لا يملكها يُطلب منه مدير عند الضغط).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/domain/repositories/reporting_repository.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/shift_recovery_provider.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_closing_controller.dart';
import 'package:picpos_erp/presentation/shift_close_picpos/screens/shift_close_picpos_screen.dart';
import 'package:picpos_erp/presentation/widgets/manager_approval_dialog.dart';

// لوحةُ «ورديات سابقة» صارت بجانب الوردية الحالية فتُبنى فورَ فتح الشاشة.
class _NoPastShifts implements IReportingRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<List<ShiftReportDto>>.value(const []);
}

class _Closing extends PosClosingController {
  _Closing(this._state);
  final PosClosingState _state;
  @override
  PosClosingState build() => _state;
}

class _Auth extends AuthNotifier {
  @override
  AuthState build() => const AuthState();
}

const _noShift = PosClosingState(isLoading: false, error: 'no_open_shift');
const _openShift = PosClosingState(
  isLoading: false,
  resolvedShiftId: 5,
  resolvedShiftUserId: 2,
);

Future<void> _pump(
  WidgetTester tester,
  PosClosingState state,
  List<String> permissions,
) async {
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
        currentUserPermissionsProvider.overrideWith((ref) async => permissions),
        hasPermissionProvider.overrideWith(
          (ref, code) async => permissions.contains(code),
        ),
        posClosingControllerProvider.overrideWith(() => _Closing(state)),
        requiresShiftRecoveryProvider.overrideWith((ref, id) async => false),
      ],
      child: const MaterialApp(home: ShiftClosePicposScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('pos_shift_open alone: the open button works with no manager request', (
    tester,
  ) async {
    await _pump(tester, _noShift, [PermissionCodes.posShiftOpen]);
    expect(find.text('فتح وردية'), findsOneWidget);
    await tester.tap(find.text('فتح وردية'));
    await tester.pumpAndSettle();
    expect(find.byType(ManagerApprovalDialog), findsNothing);
  });

  testWidgets('without pos_shift_open the open button asks for a manager', (
    tester,
  ) async {
    await _pump(tester, _noShift, [PermissionCodes.posShiftClose]);
    expect(find.text('فتح وردية'), findsOneWidget);
    await tester.tap(find.text('فتح وردية'));
    await tester.pumpAndSettle();
    expect(find.byType(ManagerApprovalDialog), findsOneWidget);
  });

  testWidgets('the screen itself is not guarded: both tabs render for pos_shift_open alone', (
    tester,
  ) async {
    await _pump(tester, _noShift, [PermissionCodes.posShiftOpen]);
    expect(find.text('الوردية الحالية'), findsOneWidget);
    expect(find.text('ورديات سابقة'), findsOneWidget);
    expect(find.text('لا توجد وردية مفتوحة'), findsOneWidget);
  });

  testWidgets('the close button is the guarded element: no pos_shift_close asks a manager on tap', (
    tester,
  ) async {
    await _pump(tester, _openShift, [PermissionCodes.posShiftOpen]);
    // العنوان + الزر.
    expect(find.text('إغلاق الوردية'), findsNWidgets(2));
    await tester.tap(find.text('إغلاق الوردية').last);
    await tester.pumpAndSettle();
    expect(find.byType(ManagerApprovalDialog), findsOneWidget);
  });
}
