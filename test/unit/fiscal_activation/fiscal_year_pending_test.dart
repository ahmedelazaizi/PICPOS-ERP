// FYA-D / d7 on in-memory SQLite: the pending mark of an automatic year, the
// grace period, what is refused after it, and the activation of the year.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/license_claims.dart' show kEditionFull;
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/fiscal_activation/fiscal_year_activation_gate.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_errors.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_markers.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_pending.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/fiscal_activation_store.dart';
import 'package:picpos_erp/data/database/fiscal_year_pending.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/fiscal_activation/fiscal_year_activation_service.dart';
import 'package:picpos_erp/services/sync/host_owned_setting_keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fy_activation_test_kit.dart';
import 'fy_pending_cases.dart';

void main() {
  late AppDatabase db;
  late int adminId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    EffectiveEdition.debugOverride = kEditionFull;
    db = AppDatabase.forTesting();
    adminId = (await (db.select(db.users)
              ..where((u) => u.username.equals('admin')))
            .getSingle())
        .id;
  });
  tearDown(() async {
    EffectiveEdition.debugOverride = null;
    await db.close();
  });

  definePendingCases('SQLite', () => db, () => adminId);

  group('SQLite only', () {
    test('the installation first year is not marked', () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.delete(db.accountingPeriods).go();
      await db.delete(db.fiscalYears).go();
      final id = await autoYear(db, DateTime.now().year);
      expect(await db.fiscalYearPendingSince(await yearRow(db, id)), isNull);
      expect(await db.getSettingsByPrefix(kFyPendingPrefix), isEmpty);
      expect(
          await (db.select(db.activityLogs)
                ..where((l) => l.action.equals(kFyPendingLogAction)))
              .get(),
          isEmpty);
      // The next automatic year is the second one: marked.
      final second = await autoYear(db, DateTime.now().year + 1);
      expect(await db.fiscalYearPendingSince(await yearRow(db, second)), isNotNull);
    });

    test('a client device never writes the mark', () async {
      SyncInterceptor.instance = _Client();
      addTearDown(() => SyncInterceptor.instance = null);
      final id = await autoYear(db, nextYear());
      expect(await db.fiscalYearPendingSince(await yearRow(db, id)), isNull);
    });

    test('the pending keys belong to the host: not writable from a client',
        () {
      final key = fyPendingKey(globalId: 'abc-123', yearId: 7);
      expect(key, 'fy_activation.pending.abc-123');
      expect(isHostOwnedSettingKey(key), isTrue);
      expect(isHostOwnedSettingKey(fyPendingKey(yearId: 7)), isTrue);
      expect(isHostOwnedSettingKey(kFyTrustedFloorKey), isTrue);
    });

    test('a client journal posted to the host is refused the same way (the API '
        'goes through createJournalEntry)', () async {
      final y = nextYear();
      final id = await autoYear(db, y);
      await ageMark(db, id, const Duration(days: 45));
      await expectLater(je(db, y), blockedBy());
    });
  });

  group('SQLite: the service activates the pending year', () {
    late FyTestIssuer issuer;
    late FakeSecureStorage secure;
    late FiscalYearActivationService service;
    late DateTime now;

    setUpAll(() async => issuer = await FyTestIssuer.create());

    setUp(() async {
      await PostgresConfig.setOfflineFallback(false);
      SyncInterceptor.instance = null;
      now = kTestNow;
      FiscalYearActivationGate.clock = () => now;
      FiscalYearActivationGate.clear();
      secure = FakeSecureStorage();
      service = FiscalYearActivationService(
        db: db,
        secure: secure,
        machineId: () async => kTestMachine,
        verifier: issuer.verifier,
        clock: () => now,
      );
      AuditLog.configure(ActivityLogger(db));
    });
    tearDown(() {
      FiscalYearActivationGate.clock = DateTime.now;
      FiscalYearActivationGate.clear();
      AuditLog.resetForTest();
    });

    Future<FyPreflightResult> pre(String code, {bool existing = true}) =>
        service.preflight(code,
            userId: adminId, userName: 'admin', activateExisting: existing);

    test('preflight then activation: mark removed, copy in secure storage',
        () async {
      final id = await autoYear(db, 2041);
      await ageMark(db, id, const Duration(days: 60));
      await expectLater(je(db, 2041), blockedBy());

      final code = await issuer.code();
      final r = await pre(code);
      expect(r.ok, isTrue, reason: r.message);
      final got = await service.activatePendingYear(DateTime(2041, 1, 1));

      expect(got, id);
      expect(await db.fiscalYearPendingSince(await yearRow(db, id)), isNull);
      final p = issuer.payload();
      expect(await db.isFyNonceUsed(p.nonceHex), isTrue);
      expect(secure.data.containsKey(fyUsedKey(p.nonceHex)), isTrue);
      expect(await je(db, 2041), isPositive);
      expect(FiscalYearActivationGate.peek(), isNull);
    });

    test('a year that is not pending is refused (noPendingYear), and the '
        'normal mode still refuses an existing year', () async {
      await db.createFiscalYear(
        name: 'السنة المالية 2041',
        startDate: DateTime(2041, 1, 1),
        endDate: DateTime(2041, 12, 31),
      );
      final code = await issuer.code();
      final r = await pre(code);
      expect(r.ok, isFalse);
      expect(r.failure, FyActivationFailure.noPendingYear);
      final normal = await pre(code, existing: false);
      expect(normal.failure, FyActivationFailure.yearExists);
    });

    test('a code for another machine or an expired one cannot activate',
        () async {
      await autoYear(db, 2041);
      final other = await pre(await issuer.code(machine: kOtherMachine));
      expect(other.failure, FyActivationFailure.wrongCompany);
      now = kTestIssuedAt.add(const Duration(days: 9));
      final late = await pre(await issuer.code());
      expect(late.failure, FyActivationFailure.expired);
    });

    test('activation without a grant is refused', () async {
      await autoYear(db, 2041);
      await expectLater(service.activatePendingYear(DateTime(2041, 1, 1)),
          throwsA(isA<FiscalYearActivationRequired>()));
    });
  });
}

class _Client implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
