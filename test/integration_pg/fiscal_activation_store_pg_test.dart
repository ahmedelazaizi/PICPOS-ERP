// FYA-B / d3 on PostgreSQL (disposable container, temporary database only):
// the same cases as test/unit/fiscal_activation/fiscal_activation_store_test.dart
// plus what only a real server can show: nested transactions on drift_postgres,
// the aborted-transaction behaviour after a unique violation, and two
// connections racing for the same code.
@Tags(['pg'])
library;

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/fiscal_activation/fiscal_year_activation_gate.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_code.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_errors.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_markers.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/fiscal_activation_store.dart';
import 'package:picpos_erp/data/database/fiscal_year_overlap.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/services/fiscal_activation/fiscal_year_activation_service.dart';

import '../unit/fiscal_activation/fy_activation_test_kit.dart';
import '_support/pg_fixture.dart';

FyActivationPayload _payload({
  DateTime? fyStart,
  DateTime? issuedAt,
  int nonce = 0xA1B2C3D4,
}) =>
    FyActivationPayload.forDates(
      machineId: kTestMachine,
      fyStart: fyStart ?? DateTime(2041, 1, 1),
      issuedAtUtc: issuedAt ?? kTestIssuedAt,
      nonce: nonce,
    );

void main() {
  late PgTestFixture fx;
  late AppDatabase db;
  late AppDatabase dbB;
  late int userId;

  setUpAll(() async {
    fx = await bootPgTestSchema();
    db = fx.db;
    await db.customSelect('SELECT 1').get();
    dbB = openExtraPgConnection();
    await dbB.customSelect('SELECT 1').get();
    userId = (await (db.select(db.users)..limit(1)).get()).first.id;
  });
  tearDownAll(() async {
    await dbB.close();
    await fx.tearDown();
  });

  setUp(() async {
    // Each test starts with no 2041-2043 year, marker, floor or audit row.
    await db.customStatement(
        "DELETE FROM accounting_periods WHERE fiscal_year_id IN "
        "(SELECT id FROM fiscal_years WHERE name LIKE '%204%')");
    await db.customStatement("DELETE FROM fiscal_years WHERE name LIKE '%204%'");
    await db.customStatement("DELETE FROM settings WHERE key LIKE 'fy_activation.%'");
    await db.customStatement(
        "DELETE FROM activity_logs WHERE action = 'fiscal_year_activated'");
  });

  Future<int> activate(
    AppDatabase d,
    FyActivationPayload p, {
    DateTime? start,
    DateTime? end,
    String name = 'السنة المالية 2041',
    Future<void> Function()? afterUsedCheck,
  }) =>
      d.createFiscalYearWithActivation(
        payload: p,
        codeFp: 'abcdef0123456789',
        name: name,
        startDate: start ?? DateTime(2041, 1, 1),
        endDate: end ?? DateTime(2041, 12, 31),
        globalId: 'pg-gid-${p.nonceHex}-$name',
        userId: userId,
        userName: 'pg-tester',
        afterUsedCheck: afterUsedCheck,
      );

  Future<int> years() async =>
      (await (db.select(db.fiscalYears)..where((f) => f.name.like('%204%')))
              .get())
          .length;
  Future<int> markers() async =>
      (await db.getSettingsByPrefix(kFyUsedPrefix)).length;
  Future<List<ActivityLog>> audit() => (db.select(db.activityLogs)
        ..where((l) => l.action.equals('fiscal_year_activated')))
      .get();

  test('accepts: year, marker (with the year id), audit row, floor', () async {
    final p = _payload();
    final id = await activate(db, p);
    expect(await db.isFyNonceUsed(p.nonceHex), isTrue);
    expect((await db.fyUsedMarker(p.nonceHex))!.yearId, id);
    final rows = await audit();
    expect(rows, hasLength(1));
    expect(rows.single.userName, 'pg-tester');
    expect(rows.single.entityId, id);
    expect(await db.fyTrustedFloor(), p.issuedAtUtc);
  });

  test('used: the second use is alreadyUsed, no second year', () async {
    final p = _payload();
    await activate(db, p);
    await expectLater(
      activate(db, p, name: 'السنة المالية 2041 ب'),
      throwsA(isA<FiscalYearActivationRefused>().having(
          (e) => e.failure, 'failure', FyActivationFailure.alreadyUsed)),
    );
    expect(await years(), 1);
    expect(await markers(), 1);
  });

  test('rollback on overlap: no marker, no audit row; retry succeeds',
      () async {
    await db.createFiscalYear(
      name: 'سنة قائمة 2041',
      startDate: DateTime(2041, 6, 1),
      endDate: DateTime(2042, 5, 31),
      globalId: 'pg-existing',
    );
    final p = _payload();
    await expectLater(
        activate(db, p), throwsA(isA<FiscalYearOverlapException>()));
    expect(await db.isFyNonceUsed(p.nonceHex), isFalse);
    expect(await audit(), isEmpty);
    expect(await db.fyTrustedFloor(), isNull);

    expect(
        await activate(db, p,
            end: DateTime(2041, 5, 31), name: 'السنة المالية 2041 ج'),
        greaterThan(0));
  });

  test('another start date: wrongYear, nothing written', () async {
    final p = _payload();
    await expectLater(
      activate(db, p,
          start: DateTime(2042, 1, 1),
          end: DateTime(2042, 12, 31),
          name: 'السنة المالية 2042'),
      throwsA(isA<FiscalYearActivationRefused>().having(
          (e) => e.failure, 'failure', FyActivationFailure.wrongYear)),
    );
    expect(await markers(), 0);
    expect(await audit(), isEmpty);
  });

  test('nested transaction on drift_postgres: joins the outer one and an '
      'outer failure undoes everything', () async {
    final p = _payload();
    await expectLater(
      db.transaction(() async {
        await activate(db, p);
        expect(await db.isFyNonceUsed(p.nonceHex), isTrue);
        throw StateError('outer failure');
      }),
      throwsA(isA<StateError>()),
    );
    expect(await db.isFyNonceUsed(p.nonceHex), isFalse);
    expect(await years(), 0);
    expect(await audit(), isEmpty);
    expect(await db.fyTrustedFloor(), isNull);
  });

  test('a unique violation after the read ends as alreadyUsed even though '
      'PostgreSQL aborts the transaction', () async {
    final p = _payload();
    await expectLater(
      activate(
        db,
        p,
        afterUsedCheck: () async {
          // Another connection commits the marker after our read.
          await dbB.into(dbB.settings).insert(SettingsCompanion.insert(
                key: fyUsedKey(p.nonceHex),
                value: const Value('{"userName":"other-device"}'),
              ));
        },
      ),
      throwsA(isA<FiscalYearActivationRefused>().having(
          (e) => e.failure, 'failure', FyActivationFailure.alreadyUsed)),
    );
    expect(await years(), 0);
    expect(await audit(), isEmpty);
    expect((await db.fyUsedMarker(p.nonceHex))!.userName, 'other-device',
        reason: 'the other device keeps its marker; ours was not written');
  });

  test('two connections racing for the same code: exactly one wins',
      () async {
    final p = _payload();
    final results = await Future.wait([
      activate(db, p, name: 'السنة المالية 2041 أ')
          .then<Object>((v) => v)
          .catchError((Object e) => e),
      activate(dbB, p, name: 'السنة المالية 2041 ب')
          .then<Object>((v) => v)
          .catchError((Object e) => e),
    ]);
    final wins = results.whereType<int>().toList();
    final losses = results.whereType<Object>().where((r) => r is! int).toList();
    expect(wins, hasLength(1), reason: '$results');
    expect(losses.single,
        isA<FiscalYearActivationRefused>().having(
            (e) => e.failure, 'failure', FyActivationFailure.alreadyUsed));
    expect(await years(), 1);
    expect(await markers(), 1);
    expect(await audit(), hasLength(1));
  });

  test('through the repository: gate, re-verification, year', () async {
    final issuer = await FyTestIssuer.create();
    final service = FiscalYearActivationService(
      db: db,
      secure: FakeSecureStorage(),
      machineId: () async => kTestMachine,
      verifier: issuer.verifier,
      clock: () => kTestNow,
    );
    final repo = DriftAccountingRepository(db, activation: service);
    FiscalYearActivationGate.clock = () => kTestNow;
    addTearDown(() {
      FiscalYearActivationGate.clock = DateTime.now;
      FiscalYearActivationGate.clear();
    });

    final code = await issuer.code();
    final r = await service.preflight(code, userId: userId, userName: 'pg-tester');
    expect(r.ok, isTrue, reason: r.message);
    final id = await repo.createFiscalYear(
      name: 'السنة المالية 2041',
      startDate: DateTime(2041, 1, 1),
      endDate: DateTime(2041, 12, 31),
    );
    expect(id, greaterThan(0));
    expect(await db.isFyNonceUsed(issuer.payload().nonceHex), isTrue);

    // The same code again (through the data layer, dialog bypassed).
    FiscalYearActivationGate.set(FiscalYearActivationGrant(
      codeText: FyCodeText.normalize(code),
      fyStart: DateTime(2041, 1, 1),
      userId: userId,
      userName: 'pg-tester',
      machineId: kTestMachine,
      at: kTestNow,
    ));
    await expectLater(
      repo.createFiscalYear(
        name: 'السنة المالية 2041 د',
        startDate: DateTime(2041, 1, 1),
        endDate: DateTime(2041, 12, 31),
      ),
      throwsA(isA<FiscalYearActivationRefused>().having(
          (e) => e.failure, 'failure', FyActivationFailure.alreadyUsed)),
    );
    expect(await years(), 1);
  });
}
