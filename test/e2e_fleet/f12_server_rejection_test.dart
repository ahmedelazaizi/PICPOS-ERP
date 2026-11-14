// F12 - a DEFINITIVE server rejection is not an outage (DEFECT-030).
//
// The cashier holds no `pos_payment_credit` (the stock role grants none; the
// owner decides later). Selling on credit is therefore refused by the main with
// 403 `permission_denied:pos_payment_credit`. Through the REAL write
// interceptor the refusal must reach the caller as a typed error — NOT be
// parked in the offline outbox as if the main were down — and the main must
// hold no invoice. A real outage must still queue; an already-queued item the
// main later refuses must dead-letter with the main's reason.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io' show HttpOverrides;

import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/repositories/sale_permission_gate.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';

import '../helpers/fleet_harness.dart';

void main() {
  Fleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);

  late Fleet fleet;
  setUp(() async => fleet = await Fleet.build(
      cashierCredit: false, accountant: false, mirror: false));
  tearDown(() => fleet.dispose());

  Future<int?> creditSale(String no, {double total = 50, double paid = 20}) =>
      fleet.sell(fleet.cashier,
          invoiceNo: no,
          globalId: 'gid-$no',
          total: total,
          paid: paid,
          onCredit: true,
          username: 'cashier');

  Future<List<SyncOutboxItem>> cashierOutbox() =>
      fleet.cashier.db.select(fleet.cashier.db.syncOutbox).get();

  test('F12.1 the main refuses a credit sale (403): typed error with the '
      'permission code, NOT queued, no invoice on the main or the cashier',
      () async {
    expect(await fleet.login(fleet.cashier, 'cashier', kCashPw), isNotNull);

    ServerRejectedException? rejected;
    try {
      await creditSale('F12-1');
    } on ServerRejectedException catch (e) {
      rejected = e;
    }
    expect(rejected, isNotNull,
        reason: 'the rejection must reach the caller, not vanish into the outbox');
    expect(rejected!.statusCode, 403);
    expect(rejected.code, 'permission_denied');
    expect(rejected.permission, 'pos_payment_credit');
    expect(permissionDeniedCodeOf(rejected.message), 'pos_payment_credit',
        reason: 'the POS manager-approval retry flow parses this exact shape');

    expect(await cashierOutbox(), isEmpty,
        reason: 'a rejected write is never stored as accepted / retried forever');
    expect(await fleet.main.db.select(fleet.main.db.salesInvoices).get(), isEmpty,
        reason: 'nothing was written on the main');
    expect(await fleet.cashier.db.select(fleet.cashier.db.salesInvoices).get(),
        isEmpty,
        reason: 'and no local invoice');
  });

  test('F12.2 dispatchWrite(surfaceRejection) aborts the caller before its '
      'local write when the main refuses', () async {
    await fleet.login(fleet.cashier, 'cashier', kCashPw);
    var localWritten = false;
    await expectLater(() async {
      await ClientWriteInterceptor.dispatchWrite(
        () => creditSale('F12-2'),
        tag: 'F12',
        surfaceRejection: true,
      );
      localWritten = true; // the orchestrator's local persistence step
    }(), throwsA(isA<ServerRejectedException>()));
    expect(localWritten, isFalse);
    expect(await cashierOutbox(), isEmpty);
  });

  test('F12.3 a real outage still queues offline (offline-first intact)',
      () async {
    await fleet.login(fleet.cashier, 'cashier', kCashPw);
    await fleet.mainDown();
    expect(await creditSale('F12-3'), isNull, reason: 'queued, no server id');
    final rows = await cashierOutbox();
    expect(rows.where((o) => o.status == 'pending'), hasLength(1));
    expect(rows.single.payload, contains('gid-F12-3'));
  });

  test('F12.4 an item queued while offline and refused by the main on replay '
      'goes to dead-letter with the main\'s reason (no endless retry)',
      () async {
    await fleet.login(fleet.cashier, 'cashier', kCashPw);
    await fleet.startWorker(fleet.cashier);
    await fleet.mainDown();
    // an offline sign-in holds only the proof; the worker mints the session
    // token on reconnection (same sequence as F3.4)
    await fleet.login(fleet.cashier, 'cashier', kCashPw);
    expect(await creditSale('F12-4'), isNull);
    await fleet.mainUp();
    await fleet.drain(fleet.cashier);

    final rows = await cashierOutbox();
    expect(rows, hasLength(1));
    expect(rows.single.status, 'dead_letter',
        reason: 'a definitive 403 on replay is terminal');
    expect(rows.single.lastError, contains('permission_denied:pos_payment_credit'));
    expect(rows.single.attempts, lessThanOrEqualTo(1),
        reason: 'dead-lettered at once, not after 10 attempts');
    expect(await fleet.main.db.select(fleet.main.db.salesInvoices).get(), isEmpty);
  });
}
