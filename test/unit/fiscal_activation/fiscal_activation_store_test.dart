// FYA-B / d3: the all-or-nothing transaction of fiscal-year activation on
// in-memory SQLite: marker, year, audit row and floor commit together or not
// at all.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_code.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_errors.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_markers.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/fiscal_activation_store.dart';
import 'package:picpos_erp/data/database/fiscal_year_overlap.dart';

FyActivationPayload _payload({
  DateTime? fyStart,
  DateTime? issuedAt,
  int nonce = 0xA1B2C3D4,
}) =>
    FyActivationPayload.forDates(
      machineId: '0123456789ABCDEF',
      fyStart: fyStart ?? DateTime(2041, 1, 1),
      issuedAtUtc: issuedAt ?? DateTime.utc(2040, 12, 20, 10),
      nonce: nonce,
    );

void main() {
  late AppDatabase db;
  late int adminId;

  setUp(() async {
    db = AppDatabase.forTesting();
    adminId = (await (db.select(db.users)
              ..where((u) => u.username.equals('admin')))
            .getSingle())
        .id;
  });
  tearDown(() async => db.close());

  Future<int> activate(
    FyActivationPayload p, {
    DateTime? start,
    DateTime? end,
    String name = 'السنة المالية 2041',
    Future<void> Function()? afterUsedCheck,
  }) =>
      db.createFiscalYearWithActivation(
        payload: p,
        codeFp: 'abcdef0123456789',
        name: name,
        startDate: start ?? DateTime(2041, 1, 1),
        endDate: end ?? DateTime(2041, 12, 31),
        globalId: 'gid-${p.nonceHex}-${start?.year ?? 2041}',
        userId: adminId,
        userName: 'admin',
        afterUsedCheck: afterUsedCheck,
      );

  Future<int> yearsCount() async =>
      (await (db.select(db.fiscalYears)..where((f) => f.name.like('%2041%')))
              .get())
          .length;

  Future<List<ActivityLog>> auditRows() => (db.select(db.activityLogs)
        ..where((l) => l.action.equals('fiscal_year_activated')))
      .get();

  Future<int> markerRows() async => (await db.getSettingsByPrefix(kFyUsedPrefix))
      .length;

  test('accepts a valid activation: year, marker, audit row, floor', () async {
    final p = _payload();
    expect(await db.isFyNonceUsed(p.nonceHex), isFalse);
    expect(await db.fyTrustedFloor(), isNull);

    final yearId = await activate(p);

    final year = await (db.select(db.fiscalYears)
          ..where((f) => f.id.equals(yearId)))
        .getSingle();
    expect(year.startDate, DateTime(2041, 1, 1));
    expect(await db.isFyNonceUsed(p.nonceHex), isTrue);

    final marker = (await db.fyUsedMarker(p.nonceHex))!;
    expect(marker.yearId, yearId);
    expect(marker.fyStart, '2041-01-01');
    expect(marker.userName, 'admin');
    expect(marker.codeFp, 'abcdef0123456789');
    expect(marker.kid, p.kid);

    final rows = await auditRows();
    expect(rows, hasLength(1));
    expect(rows.single.userId, adminId);
    expect(rows.single.userName, 'admin');
    expect(rows.single.entityType, 'fiscal_year');
    expect(rows.single.entityId, yearId);
    final nv = jsonDecode(rows.single.newValue!) as Map<String, dynamic>;
    expect(nv['nonce'], p.nonceHex);
    expect(nv['fyStart'], '2041-01-01');
    expect(nv['machineId'], '0123456789ABCDEF');
    expect(nv['codeFp'], 'abcdef0123456789');

    expect(await db.fyTrustedFloor(), p.issuedAtUtc);
  });

  test('a used code is refused the second time and no second year appears',
      () async {
    final p = _payload();
    await activate(p);
    await expectLater(
      activate(p, name: 'السنة المالية 2041 ب'),
      throwsA(isA<FiscalYearActivationRefused>()
          .having((e) => e.failure, 'failure', FyActivationFailure.alreadyUsed)
          .having((e) => e.message, 'message', contains('استُعمل هذا الرمز'))
          .having((e) => e.message, 'names the user', contains('admin'))),
    );
    expect(await yearsCount(), 1);
    expect(await auditRows(), hasLength(1));
    expect(await markerRows(), 1);
  });

  test('an overlap rolls everything back: no marker, no audit row, no floor; '
      'a retry with sound dates succeeds with the same code', () async {
    await db.createFiscalYear(
      name: 'سنة قائمة',
      startDate: DateTime(2041, 6, 1),
      endDate: DateTime(2042, 5, 31),
      globalId: 'existing',
    );
    final p = _payload();

    await expectLater(
      activate(p),
      throwsA(isA<FiscalYearOverlapException>()),
    );
    expect(await db.isFyNonceUsed(p.nonceHex), isFalse);
    expect(await markerRows(), 0);
    expect(await auditRows(), isEmpty);
    expect(await db.fyTrustedFloor(), isNull);
    expect(await yearsCount(), 0);

    // The code was not burned.
    final yearId = await activate(p,
        end: DateTime(2041, 5, 31), name: 'السنة المالية 2041');
    expect(yearId, greaterThan(0));
    expect(await db.isFyNonceUsed(p.nonceHex), isTrue);
  });

  test('a failure AFTER the year was created (audit write) undoes the year '
      'and the marker too', () async {
    final p = _payload();
    await db.customStatement('DROP TABLE activity_logs');

    await expectLater(activate(p), throwsA(anything));

    expect(await db.isFyNonceUsed(p.nonceHex), isFalse);
    expect(await yearsCount(), 0);
    expect(await db.fyTrustedFloor(), isNull);
  });

  test('a year for another start date is refused as wrongYear, nothing written',
      () async {
    final p = _payload(fyStart: DateTime(2041, 1, 1));
    await expectLater(
      activate(p,
          start: DateTime(2042, 1, 1),
          end: DateTime(2042, 12, 31),
          name: 'السنة المالية 2041 غلط'),
      throwsA(isA<FiscalYearActivationRefused>()
          .having((e) => e.failure, 'failure', FyActivationFailure.wrongYear)
          .having((e) => e.message, 'message', contains('2041-01-01'))),
    );
    expect(await db.isFyNonceUsed(p.nonceHex), isFalse);
    expect(await markerRows(), 0);
    expect(await auditRows(), isEmpty);
    expect(await db.fyTrustedFloor(), isNull);
  });

  test('the year start compares by day: a start with a time of day is the same',
      () async {
    final p = _payload();
    final id = await activate(p,
        start: DateTime(2041, 1, 1, 13, 45), end: DateTime(2041, 12, 31));
    expect(id, greaterThan(0));
  });

  test('the marker is INSERTED, never replaced: a clash that appears after '
      'the read still ends as alreadyUsed with no year', () async {
    final p = _payload();
    await expectLater(
      activate(
        p,
        // Another device wins the race between our read and our insert.
        afterUsedCheck: () async {
          await db.into(db.settings).insert(SettingsCompanion.insert(
                key: fyUsedKey(p.nonceHex),
                value: const Value('{"userName":"other"}'),
              ));
        },
      ),
      throwsA(isA<FiscalYearActivationRefused>().having(
          (e) => e.failure, 'failure', FyActivationFailure.alreadyUsed)),
    );
    expect(await yearsCount(), 0);
    expect(await auditRows(), isEmpty);
  });

  test('nested transaction: the inner createFiscalYear joins the outer one and '
      'an outer failure undoes the whole activation', () async {
    final p = _payload();
    await expectLater(
      db.transaction(() async {
        await activate(p);
        // Inside the outer transaction everything is visible...
        expect(await db.isFyNonceUsed(p.nonceHex), isTrue);
        expect(await yearsCount(), 1);
        throw StateError('outer failure');
      }),
      throwsA(isA<StateError>()),
    );
    // ...and after the outer rollback nothing is left.
    expect(await db.isFyNonceUsed(p.nonceHex), isFalse);
    expect(await yearsCount(), 0);
    expect(await auditRows(), isEmpty);
    expect(await db.fyTrustedFloor(), isNull);
  });

  test('the trusted floor only goes up', () async {
    final late = _payload(
        nonce: 1, issuedAt: DateTime.utc(2040, 12, 25, 10));
    final early = _payload(
        nonce: 2,
        fyStart: DateTime(2043, 1, 1),
        issuedAt: DateTime.utc(2040, 12, 20, 10));

    await activate(late);
    expect(await db.fyTrustedFloor(), late.issuedAtUtc);

    await activate(early,
        start: DateTime(2043, 1, 1),
        end: DateTime(2043, 12, 31),
        name: 'السنة المالية 2043');
    expect(await db.fyTrustedFloor(), late.issuedAtUtc,
        reason: 'an older code must not lower the floor');
  });

  test('two codes for two years are independent', () async {
    final a = _payload(nonce: 11);
    final b = _payload(nonce: 12, fyStart: DateTime(2042, 1, 1));
    await activate(a);
    await activate(b,
        start: DateTime(2042, 1, 1),
        end: DateTime(2042, 12, 31),
        name: 'السنة المالية 2042');
    expect(await markerRows(), 2);
    expect(await auditRows(), hasLength(2));
  });

  test('fiscalYearStartingOn finds a visible year by its first day', () async {
    expect(await db.fiscalYearStartingOn(DateTime(2041, 1, 1)), isNull);
    await activate(_payload());
    expect(await db.fiscalYearStartingOn(DateTime(2041, 1, 1)), isNotNull);
    expect(await db.fiscalYearStartingOn(DateTime(2041, 1, 2)), isNull);
  });
}
