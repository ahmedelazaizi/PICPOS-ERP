// J14: trial build limits seen by a thin client (phone) over HTTP on PG.
// The SERVER enforces: the 51st invoice from the phone is refused with 402
// `trial_limit_reached` and an Arabic message; nothing is written; activation
// lifts the limit.
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 15))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/trial/trial_policy.dart';
import 'package:picpos_erp/core/trial/trial_state.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';

import 'http_dsl.dart';
import 'pg_fleet.dart';

import '../helpers/shift_drawer_fixture.dart';

void main() {
  PgFleet.bindEnvironment();
  late PgFleet fleet;
  late LanDevice phone;
  late int terminalId;
  var sequence = 0;
  const shift = 'phone-trial-shift';

  setUpAll(() async {
    HttpOverrides.global = null;
    fleet = await PgFleet.startMain(shim: false);
    await giveTill(fleet.serverDb, fleet.userIds['cashier']!);
    phone = LanDevice(fleet.main.overHttp(fleet.base), 'phone-trial-http');
    final offer = await fleet.main.issue(kind: 'pos', branchId: fleet.branch1);
    expect((await phone.pair(offer.code, kind: 'pos', branchId: fleet.branch1)).status, 200);
    expect((await phone.login('cashier', kCashPw)).status, 200);
    final boot = await phone.get('/api/m1/pos/bootstrap');
    expect(boot.status, 200, reason: '$boot');
    terminalId = (boot.json['policy'] as Map)['terminalId'] as int;
    final opened = await phone.transport('POST', '/api/m1/pos/shifts/open',
      {...phone.headers(), 'x-idempotency-key': 'phone-trial-shift-open'},
      jsonEncode({'globalId': shift, 'openingBalance': 0}));
    expect(opened.status, 201, reason: '$opened');
    TrialState.enforcementEnabled = true;
    TrialState.isActivatedCached = false;
    TrialState.activePolicy = TrialPolicy.defaultTrial;
  });
  tearDownAll(() async {
    TrialState.enforcementEnabled = false;
    TrialState.isActivatedCached = false;
    TrialState.activePolicy = TrialPolicy.defaultTrial;
    await phone.dispose();
    await fleet.dispose();
  });
  setUp(ApiRateLimiter.reset);

  Future<ApiResp> sale() {
    final n = ++sequence;
    return phone.transport('POST', '/api/m1/pos/sales', {
      ...phone.headers(), 'x-idempotency-key': 'phone-trial-sale-$n',
    }, jsonEncode({
      'globalId': 'phone-trial-sale-$n', 'invoiceNumber': 'B1-T$terminalId-TRL-$n',
      'terminalId': terminalId, 'shiftGlobalId': shift,
      'subtotal': 100, 'discount': 0, 'tax': 0, 'total': 100,
      'paid': 100, 'paymentMethod': 'cash',
      'cashAmount': 100, 'cashSafeId': fleet.cashSafeId,
      'bankAmount': 0, 'bankSafeId': fleet.bankSafeId,
      'clickAmount': 0, 'clickSafeId': fleet.bankSafeId,
      'paymentParts': [{'method': 'cash', 'amount': 100, 'safeId': fleet.cashSafeId}],
      'items': [{'productId': fleet.productA, 'quantity': 1, 'unitPrice': 100,
        'discount': 0, 'taxRate': 0, 'taxAmount': 0, 'total': 100, 'quantityInBase': 1}],
    }));
  }

  test('J14.1 the 51st invoice from a phone is refused by the server (402); '
      'activation lifts it', () async {
    var used = (await fleet.main.db.trialUsage()).invoices;
    while (used < 50) {
      final r = await sale();
      expect(r.status, 200, reason: '#$used: $r');
      used = (await fleet.main.db.trialUsage()).invoices;
    }
    expect(used, 50);
    final before = await fleet.count('sales_invoices');
    final refused = await sale();
    expect(refused.status, 402, reason: '$refused');
    expect(refused.json['code'], 'trial_limit_reached');
    expect(refused.json['kind'], 'invoices');
    expect(refused.json['limit'], 50);
    expect(refused.json['error'], 'trial_limit_reached');
    expect('${refused.json['message']}', contains('نسخة تجريبية'));
    expect(await fleet.count('sales_invoices'), before, reason: 'nothing written');

    // A valid activation lifts the limit (counters come from the DB, the flag
    // from the signed licence check).
    TrialState.isActivatedCached = true;
    TrialState.activePolicy = TrialPolicy.fullVersion;
    final lifted = await sale();
    expect(lifted.status, 200, reason: '$lifted');
    expect(await fleet.count('sales_invoices'), before + 1);
    await fleet.checkInvariants(ctx: 'trial limits');
  });
}
