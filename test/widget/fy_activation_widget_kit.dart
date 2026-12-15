// FYA-C: shared fakes for the activation dialog, the start-up gate and the
// fiscal-year screen tests. Not a test file (no `_test` suffix).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:picpos_erp/core/fiscal_activation/fy_activation_code.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/services/fiscal_activation/fiscal_year_activation_service.dart';
import 'package:picpos_erp/services/license_service.dart';

const kFakeMachineId = '0123456789ABCDEF';

/// The code the tests type. Its content is irrelevant: the fake service
/// answers whatever it was told to.
const kTypedCode = 'AAAAA-BBBBB-CCCCC';

/// A payload for a year starting on [fyStart] (the fake service "accepts" it).
FyActivationPayload fakePayload(DateTime fyStart) => FyActivationPayload.forDates(
      machineId: kFakeMachineId,
      fyStart: fyStart,
      issuedAtUtc: DateTime.utc(2040, 12, 20, 10),
      nonce: 0xA1B2C3D4,
    );

class FakeActivationService implements FiscalYearActivationService {
  FakeActivationService(this.next);

  FyPreflightResult next;
  final codes = <String>[];

  /// FYA-D / d7: the `activateExisting` flag of every preflight call, and the
  /// start days passed to [activatePendingYear].
  final activateFlags = <bool>[];
  final activated = <DateTime>[];
  Object? activateError;

  @override
  Future<FyPreflightResult> preflight(
    String code, {
    required int userId,
    required String userName,
    bool activateExisting = false,
  }) async {
    codes.add(code);
    activateFlags.add(activateExisting);
    return next;
  }

  @override
  Future<int> activatePendingYear(DateTime startDate) async {
    if (activateError != null) throw activateError!;
    activated.add(startDate);
    return 99;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeLicense implements LicenseService {
  int calls = 0;

  @override
  Future<String> getMachineId() async {
    calls++;
    return kFakeMachineId;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAccountingRepo implements IAccountingRepository {
  final created = <({String name, DateTime start, DateTime end})>[];
  final periods = <({int yearId, DateTime start, DateTime end})>[];
  Object? createError;

  @override
  Stream<List<FiscalYearData>> watchFiscalYears() => Stream.value(const []);

  @override
  Future<int> createFiscalYear({
    required String name,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    if (createError != null) throw createError!;
    created.add((name: name, start: startDate, end: endDate));
    return 77;
  }

  @override
  Future<void> generatePeriodsForYear(
      int yearId, DateTime startDate, DateTime endDate) async {
    periods.add((yearId: yearId, start: startDate, end: endDate));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAuth extends AuthNotifier {
  @override
  AuthState build() {
    final now = DateTime.now();
    final role = Role(
        id: 1, name: 'مدير النظام', isSystemRole: true, createdAt: now, rowVersion: 1);
    final user = User(
      id: 1,
      username: 'admin',
      passwordHash: '',
      passwordSalt: '',
      displayName: 'admin',
      roleId: 1,
      defaultScreen: '0',
      isLocked: false,
      isActive: true,
      discountLimitIsPercent: true,
      forcePasswordChange: false,
      createdAt: now,
      rowVersion: 1,
    );
    return AuthState(
      userWithRole: UserWithRole(user: user, role: role),
      isAuthenticated: true,
      loginTime: now,
      lastActivity: now,
    );
  }
}

/// A tall surface so the dialogs never need scrolling in the tests.
Widget activationApp({
  required Widget home,
  required FakeActivationService service,
  required FakeAccountingRepo repo,
  FakeLicense? license,
  List<Override> extraOverrides = const [],
}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(FakeAuth.new),
      fiscalYearActivationServiceProvider.overrideWithValue(service),
      licenseServiceProvider.overrideWithValue(license ?? FakeLicense()),
      accountingRepositoryProvider.overrideWithValue(repo),
      ...extraOverrides,
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    ),
  );
}
