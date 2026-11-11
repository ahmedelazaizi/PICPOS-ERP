// T1 (owner: "PO created, not visible in the app"): GET /api/m1/wh/po explains
// with COUNTS why an order is not on this phone. No order data, no cost.
import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart';

import '../helpers/wh_api_harness.dart';

void main() {
  late WhHarness h;
  late int rice;

  setUp(() async {
    h = await WhHarness.create();
    rice = await h.product('RICE');
  });
  tearDown(() => h.dispose());

  Future<Map<String, dynamic>> diag(int user, {String device = 'wh-A'}) async {
    final r = await h.call('GET', '/api/m1/wh/po', user: user, device: device);
    expect(r.status, 200);
    expect(r.text.toLowerCase(), isNot(contains('cost')));
    return (r.json['diagnostics'] as Map).cast<String, dynamic>();
  }

  test('draft orders of the scope are counted, not listed', () async {
    await h.purchaseOrder(h.a1, {rice: 1}, status: 'draft');
    await h.purchaseOrder(h.a2, {rice: 1}, status: 'draft');
    final live = await h.purchaseOrder(h.a1, {rice: 2});
    final r = await h.call('GET', '/api/m1/wh/po', user: h.clerk);
    expect((r.json['orders'] as List).map((o) => (o as Map)['id']), [live]);
    final d = (r.json['diagnostics'] as Map);
    expect(d['hiddenDraft'], 2);
    expect(d['hiddenOtherWarehouse'], 0);
    expect(d['scopeBranchId'], h.branchA);
    expect(d['scopeBranchName'], 'A');
    expect(d['scopeWarehouseCount'], 2);
  });

  test('open order of a warehouse the user cannot access in the same branch is counted', () async {
    await h.purchaseOrder(h.a2, {rice: 1});
    await (h.db.delete(h.db.userWarehouseAccess)
          ..where((x) => x.userId.equals(h.clerk) & x.warehouseId.equals(h.a2)))
        .go();
    final d = await diag(h.clerk);
    expect(d['hiddenOtherWarehouse'], 1);
    expect(d['scopeWarehouseCount'], 1);
  });

  test('open order of another branch is counted separately', () async {
    await h.purchaseOrder(h.b1, {rice: 1});
    final d = await diag(h.clerk);
    expect(d['hiddenOtherBranch'], 1);
    expect(d['hiddenOtherWarehouse'], 0);
    expect(d['hiddenDraft'], 0);
  });

  test('a user not allowed into the device branch sees an empty scope', () async {
    await h.purchaseOrder(h.a1, {rice: 1}, status: 'draft');
    await (h.db.delete(h.db.userBranchAccess)..where((x) => x.userId.equals(h.clerk))).go();
    final r = await h.call('GET', '/api/m1/wh/po', user: h.clerk);
    expect(r.status, 200);
    expect(r.json['orders'], isEmpty);
    final d = (r.json['diagnostics'] as Map);
    expect(d['scopeWarehouseCount'], 0);
    expect(d['hiddenDraft'], 0);
  });

  test('no warehouse row in the device branch -> scopeWarehouseCount 0', () async {
    final empty = await h.db.into(h.db.branches).insert(BranchesCompanion.insert(name: 'Empty', code: const Value('EEE')));
    await h.db.into(h.db.userBranchAccess).insert(UserBranchAccessCompanion.insert(userId: h.clerk, branchId: empty));
    await h.pairPhone('wh-E', empty);
    final d = await diag(h.clerk, device: 'wh-E');
    expect(d['scopeWarehouseCount'], 0);
    expect(d['scopeBranchName'], 'Empty');
  });
}
