// شاشة «التقارير» كما تبنيها الملاحة، بمزوّداتها كلها في الذاكرة.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/data/providers/feature_settings_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/report_center_providers.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/reports_center/reports_center_screen.dart';
import 'package:picpos_erp/presentation/reports_center/reports_center_workspace.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_controller.dart';

import 'report_dashboard_fixture.dart' show MemoryShareStore;
import 'reports_center_export_fixture.dart';
import 'reports_center_fixture.dart';
import 'reports_center_workspace_fixture.dart';

/// المستخدم الحالي وصلاحياته، يغيّرهما الاختبار.
class _User extends Notifier<(int, ReportAccess)> {
  @override
  (int, ReportAccess) build() => (7, ReportAccess(can: (_) => true));
  void become(int id, ReportAccess access) => state = (id, access);
}

final _userProvider = NotifierProvider<_User, (int, ReportAccess)>(_User.new);

class _Auth extends AuthNotifier {
  @override
  AuthState build() {
    final id = ref.watch(_userProvider.select((u) => u.$1));
    final now = DateTime(2026, 12, 27);
    final role = Role(
        id: 1, name: 'محاسب', isSystemRole: false, createdAt: now, rowVersion: 1);
    return AuthState(
      isAuthenticated: true,
      loginTime: now,
      lastActivity: now,
      userWithRole: UserWithRole(
        role: role,
        user: User(
          id: id,
          username: 'u$id',
          passwordHash: '',
          passwordSalt: '',
          displayName: 'u$id',
          roleId: 1,
          defaultScreen: '0',
          isLocked: false,
          isActive: true,
          discountLimitIsPercent: true,
          forcePasswordChange: false,
          createdAt: now,
          rowVersion: 1,
        ),
      ),
    );
  }
}

class ReportsScreenRig {
  final engine = MockupLedgerEngine();
  final documents = MockupDocuments();
  final library = MemoryLibraryStore();
  late ProviderContainer container;

  void become(int id, bool Function(String code) can) => container
      .read(_userProvider.notifier)
      .become(id, ReportAccess(can: can));
}

Future<ReportsScreenRig> pumpReportsScreen(
  WidgetTester tester, {
  bool Function(String code)? can,
  bool designer = false,
  Size size = const Size(1366, 768),
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final rig = ReportsScreenRig();
  final access = ReportAccess(can: can ?? (_) => true);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      _userProvider.overrideWithBuild((ref, _) => (7, access)),
      authProvider.overrideWith(_Auth.new),
      currentUserPermissionsProvider
          .overrideWith((ref) async => const [PermissionCodes.reportsView]),
      reportMenuAccessProvider
          .overrideWith((ref) async => ref.watch(_userProvider).$2),
      reportEnvironmentProvider.overrideWith((ref) async => ReportEnvironment(
          isLite: false,
          featureEnabled: (_) => true,
          eInvoicePlatform: 'jofotara')),
      reportEngineProvider.overrideWithValue(rig.engine),
      reportFilterOptionSourceProvider.overrideWithValue(FakeOptionSource()),
      reportLibraryStoreProvider.overrideWithValue(rig.library),
      reportDocumentSourceProvider.overrideWithValue(rig.documents),
      reportExportSourceProvider.overrideWithValue(FakeExportSource(rig.engine)),
      reportScheduleStoreProvider.overrideWithValue(MemoryScheduleStore()),
      reportShareStoreProvider.overrideWithValue(MemoryShareStore()),
      whatsAppCountryCodeProvider.overrideWith((ref) async => '962'),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: dark ? PicPosTheme.darkTheme : PicPosTheme.lightTheme,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Consumer(builder: (context, ref, _) {
        rig.container = ProviderScope.containerOf(context);
        return designer
            ? const ReportsCenterScreen.designer()
            : const ReportsCenterScreen();
      }),
    ),
  ));
  await tester.pumpAndSettle();
  return rig;
}

ReportsCenterController reportsScreenCenter(WidgetTester tester) => tester
    .widget<ReportsCenterWorkspace>(find.byType(ReportsCenterWorkspace))
    .library
    .center;
