// FIX-H (1): a cheque voucher written while the main is down keeps being a cheque
// when the outbox replays it. Real main over HTTP (SQLite, then PostgreSQL), the
// production interceptor and worker, numbers read from the main's ledger.
// Fleet and PgFleet have the same calls and no common type.
// ignore_for_file: avoid_dynamic_calls
@Timeout(Duration(minutes: 8))
library;

import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/server_proxy.dart';

import '../helpers/fleet_harness.dart';
import '../http_e2e/pg_fleet.dart' show PgFleet;

const _codes = [
  PermissionCodes.treasuryReceiptsCreate,
  PermissionCodes.treasuryPaymentsCreate,
  PermissionCodes.posExpense,
  PermissionCodes.posShiftOpen,
  PermissionCodes.commercialPapersManage,
];

/// [fleet] is a [Fleet] or a [PgFleet]: the two share the calls made here.
Future<void> _scenario(dynamic fleet) async {
  final AppDatabase main = fleet.main.db as AppDatabase;
  await Fleet.grantPermissions(main, 'كاشير', _codes);
  await main.insertParty(PartiesCompanion.insert(
      name: 'عميل الشيك',
      isCustomer: const Value(true),
      creditLimit: const Value(100000),
      globalId: const Value('fixh-customer')));
  await main.insertParty(PartiesCompanion.insert(
      name: 'مورد الشيك',
      isCustomer: const Value(false),
      isSupplier: const Value(true),
      globalId: const Value('fixh-supplier')));
  final FleetDevice d = fleet.cashier as FleetDevice;
  expect((await fleet.installClient(d, 'cashier', kCashPw)).ok, isTrue,
      reason: '${d.report}');
  await fleet.login(d, 'cashier', kCashPw);

  Future<int> party(String gid) async => (await (d.db.select(d.db.parties)
            ..where((p) => p.globalId.equals(gid)))
          .getSingle())
      .id;
  final customer = await party('fixh-customer');
  final supplier = await party('fixh-supplier');
  final drawer = (await d.db.getDefaultSafeByType('cash'))!.id;

  Future<Map<String, double>> ledger() async {
    final codes = {
      for (final a in await main.select(main.accounts).get()) a.id: a.code
    };
    final net = <String, double>{};
    for (final l in await main.select(main.journalEntryLines).get()) {
      // A party's own sub-account (`1121-00002`) counts under its parent.
      final code = codes[l.accountId]!.split('-').first;
      net[code] = (net[code] ?? 0) + l.debit - l.credit;
    }
    return net;
  }

  Future<Map<String, double>> safes() async => {
        for (final s in await main.select(main.safes).get())
          '${s.id}': s.balance
      };
  Future<int> safeRows() async =>
      (await main.select(main.safeTransactions).get()).length;
  Future<List<(String, double)>> papers() async => [
        for (final p in await main.select(main.commercialPapers).get())
          (p.direction, p.amount)
      ]..sort((a, b) => a.$1.compareTo(b.$1));
  Map<String, double> delta(Map<String, double> a, Map<String, double> b) => {
        for (final k in {...a.keys, ...b.keys})
          if (((b[k] ?? 0) - (a[k] ?? 0)).abs() > 0.0005)
            k: double.parse(((b[k] ?? 0) - (a[k] ?? 0)).toStringAsFixed(3))
      };

  final ledgerBefore = await ledger();
  final safesBefore = await safes();
  final safeRowsBefore = await safeRows();

  await fleet.mainDown();
  await fleet.login(d, 'cashier', kCashPw);

  Future<void> cheque(String direction, int partyId, double amount) async {
    await ClientWriteInterceptor.createCommercialPaper(
      paperNumber: 'CHQ-$direction',
      type: 'cheque',
      direction: direction,
      partyId: partyId,
      amount: amount,
      issueDate: DateTime.now(),
      dueDate: DateTime.now().add(const Duration(days: 30)),
      bankName: 'البنك العربي',
      globalId: 'fixh-paper-$direction',
    );
  }

  await ClientWriteInterceptor.createReceipt(
      amount: 125.375,
      category: 'customer_payment',
      partyId: customer,
      safeId: drawer,
      userId: SyncInterceptor.currentUserId,
      globalId: 'fixh-receipt',
      paperType: 'cheque');
  await cheque('received', customer, 125.375);
  await ClientWriteInterceptor.createExpense(
      amount: 80.125,
      category: 'supplier_payment',
      partyId: supplier,
      safeId: drawer,
      userId: SyncInterceptor.currentUserId,
      globalId: 'fixh-expense',
      paperType: 'cheque');
  await cheque('issued', supplier, 80.125);
  final queued = [
    for (final o in await d.db.getAllSyncItems())
      if (o.status != 'synced') o.targetTable
  ];
  expect(queued,
      ['receipts', 'commercial_papers', 'expenses', 'commercial_papers']);

  await fleet.mainUp();
  await ServerProxy.instance.ensureSession();
  await fleet.startWorker(d);
  await fleet.drain(d);

  Future<void> check(String when) async {
    final got = delta(ledgerBefore, await ledger());
    final safesGot = delta(safesBefore, await safes());
    final newSafeRows = await safeRows() - safeRowsBefore;
    // ignore: avoid_print
    print('FIXH $when ledger=$got safes=$safesGot safeRows=$newSafeRows '
        'papers=${await papers()}');
    expect(got, {
      '1123': 125.375, // notes receivable
      '1121': -125.375, // customers
      '2111': 80.125, // suppliers
      '2113': -80.125, // notes payable
    });
    expect(safesGot, isEmpty, reason: 'no safe moves for a deferred cheque');
    expect(newSafeRows, 0);
    expect(await papers(), [('issued', 80.125), ('received', 125.375)]);
  }

  final left = [
    for (final o in await d.db.getAllSyncItems())
      if (o.status != 'synced') '${o.targetTable}:${o.status}:${o.lastError}'
  ];
  expect(left, isEmpty);
  await check('replayed');

  // The answer was lost: the same rows leave a second time.
  await d.db.customStatement("UPDATE sync_outbox SET status = 'pending'");
  await fleet.drain(d);
  await check('resent');
}

void main() {
  group('SQLite main', () {
    Fleet? fleet;
    setUpAll(() {
      Fleet.bindEnvironment();
      HttpOverrides.global = null;
    });
    tearDown(() async => fleet?.dispose());
    test('offline cheque vouchers reach the books as notes, not cash',
        () async => _scenario(fleet = await Fleet.startMain()));
  });

  group('PostgreSQL main', () {
    PgFleet? fleet;
    setUpAll(() {
      PgFleet.bindEnvironment();
      HttpOverrides.global = null;
    });
    tearDown(() async => fleet?.dispose());
    test('offline cheque vouchers reach the books as notes, not cash',
        () async => _scenario(fleet = await PgFleet.startMain()),
        tags: ['needs_postgres']);
  });
}
