@Tags(['postgres'])
library;

import 'package:test/test.dart';

import 'support/con_q_fixture.dart';
import 'support/harness.dart';
import 'support/signed_command.dart';

/// CON-Q (design admin_tabs §5.1 R-B): `GET /manage/snapshots?history=1`
/// returns every stored `as_of_day` row of `kpi.today`/`profit.today`
/// (≤ 35 days), `kinds` + `branch` mandatory, `canRead` applied per row, and
/// every row stays exactly as the desktop signed it.
void main() {
  late Harness h;
  late ConQFixture f;
  late Map<String, String> deskA, deskB;

  setUp(() async {
    h = await Harness.start();
    f = ConQFixture(h);
    deskA = await f.desktop();
    await f.addCompanyB();
    deskB = await f.desktop(ConQFixture.companyBGid);
  });
  tearDown(() async => h.stop());

  // Whole milliseconds: the cloud stores `as_of` as epoch ms.
  final now = DateTime.fromMillisecondsSinceEpoch(
    DateTime.now().millisecondsSinceEpoch,
    isUtc: true,
  );
  String at(int daysAgo) => now.subtract(Duration(days: daysAgo)).toIso8601String();
  String dayOf(int daysAgo) => at(daysAgo).substring(0, 10);

  Map<String, Object?> item(
    String kind,
    String scope,
    int daysAgo, {
    String? marker,
  }) => {
    'kind': kind,
    'scope': scope,
    'asOf': at(daysAgo),
    'payload': {'kind': kind, 'scope': scope, 'asOf': at(daysAgo), 'netSales': marker ?? 'd$daysAgo'},
    'signature': fakeSignature(daysAgo + 1),
  };

  Future<void> push(Map<String, String> desk, List<Map<String, Object?>> items) async {
    final (st, b) = await h.call('POST', '/desktop/snapshots', headers: desk, body: {'items': items});
    expect(st, 200, reason: '$b');
  }

  Future<(int, Map<String, dynamic>)> read(Map<String, String> s, String q) =>
      h.call('GET', '/manage/snapshots$q', headers: s);

  List<Map> rows(Map<String, dynamic> b) => (b['items'] as List).cast<Map>();

  group('history=1', () {
    test('returns every stored day, oldest first, rows exactly as signed', () async {
      final s = await f.phone(deskA, 'sh-1', 'sh1');
      await push(deskA, [
        for (final d in [0, 1, 2]) item('kpi.today', 'branch:2', d),
        for (final d in [0, 1]) item('profit.today', 'branch:2', d),
        item('kpi.today', 'branch:3', 0, marker: 'OTHER-BRANCH'),
        item('kpi.today', 'all', 0, marker: 'ALL-SCOPE'),
        item('cash.position', 'branch:2', 0, marker: 'NOT-DAILY'),
      ]);

      final (st, b) = await read(s, '?history=1&kinds=kpi.today&branch=2');
      expect(st, 200, reason: '$b');
      final r = rows(b);
      expect([for (final x in r) x['payload']['netSales']], ['d2', 'd1', 'd0']);
      expect([for (final x in r) x['day']], [dayOf(2), dayOf(1), dayOf(0)]);
      expect([for (final x in r) x['asOf']], [at(2), at(1), at(0)]);
      expect([for (final x in r) x['signature']], [fakeSignature(3), fakeSignature(2), fakeSignature(1)]);
      expect(r.every((x) => x['kind'] == 'kpi.today' && x['scope'] == 'branch:2'), isTrue);
      expect(b['serverTime'], isA<int>());
      expect((b['desktop'] as Map).containsKey('lastSeenAt'), isTrue);

      // Both daily kinds at once: kind then day order.
      final (st2, b2) = await read(s, '?history=1&kinds=kpi.today,profit.today&branch=2');
      expect(st2, 200, reason: '$b2');
      expect([for (final x in rows(b2)) '${x['kind']}/${x['day']}'], [
        'kpi.today/${dayOf(2)}',
        'kpi.today/${dayOf(1)}',
        'kpi.today/${dayOf(0)}',
        'profit.today/${dayOf(1)}',
        'profit.today/${dayOf(0)}',
      ]);
    });

    test('without history the read still returns only the latest row per kind+scope', () async {
      final s = await f.phone(deskA, 'sh-2', 'sh2');
      await push(deskA, [for (final d in [0, 1, 2]) item('kpi.today', 'branch:2', d)]);
      final (st, b) = await read(s, '?kinds=kpi.today&branch=2');
      expect(st, 200, reason: '$b');
      expect(rows(b).length, 1);
      expect(rows(b).single['payload']['netSales'], 'd0');
      expect(rows(b).single.containsKey('day'), isFalse);
    });

    test('history without kinds or branch (or with bad ones) is 400', () async {
      final s = await f.phone(deskA, 'sh-3', 'sh3');
      await push(deskA, [item('kpi.today', 'branch:2', 0)]);
      for (final q in [
        '?history=1',
        '?history=1&branch=2',
        '?history=1&kinds=kpi.today',
        '?history=1&kinds=&branch=2',
        '?history=1&kinds=kpi.today&branch=',
        '?history=1&kinds=kpi.today&branch=abc',
        '?history=1&kinds=cash.position&branch=2',
        '?history=1&kinds=kpi.today,cash.position&branch=2',
      ]) {
        final (st, b) = await read(s, q);
        expect(st, 400, reason: '$q $b');
      }
    });

    test('a row the user may not read is not returned (per row canRead)', () async {
      // No dashboard_profit: kpi rows yes, profit rows never.
      final noProfit = await f.phone(
        deskA,
        'sh-4',
        'sh4',
        permissions: ['mobile_admin_access', 'dashboard_sales_today'],
      );
      await push(deskA, [
        for (final d in [0, 1]) item('kpi.today', 'branch:2', d),
        for (final d in [0, 1]) item('profit.today', 'branch:2', d, marker: 'PROFIT-SECRET'),
      ]);
      final (st, b) = await read(noProfit, '?history=1&kinds=kpi.today,profit.today&branch=2');
      expect(st, 200, reason: '$b');
      expect({for (final x in rows(b)) x['kind']}, {'kpi.today'});
      expect('$b', isNot(contains('PROFIT-SECRET')));
      final (_, only) = await read(noProfit, '?history=1&kinds=profit.today&branch=2');
      expect(rows(only), isEmpty);
    });

    test('a branch-restricted user gets only branches in scope', () async {
      final b2 = await f.phone(deskA, 'sh-5', 'sh5', branchScope: [2]);
      await push(deskA, [
        for (final d in [0, 1]) item('kpi.today', 'branch:2', d),
        for (final d in [0, 1]) item('kpi.today', 'branch:3', d, marker: 'BRANCH3-SECRET'),
      ]);
      final (st, ok) = await read(b2, '?history=1&kinds=kpi.today&branch=2');
      expect(st, 200, reason: '$ok');
      expect(rows(ok).length, 2);
      final (st3, no) = await read(b2, '?history=1&kinds=kpi.today&branch=3');
      expect(st3, 200, reason: '$no');
      expect(rows(no), isEmpty);
      expect('$no', isNot(contains('BRANCH3-SECRET')));
    });

    test('another company rows are never returned', () async {
      final sa = await f.phone(deskA, 'sh-6', 'sh6');
      await push(deskA, [item('kpi.today', 'branch:2', 0, marker: 'A-ONLY')]);
      await push(deskB, [for (final d in [0, 1, 2]) item('kpi.today', 'branch:2', d, marker: 'B-ONLY')]);
      final (st, b) = await read(sa, '?history=1&kinds=kpi.today&branch=2');
      expect(st, 200, reason: '$b');
      expect(rows(b).map((x) => x['payload']['netSales']), ['A-ONLY']);
    });

    test('branch=all: an unrestricted user gets the signed `all` rows, branch:N unaffected', () async {
      final s = await f.phone(deskA, 'sh-8', 'sh8');
      await push(deskA, [
        for (final d in [0, 1, 2]) item('kpi.today', 'all', d, marker: 'all$d'),
        for (final d in [0, 1]) item('profit.today', 'all', d, marker: 'p$d'),
        item('kpi.today', 'branch:2', 0, marker: 'B2'),
      ]);
      final (st, b) = await read(s, '?history=1&kinds=kpi.today&branch=all');
      expect(st, 200, reason: '$b');
      expect([for (final x in rows(b)) x['payload']['netSales']], ['all2', 'all1', 'all0']);
      expect(rows(b).every((x) => x['scope'] == 'all' && x['kind'] == 'kpi.today'), isTrue);
      expect([for (final x in rows(b)) x['day']], [dayOf(2), dayOf(1), dayOf(0)]);
      expect([for (final x in rows(b)) x['signature']], [fakeSignature(3), fakeSignature(2), fakeSignature(1)]);

      final (st2, b2) = await read(s, '?history=1&kinds=kpi.today,profit.today&branch=all');
      expect(st2, 200, reason: '$b2');
      expect(rows(b2).length, 5);

      final (st3, b3) = await read(s, '?history=1&kinds=kpi.today&branch=2');
      expect(st3, 200, reason: '$b3');
      expect([for (final x in rows(b3)) x['payload']['netSales']], ['B2']);
    });

    test('branch=all: a branch-restricted user gets no `all` rows (canRead), nor other branches', () async {
      final r = await f.phone(deskA, 'sh-9', 'sh9', branchScope: [2]);
      await push(deskA, [
        for (final d in [0, 1]) item('kpi.today', 'all', d, marker: 'ALL-SECRET'),
        item('kpi.today', 'branch:2', 0, marker: 'B2'),
        item('kpi.today', 'branch:3', 0, marker: 'B3-SECRET'),
      ]);
      final (st, b) = await read(r, '?history=1&kinds=kpi.today&branch=all');
      expect(st, 200, reason: '$b');
      expect(rows(b), isEmpty);
      expect('$b', isNot(contains('ALL-SECRET')));
      final (_, b2) = await read(r, '?history=1&kinds=kpi.today&branch=2');
      expect(rows(b2).length, 1);
      final (_, b3) = await read(r, '?history=1&kinds=kpi.today&branch=3');
      expect(rows(b3), isEmpty);
    });

    test('branch=all without dashboard_profit hides profit rows; bad branch values are 400', () async {
      final s = await f.phone(
        deskA,
        'sh-10',
        'sh10',
        permissions: ['mobile_admin_access', 'dashboard_sales_today'],
      );
      await push(deskA, [item('profit.today', 'all', 0, marker: 'PROFIT-ALL')]);
      final (st, b) = await read(s, '?history=1&kinds=profit.today&branch=all');
      expect(st, 200, reason: '$b');
      expect(rows(b), isEmpty);
      for (final q in [
        '?history=1&kinds=kpi.today&branch=abc',
        '?history=1&kinds=kpi.today&branch=ALL',
        '?history=1&kinds=kpi.today&branch=all2',
        '?history=1&kinds=kpi.today&branch=branch:2',
        '?history=1&branch=all',
        '?history=1&kinds=cash.position&branch=all',
        '?kinds=kpi.today&branch=all', // `all` is a history-only value
      ]) {
        final (c, r) = await read(s, q);
        expect(c, 400, reason: '$q $r');
      }
    });

    test('invalid session is 401', () async {
      final s = await f.phone(deskA, 'sh-7', 'sh7');
      final (st, b) = await read({...s, 'x-session-token': 'garbage'}, '?history=1&kinds=kpi.today&branch=2');
      expect(st, 401, reason: '$b');
    });
  });
}
