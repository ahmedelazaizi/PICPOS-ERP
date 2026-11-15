// J0 (DEFECT probe): a freshly paired device must complete its first full sync
// WITHOUT the harness shim that scopes /api/user-branch-access (FLEET-2).
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:io' show HttpOverrides;

import 'package:flutter_test/flutter_test.dart';

import 'pg_fleet.dart';

void main() {
  PgFleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);
  test('J0 first install of a device completes (no shim): pairing -> first full sync', () async {
    final f = await PgFleet.startMain(shim: false);
    final rep = await f.installClient(f.cashier, 'cashier', kCashPw);
    await f.dispose();
    expect(rep.ok, isTrue, reason: '$rep');
  });
}
