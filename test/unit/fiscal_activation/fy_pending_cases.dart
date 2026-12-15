// FYA-D / d7: the cases of the "pending activation" mark that run unchanged on
// in-memory SQLite (unit) and on a temporary PostgreSQL (integration_pg).
// Not a test file (no `_test` suffix): the two test files call
// [definePendingCases].
//
// Every case uses its own far-future calendar year (from [_nextYear]) so no
// case depends on another and the shared PostgreSQL needs no clean-up between
// cases. The device clock is never touched: a mark is aged by rewriting its
// stored creation instant, which is exactly what days passing do.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/license_claims.dart' show kEditionFull;
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_code.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_errors.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_markers.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_pending.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/fiscal_activation_store.dart';
import 'package:picpos_erp/data/database/fiscal_year_pending.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';

int _year = 2100;
int _nonce = 0x51000000;

/// A calendar year no other case uses; the next one is left free for the year a
/// close opens.
int nextYear() => _year += 3;

Future<int> autoYear(AppDatabase db, int y) => db.ensureAutoFiscalYear(
      name: 'السنة المالية $y',
      startDate: DateTime(y, 1, 1),
      endDate: DateTime(y, 12, 31, 23, 59, 59),
    );

Future<FiscalYearData> yearRow(AppDatabase db, int id) =>
    (db.select(db.fiscalYears)..where((f) => f.id.equals(id))).getSingle();

String _keyOf(FiscalYearData y) =>
    fyPendingKey(globalId: y.globalId, yearId: y.id);

/// Rewrites the creation instant of the mark of [yearId] to [age] ago.
Future<void> ageMark(AppDatabase db, int yearId, Duration age) async {
  final y = await yearRow(db, yearId);
  await db.setSetting(_keyOf(y),
      DateTime.now().toUtc().subtract(age).toIso8601String());
}

Future<void> clearFloor(AppDatabase db) => db.customStatement(
    "DELETE FROM settings WHERE key = '$kFyTrustedFloorKey'");

/// A balanced pair of balance-sheet lines (no cost-centre rule applies).
Future<List<JournalLine>> _lines(AppDatabase db) async {
  final rows = await (db.select(db.accounts)
        ..where((a) =>
            a.accountType.isIn(['asset', 'liability', 'equity']) &
            a.accountNature.equals('view').not())
        ..limit(2))
      .get();
  expect(rows.length, 2, reason: 'the seeded chart has two detail accounts');
  return [
    JournalLine(accountId: rows[0].id, debit: 10),
    JournalLine(accountId: rows[1].id, credit: 10),
  ];
}

/// A journal entry dated in [y]. `isAutoPosted: false` with no (or a manual)
/// reference type is a PURE MANUAL entry.
Future<int> je(
  AppDatabase db,
  int y, {
  bool auto = false,
  String? type,
  int month = 3,
}) async =>
    db.createJournalEntry(
      description: 'FYA-D $y ${type ?? 'manual'}',
      date: DateTime(y, month, 5),
      lines: await _lines(db),
      referenceType: type,
      isAutoPosted: auto,
    );

Matcher blockedBy() => throwsA(predicate(
    (e) => e.toString().contains(kFyPendingBlockedMessage),
    'refused with the pending-year message'));

FyActivationPayload payloadFor(int y, {int? nonce}) =>
    FyActivationPayload.forDates(
      machineId: '0123456789ABCDEF',
      fyStart: DateTime(y, 1, 1),
      issuedAtUtc: DateTime.utc(2040, 12, 20, 10),
      nonce: nonce ?? _nonce++,
    );

Future<int> activate(AppDatabase db, FyActivationPayload p, int userId,
        {Future<void> Function()? afterUsedCheck}) =>
    db.activatePendingFiscalYearWithCode(
      payload: p,
      codeFp: 'abcdef0123456789',
      userId: userId,
      userName: 'tester',
      afterUsedCheck: afterUsedCheck,
    );

