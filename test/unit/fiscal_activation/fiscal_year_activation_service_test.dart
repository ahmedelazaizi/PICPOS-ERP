// FYA-B / d4: the activation service and the repository obligation.
// Real in-memory SQLite, a fake secure storage, codes signed in the test.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/fiscal_activation/fiscal_year_activation_gate.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_code.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_errors.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_markers.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/fiscal_activation_store.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/fiscal_activation/fiscal_year_activation_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fy_activation_test_kit.dart';

class _ClientInterceptor implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _start = DateTime(2041, 1, 1);
final _end = DateTime(2041, 12, 31);
const _name = 'السنة المالية 2041';

void main() {
  late FyTestIssuer issuer;
  late AppDatabase db;
  late FakeSecureStorage secure;
  late FiscalYearActivationService service;
  late DriftAccountingRepository repo;
  late int adminId;
  late DateTime now;
  var machineCalls = 0;

  FiscalYearActivationService buildService(AppDatabase d, FakeSecureStorage s) =>
      FiscalYearActivationService(
        db: d,
        secure: s,
        machineId: () async {
          machineCalls++;
          return kTestMachine;
        },
        verifier: issuer.verifier,
        clock: () => now,
      );

  setUpAll(() async => issuer = await FyTestIssuer.create());

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await PostgresConfig.setOfflineFallback(false);
    SyncInterceptor.instance = null;
    machineCalls = 0;
    now = kTestNow;
    FiscalYearActivationGate.clock = () => now;
    FiscalYearActivationGate.clear();
    db = AppDatabase.forTesting();
    secure = FakeSecureStorage();
    service = buildService(db, secure);
    repo = DriftAccountingRepository(db, activation: service);
    adminId = (await (db.select(db.users)
              ..where((u) => u.username.equals('admin')))
            .getSingle())
        .id;
    AuditLog.configure(ActivityLogger(db));
  });

  tearDown(() async {
    SyncInterceptor.instance = null;
    await PostgresConfig.setOfflineFallback(false);
    FiscalYearActivationGate.clock = DateTime.now;
    FiscalYearActivationGate.clear();
    AuditLog.resetForTest();
    await db.close();
  });

  Future<FyPreflightResult> preflight(String code) =>
      service.preflight(code, userId: adminId, userName: 'admin');

  Future<int> create({DateTime? start, DateTime? end}) => repo.createFiscalYear(
        name: _name,
        startDate: start ?? _start,
        endDate: end ?? _end,
      );

  Future<List<ActivityLog>> logs(String action) async {
    // AuditLog writes are fire-and-forget on the refusal path: poll briefly.
    List<ActivityLog> rows = [];
    for (var i = 0; i < 20; i++) {
      rows = await (db.select(db.activityLogs)
            ..where((l) => l.action.equals(action)))
          .get();
      if (rows.isNotEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return rows;
  }

  Future<int> years2041() async =>
      (await (db.select(db.fiscalYears)..where((f) => f.name.like('%2041%')))
              .get())
          .length;

  group('accepted code', () {
    test('preflight then repository opens the year and leaves every trace',
        () async {
      final code = await issuer.code();
      final r = await preflight(code);
      expect(r.ok, isTrue, reason: r.message);
      expect(machineCalls, 1);
      expect(FiscalYearActivationGate.peek(), isNotNull);

      final yearId = await create();

      expect(await years2041(), 1);
      final p = issuer.payload();
      expect(await db.isFyNonceUsed(p.nonceHex), isTrue);
      expect(secure.data.containsKey(fyUsedKey(p.nonceHex)), isTrue,
          reason: 'the secure-storage copy is written after the commit');
      expect(parseFyTrustedFloor(secure.data[kFyTrustedFloorKey]),
          p.issuedAtUtc);
      expect(await db.fyTrustedFloor(), p.issuedAtUtc);

      final critical = await logs('fiscal_year_activated');
      expect(critical.where((l) => l.entityId == yearId), isNotEmpty);
      expect(critical.every((l) => l.userName == 'admin'), isTrue);
      expect(FiscalYearActivationGate.peek(), isNull,
          reason: 'the grant is consumed');
    });

    test('a grant consumes once: a second creation needs a new preflight',
        () async {
      await preflight(await issuer.code());
      await create();
      await expectLater(
        repo.createFiscalYear(
          name: 'السنة المالية 2042',
          startDate: DateTime(2042, 1, 1),
          endDate: DateTime(2042, 12, 31),
        ),
        throwsA(isA<FiscalYearActivationRequired>()),
      );
    });
  });

  group('the repository obligation', () {
    test('no grant: refused with the Avalon message, nothing written', () async {
      await expectLater(
        create(),
        throwsA(isA<FiscalYearActivationRequired>().having(
            (e) => e.toString(),
            'text',
            'فتح سنة مالية جديدة يتطلب رمز تفعيل من Avalon.')),
      );
      expect(await years2041(), 0);
    });

    test('a grant older than 15 minutes is gone; exactly 15 still works',
        () async {
      await preflight(await issuer.code());
      now = now.add(const Duration(minutes: 15, seconds: 1));
      await expectLater(create(), throwsA(isA<FiscalYearActivationRequired>()));
      expect(await years2041(), 0);

      now = kTestNow;
      await preflight(await issuer.code(nonce: 7));
      now = now.add(const Duration(minutes: 15));
      expect(await create(), greaterThan(0));
    });

    test('another start date: wrongYear, the grant stays for a retry',
        () async {
      await preflight(await issuer.code());
      await expectLater(
        create(start: DateTime(2042, 1, 1), end: DateTime(2042, 12, 31)),
        throwsA(isA<FiscalYearActivationRefused>()
            .having((e) => e.failure, 'failure', FyActivationFailure.wrongYear)
            .having((e) => e.message, 'text', contains('2041-01-01'))),
      );
      expect(FiscalYearActivationGate.peek(), isNotNull);
      expect(await create(), greaterThan(0));
    });

    test('a rejected creation (overlap) does not burn the code or the grant',
        () async {
      final existing = await db.createFiscalYear(
        name: 'سنة قائمة',
        startDate: DateTime(2041, 6, 1),
        endDate: DateTime(2042, 5, 31),
        globalId: 'existing-overlap',
      );
      final p = issuer.payload();
      expect((await preflight(await issuer.code())).ok, isTrue);

      await expectLater(create(), throwsA(anything));
      expect(await db.isFyNonceUsed(p.nonceHex), isFalse);
      expect(secure.data, isEmpty);
      expect(FiscalYearActivationGate.peek(), isNotNull,
          reason: 'kept so the user can retry');

      await (db.delete(db.fiscalYears)..where((f) => f.id.equals(existing)))
          .go();
      expect(await create(), greaterThan(0));
    });

    test('the grant is re-verified: a forged grant for a wrong code is refused',
        () async {
      FiscalYearActivationGate.set(FiscalYearActivationGrant(
        codeText: 'A' * 135,
        fyStart: _start,
        userId: adminId,
        userName: 'admin',
        machineId: kTestMachine,
        at: now,
      ));
      await expectLater(
        create(),
        throwsA(isA<FiscalYearActivationRefused>()),
      );
      expect(await years2041(), 0);
    });
  });

  group('restoring an older database', () {
    test('the used flag in the secure storage still refuses the code; with '
        'it gone the code opens its own year only', () async {
      final code = await issuer.code();
      // (a) activate a year.
      await preflight(code);
      await create();

      // (b) restore: a database without the marker and the year; the secure
      // storage still has the marker.
      await db.close();
      db = AppDatabase.forTesting();
      service = buildService(db, secure);
      repo = DriftAccountingRepository(db, activation: service);
      AuditLog.configure(ActivityLogger(db));
      expect(await years2041(), 0);
      expect(await db.isFyNonceUsed(issuer.payload().nonceHex), isFalse);

      // (c) the same code is refused: by the preflight, and by the data layer
      // even when the dialog is bypassed.
      final again = await preflight(code);
      expect(again.ok, isFalse);
      expect(again.failure, FyActivationFailure.alreadyUsed);
      FiscalYearActivationGate.set(FiscalYearActivationGrant(
        codeText: FyCodeText.normalize(code),
        fyStart: _start,
        userId: adminId,
        userName: 'admin',
        machineId: kTestMachine,
        at: now,
      ));
      await expectLater(
        create(),
        throwsA(isA<FiscalYearActivationRefused>().having(
            (e) => e.failure, 'failure', FyActivationFailure.alreadyUsed)),
      );
      expect(await years2041(), 0);

      // (d) secure storage wiped too: it can open the SAME year again, and
      // nothing else.
      secure.data.clear();
      expect((await preflight(code)).ok, isTrue);
      await expectLater(
        create(start: DateTime(2042, 1, 1), end: DateTime(2042, 12, 31)),
        throwsA(isA<FiscalYearActivationRefused>().having(
            (e) => e.failure, 'failure', FyActivationFailure.wrongYear)),
      );
      expect(await create(), greaterThan(0));
      expect(await years2041(), 1);

      // A grant forged for another year still cannot use this code.
      secure.data.clear();
      final other = await issuer.code(nonce: 99);
      FiscalYearActivationGate.set(FiscalYearActivationGrant(
        codeText: FyCodeText.normalize(other),
        fyStart: DateTime(2043, 1, 1),
        userId: adminId,
        userName: 'admin',
        machineId: kTestMachine,
        at: now,
      ));
      await expectLater(
        create(start: DateTime(2043, 1, 1), end: DateTime(2043, 12, 31)),
        throwsA(isA<FiscalYearActivationRefused>().having(
            (e) => e.failure, 'failure', FyActivationFailure.wrongYear)),
      );
    });

    test('a marker only in the database is copied to the secure storage',
        () async {
      final code = await issuer.code();
      await preflight(code);
      await create();
      secure.data.clear(); // interrupted before the secure write

      final r = await preflight(code);
      expect(r.failure, FyActivationFailure.alreadyUsed);
      expect(secure.data.containsKey(fyUsedKey(issuer.payload().nonceHex)),
          isTrue);
    });
  });

  group('clock and floor', () {
    test('a trusted floor in the secure storage past the code expiry: expired '
        'with the clock hint', () async {
      final p = issuer.payload();
      secure.data[kFyTrustedFloorKey] = p.issuedAtUtc
          .add(const Duration(hours: 200))
          .toIso8601String();
      final r = await preflight(await issuer.code());
      expect(r.failure, FyActivationFailure.expiredClockRolledBack);
      expect(r.message, contains('أقدم من آخر تفعيل'));
    });

    test('the database floor counts as well', () async {
      await db.setSetting(
          kFyTrustedFloorKey,
          issuer
              .payload()
              .issuedAtUtc
              .add(const Duration(hours: 200))
              .toIso8601String());
      final r = await preflight(await issuer.code());
      expect(r.failure, FyActivationFailure.expiredClockRolledBack);
    });

    test('the data layer repeats the check: a floor that rose after the '
        'preflight refuses the creation', () async {
      await preflight(await issuer.code());
      secure.data[kFyTrustedFloorKey] = issuer
          .payload()
          .issuedAtUtc
          .add(const Duration(hours: 200))
          .toIso8601String();
      await expectLater(
        create(),
        throwsA(isA<FiscalYearActivationRefused>().having((e) => e.failure,
            'failure', FyActivationFailure.expiredClockRolledBack)),
      );
      expect(await years2041(), 0);
    });

    test('an expired code is refused', () async {
      now = kTestIssuedAt.add(const Duration(hours: 169));
      final r = await preflight(await issuer.code());
      expect(r.failure, FyActivationFailure.expired);
    });
  });

  group('device kinds', () {
    test('client mode: refused before any read', () async {
      SyncInterceptor.instance = _ClientInterceptor();
      final r = await preflight(await issuer.code());
      expect(r.failure, FyActivationFailure.clientDevice);
      expect(r.message, contains('جهاز المضيف'));
      expect(machineCalls, 0, reason: 'no machine id read on a client');
      expect(FiscalYearActivationGate.peek(), isNull);
    });

    test('client mode: the data layer refuses a grant that already exists',
        () async {
      await preflight(await issuer.code());
      SyncInterceptor.instance = _ClientInterceptor();
      await expectLater(
        create(),
        throwsA(isA<FiscalYearActivationRefused>().having(
            (e) => e.failure, 'failure', FyActivationFailure.clientDevice)),
      );
      expect(await years2041(), 0);
    });

    test('PostgreSQL offline fallback: refused, with its own message',
        () async {
      await PostgresConfig.setOfflineFallback(true);
      final r = await preflight(await issuer.code());
      expect(r.failure, FyActivationFailure.pgOffline);
      expect(r.message, contains('غير متصلة'));
      expect(machineCalls, 0);
    });

    test('web is refused (device check)', () {
      expect(fyActivationDeviceRefusal(isWeb: true),
          FyActivationFailure.webDevice);
      expect(fyActivationDeviceRefusal(isWeb: false), isNull);
    });
  });

  group('refusals', () {
    test('another machine: wrongCompany with this machine id in the text',
        () async {
      final r = await preflight(await issuer.code(machine: kOtherMachine));
      expect(r.failure, FyActivationFailure.wrongCompany);
      expect(r.message, contains(kTestMachine));
    });

    test('a year that already starts that day: yearExists', () async {
      await db.createFiscalYear(
        name: 'قائمة',
        startDate: _start,
        endDate: _end,
        globalId: 'dup-year',
      );
      final r = await preflight(await issuer.code());
      expect(r.failure, FyActivationFailure.yearExists);
      expect(FiscalYearActivationGate.peek(), isNull);
    });

    test('the build without a configured key refuses everything', () async {
      final prod = FiscalYearActivationService(
        db: db,
        secure: secure,
        machineId: () async => kTestMachine,
        clock: () => now,
      );
      final r = await prod.preflight(await issuer.code(),
          userId: adminId, userName: 'admin');
      expect(r.failure, FyActivationFailure.notConfigured);
    });

    test('a refusal leaves a warning trace without the code text', () async {
      final code = await issuer.code();
      await preflight(code);
      await create();
      await preflight(code); // used

      final rows = await logs('fiscal_year_activation_rejected');
      expect(rows, isNotEmpty);
      final row = rows.first;
      expect(row.newValue, contains('alreadyUsed'));
      expect(row.newValue, contains(issuer.payload().nonceHex));
      expect(row.newValue, isNot(contains(FyCodeText.normalize(code))));
      expect(row.description, isNot(contains(FyCodeText.normalize(code))));
    });

    test('a signature failure records no nonce and no year', () async {
      await preflight('A' * 135);
      final rows = await logs('fiscal_year_activation_rejected');
      expect(rows, isNotEmpty);
      expect(rows.first.newValue, isNot(contains('nonce')));
      expect(rows.first.newValue, isNot(contains('fyStart')));
    });

    test('an unreadable secure storage falls back to the database', () async {
      secure.failReads = true;
      final r = await preflight(await issuer.code());
      expect(r.ok, isTrue);
    });
  });
}
