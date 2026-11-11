// T2: phone count -> desktop approval list -> review -> recount / approve, all
// through the repository the desktop screen uses (same WhCountService as the
// phone API; no accounting duplicated).
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/cycle_count_repository_impl.dart';

import '../helpers/wh_api_harness.dart';

void main() {
  late WhHarness h;
  late CycleCountRepositoryImpl repo;
  late int rice, milk, taskId;

  setUp(() async {
    h = await WhHarness.create();
    repo = CycleCountRepositoryImpl(h.db);
    rice = await h.product('RICE', cost: 10);
    milk = await h.product('MILK', cost: 4);
    await h.db.adjustStock(productId: rice, warehouseId: h.a1, quantity: 10, type: 'purchase', unitCost: 10);
    await h.db.adjustStock(productId: milk, warehouseId: h.a1, quantity: 5, type: 'purchase', unitCost: 4);
    final plan = await h.db.into(h.db.cycleCountPlans).insert(CycleCountPlansCompanion.insert(name: 'W', warehouseId: h.a1));
    taskId = await h.db.generateCycleCountTask(planId: plan, warehouseId: h.a1, productsPerTask: 20);
  });
  tearDown(() => h.dispose());

  Future<void> count(int user, String doc, Map<int, String> qty) async {
    final e = await h.call('POST', '/api/m1/wh/counts/$taskId/entries', user: user, body: {
      'globalId': doc,
      'entries': [for (final x in qty.entries) {'lineGlobalId': 'l-$doc-${x.key}', 'productId': x.key, 'quantity': x.value}],
    });
    expect(e.status, 200, reason: e.text);
    final s = await h.call('POST', '/api/m1/wh/counts/$taskId/submit', user: user, body: {'globalId': doc});
    expect(s.status, 200, reason: s.text);
  }

  test('nothing submitted -> empty pending list', () async {
    expect(await repo.getPendingPhoneCounts(h.manager), isEmpty);
  });

  test('pending list: counter, warehouse, lines, variance quantity and value', () async {
    await count(h.clerk, 'doc-count-0001', {rice: '8', milk: '6'});
    final list = await repo.getPendingPhoneCounts(h.manager);
    expect(list, hasLength(1));
    final s = list.single;
    expect(s.taskId, taskId);
    expect(s.warehouseName, 'A-main');
    expect(s.counterNames, ['U clerk']);
    expect(s.lineCount, 2);
    expect(s.varianceQty, closeTo(-1, 1e-9)); // -2 rice + 1 milk
    expect(s.varianceValue, closeTo(-2 * 10 + 1 * 4, 1e-9)); // -16
    expect(s.absVarianceValue, closeTo(24, 1e-9));
    expect(s.recountNeeded, isTrue);
    expect(s.readyForApproval, isFalse);
  });

  test('review: expected / counted / variance / cost value per line', () async {
    await count(h.clerk, 'doc-count-0001', {rice: '8', milk: '5'});
    final r = await repo.getPhoneCountReview(h.manager, taskId);
    final rows = {for (final l in r.lines) l.productId: l};
    expect(rows[rice]!.expected, 10);
    expect(rows[rice]!.counted, 8);
    expect(rows[rice]!.variance, -2);
    expect(rows[rice]!.varianceValue, -20);
    expect(rows[milk]!.variance, 0);
  });

  test('permission: without stock_adjust_approve the list, review and recount are refused', () async {
    await count(h.clerk, 'doc-count-0001', {rice: '10', milk: '5'});
    for (final call in [
      () => repo.getPendingPhoneCounts(h.clerk2),
      () => repo.getPhoneCountReview(h.clerk2, taskId),
      () => repo.requestPhoneRecount(h.clerk2, taskId),
    ]) {
      await expectLater(call(), throwsA(isA<CycleCountRefused>().having((e) => e.code, 'code', 'permission_denied')));
    }
  });

  test('blind rule: a counter who holds the approve permission cannot read the review', () async {
    await count(h.supervisor, 'doc-count-0001', {rice: '10', milk: '5'});
    await expectLater(repo.getPhoneCountReview(h.supervisor, taskId),
        throwsA(isA<CycleCountRefused>().having((e) => e.code, 'code', 'self_approval')));
  });

  test('recount retires the pass, the task reopens for another counter, then approve posts once', () async {
    await count(h.clerk, 'doc-count-0001', {rice: '8', milk: '5'});
    expect(await repo.requestPhoneRecount(h.manager, taskId, reason: 'check shelf B'), 1);
    expect(await repo.getPendingPhoneCounts(h.manager), isEmpty, reason: 'nothing submitted any more');
    // the first counter does not get it again; another does
    expect((await h.call('GET', '/api/m1/wh/counts/tasks', user: h.clerk)).json['tasks'], isEmpty);
    expect(((await h.call('GET', '/api/m1/wh/counts/tasks', user: h.clerk2)).json['tasks'] as List), hasLength(1));

    await count(h.clerk2, 'doc-count-0002', {rice: '10', milk: '5'}); // the recount matches the system
    final p = (await repo.getPendingPhoneCounts(h.manager)).single;
    expect(p.recountNeeded, isFalse);
    expect(p.readyForApproval, isTrue);
    expect(p.counterNames, ['U clerk2'], reason: 'the retired pass is gone');

    await expectLater(repo.finalizeCycleCountTask(taskId, approverUserId: h.clerk2), throwsA(isA<CycleCountRefused>()));
    await repo.finalizeCycleCountTask(taskId, approverUserId: h.manager);
    expect(await h.stock(rice, h.a1), 10);
    expect(await repo.getPendingPhoneCounts(h.manager), isEmpty);
  });

  test('two differing passes: approve posts the second count once; a second approval is refused', () async {
    await count(h.clerk, 'doc-count-0001', {rice: '8', milk: '5'});
    await count(h.clerk2, 'doc-count-0002', {rice: '9', milk: '5'});
    final p = (await repo.getPendingPhoneCounts(h.manager)).single;
    expect(p.readyForApproval, isTrue);
    expect(p.counterNames, hasLength(2));
    await repo.finalizeCycleCountTask(taskId, approverUserId: h.manager);
    expect(await h.stock(rice, h.a1), 9);
    expect(await repo.getPendingPhoneCounts(h.manager), isEmpty);
    await repo.finalizeCycleCountTask(taskId, approverUserId: h.admin); // idempotent no-op (DAO guard)
    expect(await h.stock(rice, h.a1), 9, reason: 'no double posting');
    final n = await h.db.customSelect("SELECT COUNT(*) AS n FROM stock_movements WHERE movement_type = 'cycle_count'").getSingle();
    expect(n.data['n'], 1);
  });

  test('a count that has to be recounted cannot be approved from the desktop', () async {
    await count(h.clerk, 'doc-count-0001', {rice: '8', milk: '5'});
    await expectLater(repo.finalizeCycleCountTask(taskId, approverUserId: h.manager),
        throwsA(isA<CycleCountRefused>().having((e) => e.code, 'code', 'recount_required')));
    expect(await h.stock(rice, h.a1), 10);
  });

  test('phone sees its own count state: submitted -> recounting -> approved, never a quantity', () async {
    Future<String?> stateOf() async {
      final r = await h.call('GET', '/api/m1/wh/counts/mine', user: h.clerk);
      expect(r.status, 200, reason: r.text);
      expect(r.text, isNot(contains('expected')));
      expect(r.text, isNot(contains('variance')));
      expect(r.text, isNot(contains('"quantity"')));
      final l = (r.json['counts'] as List).cast<Map>();
      return l.isEmpty ? null : l.first['state'] as String;
    }

    expect(await stateOf(), isNull);
    await count(h.clerk, 'doc-count-0001', {rice: '8', milk: '5'});
    expect(await stateOf(), 'submitted');
    await repo.requestPhoneRecount(h.manager, taskId);
    expect(await stateOf(), 'recounting');
    await count(h.clerk2, 'doc-count-0002', {rice: '10', milk: '5'});
    await repo.finalizeCycleCountTask(taskId, approverUserId: h.manager);
    expect(await stateOf(), 'recounting', reason: 'the retired pass stays retired; only the second counter\'s pass is approved');
    final r2 = await h.call('GET', '/api/m1/wh/counts/mine', user: h.clerk2);
    expect(((r2.json['counts'] as List).first as Map)['state'], 'approved');
    // another device's branch: nothing leaks
    final other = await h.call('GET', '/api/m1/wh/counts/mine', user: h.clerk2, device: 'wh-B');
    expect(other.status == 200 ? other.json['counts'] : <Object>[], isEmpty);
  });

  test('phone view stays blind: counter task list and submit answer carry no quantities', () async {
    final tasks = await h.call('GET', '/api/m1/wh/counts/tasks', user: h.clerk);
    expect(tasks.text, isNot(contains('expected')));
    expect(tasks.text, isNot(contains('variance')));
    final e = await h.call('POST', '/api/m1/wh/counts/$taskId/entries', user: h.clerk, body: {
      'globalId': 'doc-count-0001',
      'entries': [for (final p in [rice, milk]) {'lineGlobalId': 'l-x-$p', 'productId': p, 'quantity': '1'}],
    });
    final s = await h.call('POST', '/api/m1/wh/counts/$taskId/submit', user: h.clerk, body: {'globalId': 'doc-count-0001'});
    expect(e.text + s.text, isNot(contains('variance')));
    expect(e.text + s.text, isNot(contains('expected')));
  });
}
