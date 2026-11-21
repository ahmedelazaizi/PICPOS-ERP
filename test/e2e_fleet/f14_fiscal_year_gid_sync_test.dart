// F14 - FISCAL-YEAR GLOBAL-ID SYNC (DEFECT-100 / analysis §1.4). The server
// used to omit `globalId` on /api/fiscal-years and `fiscalYearGlobalId` on
// /api/accounting-periods, so a local fiscal year that survives the first-sync
// wipe with a DIFFERENT local id made the periods either fail (unique month/
// year or FK) or attach to the wrong year. Periods must follow the year's
// global id, never the raw server id.
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:shelf/shelf.dart' as shelf;

import '../helpers/fleet_harness.dart';

const _kYearName = 'FY-ALPHA';
const _kLocalYearId = 77;
const _kLocalGid = 'local-only-gid-f14';

/// Rewrites the JSON body of the answer to [path] with [edit].
shelf.Middleware rewriteJson(
        String path, void Function(Map<String, dynamic> body) edit) =>
    (inner) => (req) async {
          final res = await inner(req);
          if (req.url.path != path) return res;
          final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
          edit(body);
          return shelf.Response(res.statusCode,
              body: jsonEncode(body),
              headers: {'content-type': 'application/json; charset=utf-8'});
        };

/// What a pre-fix server answers: no year gid, no period year gid.
shelf.Middleware legacyServerShim() => (inner) {
      final a = rewriteJson('api/fiscal-years', (b) {
        for (final y in b['fiscal_years'] as List) {
          (y as Map).remove('globalId');
        }
      })(inner);
      return rewriteJson('api/accounting-periods', (b) {
        for (final p in b['accounting_periods'] as List) {
          (p as Map).remove('fiscalYearGlobalId');
        }
      })(a);
    };

void main() {
  Fleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);

  late Fleet fleet;
  tearDown(() => fleet.dispose());

  /// Server year renamed so the client's first-sync wipe (LIKE 'السنة المالية %')
  /// does not remove the local look-alike. Returns the server year row.
  Future<FiscalYearData> renameServerYear() async {
    final m = fleet.main.db;
    final y = (await m.select(m.fiscalYears).get()).first;
    await (m.update(m.fiscalYears)..where((t) => t.id.equals(y.id)))
        .write(const FiscalYearsCompanion(name: Value(_kYearName)));
    return (await m.select(m.fiscalYears).get()).first;
  }

  /// Local (client) state: a decoy year taking the SERVER's year id, plus a
  /// same-name/same-dates year with another id + gid carrying 12 local periods.
  Future<void> seedClientConflict(FiscalYearData server) async {
    final c = fleet.cashier.db;
    final s = DateTime.fromMillisecondsSinceEpoch(
        (server.startDate.millisecondsSinceEpoch ~/ 1000) * 1000);
    final e = DateTime.fromMillisecondsSinceEpoch(
        (server.endDate.millisecondsSinceEpoch ~/ 1000) * 1000);
    await c.customStatement('DELETE FROM accounting_periods');
    await c.customStatement('DELETE FROM fiscal_years');
    await c.into(c.fiscalYears).insert(FiscalYearsCompanion.insert(
        id: Value(server.id),
        name: 'Decoy 1999',
        startDate: DateTime(1999),
        endDate: DateTime(1999, 12, 31)));
    await c.into(c.fiscalYears).insert(FiscalYearsCompanion.insert(
        id: const Value(_kLocalYearId),
        name: _kYearName,
        startDate: s,
        endDate: e,
        globalId: const Value(_kLocalGid)));
    final m = fleet.main.db;
    final sp = await m.select(m.accountingPeriods).get();
    var n = 0;
    for (final p in sp) {
      await c.into(c.accountingPeriods).insert(AccountingPeriodsCompanion.insert(
          id: Value(500 + n),
          fiscalYearId: _kLocalYearId,
          name: p.name,
          month: p.month,
          year: p.year,
          startDate: p.startDate,
          endDate: p.endDate,
          globalId: Value('local-period-f14-${n++}')));
    }
  }

  test('F14.1 a surviving local year with another id/gid is merged into the '
      "server's year; periods follow its global id (no orphan, no wrong link)",
      () async {
    fleet = await Fleet.startMain();
    final server = await renameServerYear();
    final serverPeriods = await fleet.main.db.select(fleet.main.db.accountingPeriods).get();
    expect(server.globalId, isNotNull, reason: 'server year has a gid');
    expect(serverPeriods, isNotEmpty);
    await seedClientConflict(server);

    final r = await fleet.installClient(fleet.cashier, 'cashier', kCashPw);
    expect(r.sync.ok, isTrue, reason: '${fleet.cashier.report}');

    final db = fleet.cashier.db;
    final years = await db.select(db.fiscalYears).get();
    final periods = await db.select(db.accountingPeriods).get();
    final same = years.where((y) => y.globalId == server.globalId).toList();
    expect(same, hasLength(1), reason: 'server year present exactly once');
    expect(years.where((y) => y.name.contains(_kYearName)), hasLength(1),
        reason: 'no duplicated year: ${years.map((y) => '${y.id}:${y.name}')}');
    expect(same.single.id, _kLocalYearId, reason: 'local row merged, id kept');
    expect(periods, hasLength(serverPeriods.length),
        reason: 'no duplicated / missing period');
    for (final p in periods) {
      expect(p.fiscalYearId, same.single.id,
          reason: 'period ${p.id} ${p.month}/${p.year} attached to the merged year');
    }
    final decoy = years.firstWhere((y) => y.name == 'Decoy 1999');
    expect(periods.any((p) => p.fiscalYearId == decoy.id), isFalse,
        reason: 'no period attached to the wrong year');
  });

  test('F14.2 an old server (no gid fields) keeps the legacy behaviour: the '
      'first sync still succeeds and periods are linked by id', () async {
    fleet = await Fleet.startMain(extraShim: legacyServerShim());
    final r = await fleet.installClient(fleet.cashier, 'cashier', kCashPw);
    expect(r.sync.ok, isTrue, reason: '${fleet.cashier.report}');
    final db = fleet.cashier.db;
    final years = await db.select(db.fiscalYears).get();
    final periods = await db.select(db.accountingPeriods).get();
    expect(years, isNotEmpty);
    expect(periods, isNotEmpty);
    final ids = years.map((y) => y.id).toSet();
    expect(periods.every((p) => ids.contains(p.fiscalYearId)), isTrue);
  });

  test('F14.3 a period whose fiscalYearGlobalId is unknown is skipped '
      '(SYNC-WARN), never orphaned, and never fails the sync', () async {
    fleet = await Fleet.startMain(
        extraShim: rewriteJson('api/accounting-periods', (b) {
      final l = b['accounting_periods'] as List;
      (l.first as Map)['fiscalYearGlobalId'] = 'no-such-year-gid';
    }));
    final r = await fleet.installClient(fleet.cashier, 'cashier', kCashPw);
    expect(r.sync.ok, isTrue, reason: '${fleet.cashier.report}');
    final db = fleet.cashier.db;
    final years = await db.select(db.fiscalYears).get();
    final periods = await db.select(db.accountingPeriods).get();
    final server = await fleet.main.db.select(fleet.main.db.accountingPeriods).get();
    final ids = years.map((y) => y.id).toSet();
    expect(periods.every((p) => ids.contains(p.fiscalYearId)), isTrue);
    expect(periods.length, server.length - 1, reason: 'only the unknown one skipped');
  });
}