void definePendingCases(
  String label,
  AppDatabase Function() getDb,
  int Function() getUserId,
) {
  AppDatabase db() => getDb();

  // PicPos builds default to Lite; the mark exists on the full edition only.
  setUp(() => EffectiveEdition.debugOverride = kEditionFull);
  tearDown(() => EffectiveEdition.debugOverride = null);

  group('$label: the pending mark', () {
    test('a second automatic year is marked pending, once, with the audit row',
        () async {
      final y = nextYear();
      final id = await autoYear(db(), y);
      final row = await yearRow(db(), id);

      final text = await db().getSettingValue(_keyOf(row));
      expect(text, isNotNull, reason: 'fy_activation.pending.<globalId> written');
      expect(_keyOf(row), startsWith('fy_activation.pending.'));
      expect(row.globalId, isNotNull);
      expect(_keyOf(row), endsWith(row.globalId!));
      final created = DateTime.parse(text!);
      expect(created.isUtc, isTrue, reason: 'the creation instant is UTC');
      expect(DateTime.now().toUtc().difference(created).inMinutes.abs(), lessThan(5));

      final logs = await (db().select(db().activityLogs)
            ..where((l) =>
                l.action.equals(kFyPendingLogAction) & l.entityId.equals(id)))
          .get();
      expect(logs, hasLength(1));
      expect(logs.single.entityType, 'fiscal_year');

      // Asking again changes nothing: no second mark, no second audit row.
      expect(await autoYear(db(), y), id);
      await db().markAutoFiscalYearPending(id);
      expect(await db().getSettingValue(_keyOf(row)), text);
      expect(
          await (db().select(db().activityLogs)
                ..where((l) =>
                    l.action.equals(kFyPendingLogAction) & l.entityId.equals(id)))
              .get(),
          hasLength(1));

      expect(
          (await db().pendingFiscalYears()).map((p) => p.yearId), contains(id));
    });

    test('the year a close opens is marked pending; the closed one is not',
        () async {
      final d = db();
      final y = nextYear();
      final closing = await d.into(d.fiscalYears).insert(
            FiscalYearsCompanion.insert(
              name: 'السنة المالية $y',
              startDate: DateTime(y, 1, 1),
              endDate: DateTime(y, 12, 31),
              globalId: Value('fyd-close-$y'),
            ),
          );
      await d.closeFiscalYear(closing, getUserId());

      final next = await (d.select(d.fiscalYears)
            ..where((f) => f.startDate.equals(DateTime(y + 1, 1, 1))))
          .getSingle();
      expect(await d.fiscalYearPendingSince(next), isNotNull);
      expect(await d.getSettingValue('${kFyPendingPrefix}fyd-close-$y'), isNull,
          reason: 'the year being closed carries no mark');
      expect(
          await (d.select(d.activityLogs)
                ..where((l) =>
                    l.action.equals(kFyPendingLogAction) &
                    l.entityId.equals(next.id)))
              .get(),
          hasLength(1));
    });

    test('Lite: no mark and no refusal', () async {
      EffectiveEdition.debugOverride = kEditionLite;
      final y = nextYear();
      final id = await autoYear(db(), y);
      expect(await db().fiscalYearPendingSince(await yearRow(db(), id)), isNull);
      expect(
          await (db().select(db().activityLogs)
                ..where((l) =>
                    l.action.equals(kFyPendingLogAction) & l.entityId.equals(id)))
              .get(),
          isEmpty);

      // Even a stale mark is ignored on Lite (it has no activation screen).
      EffectiveEdition.debugOverride = null;
      final id2 = await autoYear(db(), nextYear());
      await ageMark(db(), id2, const Duration(days: 90));
      EffectiveEdition.debugOverride = kEditionLite;
      final y2 = (await yearRow(db(), id2)).startDate.year;
      expect(await je(db(), y2), isPositive);
    });
  });

  group('$label: before and after the grace period', () {
    test('within the grace period nothing is refused', () async {
      final y = nextYear();
      final id = await autoYear(db(), y);
      await ageMark(db(), id, const Duration(days: kFyPendingGraceDays - 1));
      expect(await je(db(), y), isPositive);
      expect(await je(db(), y, month: 4), isPositive);
    });

    test('after the grace period a pure manual entry is refused, a draft too',
        () async {
      final y = nextYear();
      final id = await autoYear(db(), y);
      final draftBefore = await db().createDraftJournalEntry(
        description: 'draft made inside the grace period',
        date: DateTime(y, 3, 5),
        lines: await _lines(db()),
      );
      await ageMark(db(), id, const Duration(days: kFyPendingGraceDays + 1));

      await expectLater(je(db(), y), blockedBy());
      await expectLater(je(db(), y, type: 'daily'), blockedBy());
      await expectLater(je(db(), y, type: 'adjustment'), blockedBy());
      await expectLater(
        db().createDraftJournalEntry(
          description: 'draft after the grace period',
          date: DateTime(y, 3, 6),
          lines: await _lines(db()),
        ),
        blockedBy(),
      );
      // Approving a manual draft posts it: refused as well.
      await expectLater(
          db().approveJournalEntry(draftBefore, getUserId()), blockedBy());
      expect(
        (await (db().select(db().journalEntries)
                  ..where((e) => e.id.equals(draftBefore)))
                .getSingle())
            .isPosted,
        isFalse,
      );
    });

    test('after the grace period the closing of a period is refused',
        () async {
      final d = db();
      final y = nextYear();
      final id = await autoYear(d, y);
      await d.generatePeriodsForYear(id, DateTime(y, 1, 1), DateTime(y, 12, 31));
      final periods = await (d.select(d.accountingPeriods)
            ..where((p) => p.fiscalYearId.equals(id))
            ..orderBy([(p) => OrderingTerm.asc(p.month)]))
          .get();
      expect(periods, hasLength(12));

      // Inside the grace period the period closes.
      await d.closeAccountingPeriod(periods[0].id, getUserId());
      expect(
          (await (d.select(d.accountingPeriods)
                    ..where((p) => p.id.equals(periods[0].id)))
                  .getSingle())
              .isClosed,
          isTrue);

      await ageMark(d, id, const Duration(days: kFyPendingGraceDays + 1));
      await expectLater(
          d.closeAccountingPeriod(periods[1].id, getUserId()), blockedBy());
      expect(
          (await (d.select(d.accountingPeriods)
                    ..where((p) => p.id.equals(periods[1].id)))
                  .getSingle())
              .isClosed,
          isFalse);
    });

    test('selling, buying, vouchers, returns and every automatic posting keep '
        'working on the same pending year', () async {
      final y = nextYear();
      final id = await autoYear(db(), y);
      await ageMark(db(), id, const Duration(days: kFyPendingGraceDays + 20));
      await expectLater(je(db(), y), blockedBy(), reason: 'manual is refused');

      var month = 1;
      for (final c in const <({bool auto, String type})>[
        (auto: true, type: 'sale'),
        (auto: true, type: 'sales_invoice'),
        (auto: true, type: 'purchase'),
        (auto: true, type: 'sales_return'),
        (auto: true, type: 'purchase_return'),
        (auto: true, type: 'fiscal_close'),
        (auto: false, type: 'receipt_voucher'),
        (auto: false, type: 'payment_voucher'),
        (auto: false, type: 'purchase_return'),
        (auto: false, type: 'return_cancel'),
      ]) {
        expect(await je(db(), y, auto: c.auto, type: c.type, month: month),
            isPositive,
            reason: '${c.type} auto=${c.auto} must pass');
        month = month % 12 + 1;
      }
    });

    test('another year is never affected: an activated or ordinary year '
        'keeps its manual entries and period closes', () async {
      final d = db();
      final pendingY = nextYear();
      final pendingId = await autoYear(d, pendingY);
      await ageMark(d, pendingId, const Duration(days: 400));

      // An ordinary year: created by hand (not marked).
      final ordinaryY = nextYear();
      final ordinaryId = await d.createFiscalYear(
        name: 'السنة المالية $ordinaryY',
        startDate: DateTime(ordinaryY, 1, 1),
        endDate: DateTime(ordinaryY, 12, 31),
      );
      expect(await d.fiscalYearPendingSince(await yearRow(d, ordinaryId)), isNull);
      expect(await je(d, ordinaryY), isPositive);
      await d.generatePeriodsForYear(
          ordinaryId, DateTime(ordinaryY, 1, 1), DateTime(ordinaryY, 12, 31));
      final p = await (d.select(d.accountingPeriods)
            ..where((x) => x.fiscalYearId.equals(ordinaryId))
            ..orderBy([(x) => OrderingTerm.asc(x.month)])
            ..limit(1))
          .getSingle();
      // (Chronological-order rules may still refuse it on a busy database;
      // what matters is that the pending-year reason is not the one given.)
      expect(await d.periodChangeBlockReason(p.id, reopen: false),
          isNot(kFyPendingBlockedMessage));

      // The pending year of the same database is still refused.
      await expectLater(je(d, pendingY), blockedBy());
    });

    test('the clock: the grace deadline itself is inside, one second later is '
        'out', () async {
      final d = db();
      final id = await autoYear(d, nextYear());
      final y = await yearRow(d, id);
      final created = (await d.fiscalYearPendingSince(y))!;
      final deadline = fyPendingDeadline(created);
      expect(await d.fiscalYearPendingBlockReason(y, nowUtc: deadline), isNull);
      expect(
          await d.fiscalYearPendingBlockReason(y,
              nowUtc: deadline.add(const Duration(seconds: 1))),
          kFyPendingBlockedMessage);
    });

    test('the clock: a device clock turned back gives no extra days once a '
        'later activation raised the trusted floor', () async {
      final d = db();
      await clearFloor(d);
      final id = await autoYear(d, nextYear());
      final y = await yearRow(d, id);
      final created = (await d.fiscalYearPendingSince(y))!;
      final turnedBack = created.subtract(const Duration(days: 3));

      // No floor: a clock turned back before the creation is inside the grace.
      expect(await d.fiscalYearPendingBlockReason(y, nowUtc: turnedBack), isNull);

      // A floor 31 days after the creation (a code issued then and accepted):
      // the turned-back clock is lifted to the floor, so the year is refused.
      await d.setSetting(kFyTrustedFloorKey,
          created.add(const Duration(days: 31)).toIso8601String());
      expect(await d.fiscalYearPendingBlockReason(y, nowUtc: turnedBack),
          kFyPendingBlockedMessage);

      // A floor inside the grace does not refuse early.
      await d.setSetting(kFyTrustedFloorKey,
          created.add(const Duration(days: 10)).toIso8601String());
      expect(await d.fiscalYearPendingBlockReason(y, nowUtc: turnedBack), isNull);
      await clearFloor(d);
    });
  });

  group('$label: activating a pending year', () {
    test('removes the mark, writes the used-marker and the audit row, raises '
        'the floor, and the year is no longer refused', () async {
      final d = db();
      await clearFloor(d);
      final y = nextYear();
      final id = await autoYear(d, y);
      await ageMark(d, id, const Duration(days: kFyPendingGraceDays + 5));
      await expectLater(je(d, y), blockedBy());

      final p = payloadFor(y);
      final yearId = await activate(d, p, getUserId());

      expect(yearId, id, reason: 'no year was created; the pending one is it');
      expect(await d.fiscalYearPendingSince(await yearRow(d, id)), isNull,
          reason: 'the pending mark is deleted');
      final marker = (await d.fyUsedMarker(p.nonceHex))!;
      expect(marker.yearId, id);
      expect(marker.fyStart, '$y-01-01');
      final audit = await (d.select(d.activityLogs)
            ..where((l) =>
                l.action.equals('fiscal_year_activated') & l.entityId.equals(id)))
          .get();
      expect(audit, hasLength(1));
      expect(audit.single.newValue, contains(p.nonceHex));
      expect(await d.fyTrustedFloor(), p.issuedAtUtc);
      expect((await d.pendingFiscalYears()).map((e) => e.yearId), isNot(contains(id)));

      // Manual entries work again, and so does the period close.
      expect(await je(d, y), isPositive);
      await clearFloor(d);
    });

    test('the used code cannot activate again; a code for a day with no '
        'pending year is refused and burns nothing', () async {
      final d = db();
      final y = nextYear();
      final id = await autoYear(d, y);
      final p = payloadFor(y);
      await activate(d, p, getUserId());
      await expectLater(
        activate(d, p, getUserId()),
        throwsA(isA<FiscalYearActivationRefused>()
            .having((e) => e.failure, 'failure', FyActivationFailure.alreadyUsed)),
      );

      // A year that is not pending (an ordinary one) and one that does not exist.
      final other = nextYear();
      await d.createFiscalYear(
        name: 'السنة المالية $other',
        startDate: DateTime(other, 1, 1),
        endDate: DateTime(other, 12, 31),
      );
      for (final day in [other, nextYear()]) {
        final q = payloadFor(day);
        await expectLater(
          activate(d, q, getUserId()),
          throwsA(isA<FiscalYearActivationRefused>().having(
              (e) => e.failure, 'failure', FyActivationFailure.noPendingYear)),
        );
        expect(await d.isFyNonceUsed(q.nonceHex), isFalse,
            reason: 'a refused activation does not burn the code');
      }
      expect(id, isPositive);
    });

    test('all or nothing: a failure inside the transaction leaves the mark and '
        'burns no code', () async {
      final d = db();
      final y = nextYear();
      final id = await autoYear(d, y);
      final p = payloadFor(y);
      await expectLater(
        activate(d, p, getUserId(), afterUsedCheck: () async => throw StateError('boom')),
        throwsStateError,
      );
      expect(await d.fiscalYearPendingSince(await yearRow(d, id)), isNotNull,
          reason: 'the mark is still there');
      expect(await d.isFyNonceUsed(p.nonceHex), isFalse);
      expect(
          await (d.select(d.activityLogs)
                ..where((l) =>
                    l.action.equals('fiscal_year_activated') &
                    l.entityId.equals(id)))
              .get(),
          isEmpty);
      // The same code still works afterwards.
      expect(await activate(d, p, getUserId()), id);
    });
  });
}
