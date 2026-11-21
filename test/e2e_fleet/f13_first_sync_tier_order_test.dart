// F13 - FIRST-SYNC TIER ORDER (DEFECT-100). The first sync of a fresh client
// wipes its seeded fiscal year + periods, then pulls fiscal years and
// accounting periods. Periods carry an FK to the year, so they must never be
// written before the years. A slow `/api/fiscal-years` answer makes the old
// same-tier race deterministic (SqliteException 787 on accounting_periods).
@Timeout(Duration(minutes: 4))
library;

import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Selectable, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:shelf/shelf.dart' as shelf;

import '../helpers/fleet_harness.dart';

/// Delays the answer of every request whose path is in [delays].
shelf.Middleware delayPaths(Map<String, Duration> delays) =>
    (inner) => (req) async {
          final d = delays[req.url.path];
          if (d != null) await Future<void>.delayed(d);
          return inner(req);
        };

void main() {
  Fleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);

  late Fleet fleet;
  tearDown(() => fleet.dispose());

  test('F13.1 a slow /api/fiscal-years never makes the first sync fail on '
      'accounting_periods (FK 787)', () async {
    fleet = await Fleet.startMain(
        extraShim: delayPaths(
            {'api/fiscal-years': const Duration(milliseconds: 300)}));
    final r = await fleet.installClient(fleet.cashier, 'cashier', kCashPw);
    expect(r.sync.ok, isTrue, reason: '${fleet.cashier.report}');
    expect(r.ok, isTrue, reason: '$r');
    final db = fleet.cashier.db;
    final years = await db.select(db.fiscalYears).get();
    final periods = await db.select(db.accountingPeriods).get();
    expect(years, isNotEmpty);
    expect(periods, isNotEmpty);
    final yearIds = years.map((y) => y.id).toSet();
    expect(periods.every((p) => yearIds.contains(p.fiscalYearId)), isTrue,
        reason: 'no orphan period');
  });

  // Same-tier parent/child pairs (FK enforced on the client): a slow parent
  // endpoint must never make the child table's first sync fail.
  for (final c in <({String id, String parent})>[
    (id: 'F13.2', parent: 'api/branches'),
    (id: 'F13.3', parent: 'api/products'),
  ]) {
    test('${c.id} a slow /${c.parent} never fails the first sync of its '
        'dependent tables (FK 787)', () async {
      fleet = await Fleet.startMain(
          extraShim: delayPaths({c.parent: const Duration(milliseconds: 400)}));
      // Children whose parent row does NOT exist on a fresh client yet.
      final m = fleet.main.db;
      final b3 = await m.into(m.branches).insert(
          BranchesCompanion.insert(name: 'Branch 3', code: const Value('B3')));
      final whId = await m.into(m.warehouses).insert(WarehousesCompanion.insert(
          name: 'WH of B3', branchId: Value(b3)));
      final safeId = await m.into(m.safes).insert(
          SafesCompanion.insert(name: 'Safe of B3', branchId: Value(b3)));
      final pId = await m.insertProduct(ProductsCompanion.insert(
          code: 'F13-P', name: 'F13 product', salePrice: const Value(5.0)));
      await m.into(m.productBarcodes).insert(
          ProductBarcodesCompanion.insert(productId: pId, barcode: 'F13-BC-1'));
      await m.into(m.productUnits).insert(
          ProductUnitsCompanion.insert(productId: pId, unitName: 'carton'));

      final r = await fleet.installClient(fleet.cashier, 'cashier', kCashPw);
      expect(r.sync.ok, isTrue, reason: '${fleet.cashier.report}');
      expect(r.ok, isTrue, reason: '$r');
      // The test only means something if the children really reached the
      // client (not filtered out by branch scoping).
      final d = fleet.cashier.db;
      Future<bool> has(Selectable<Object?> q) async => (await q.get()).isNotEmpty;
      expect(await has(d.select(d.warehouses)..where((w) => w.id.equals(whId))),
          isTrue, reason: 'warehouse reached the client');
      expect(await has(d.select(d.safes)..where((s) => s.id.equals(safeId))),
          isTrue, reason: 'safe reached the client');
      expect(await has(d.select(d.productBarcodes)..where((b) => b.productId.equals(pId))),
          isTrue, reason: 'barcode reached the client');
      expect(await has(d.select(d.productUnits)..where((u) => u.productId.equals(pId))),
          isTrue, reason: 'unit reached the client');
    });
  }
}
