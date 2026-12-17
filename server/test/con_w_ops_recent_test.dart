@Tags(['postgres'])
library;

import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:test/test.dart';

import 'support/con_q_fixture.dart';
import 'support/harness.dart';

/// CON-W (contract ops_recent_contract.md): the office pushes the signed
/// `ops.recent` snapshot ("latest operations"), gated by the EXISTING
/// `dashboard_sales_today` code, latest row only (never a daily kind).
void main() {
  late Harness h;
  late ConQFixture f;
  late Map<String, String> desk;

  setUp(() async {
    h = await Harness.start();
    f = ConQFixture(h);
    desk = await f.desktop();
  });
  tearDown(() async => h.stop());

  const kind = 'ops.recent';
  final now = DateTime.fromMillisecondsSinceEpoch(
    DateTime.now().millisecondsSinceEpoch,
    isUtc: true,
  );

  Map<String, Object?> row(int i) => {
    'key': 'sale:$i',
    'type': 'sale',
    'at': now.millisecondsSinceEpoch - i * 1000,
    'branchId': 1,
    'user': 'Ahmed',
    'ref': 'INV-$i',
    'amount': '12.750',
    'status': 'completed',
    'note': null,
  };

  Map<String, Object?> item(
    String scope, {
    String k = kind,
    int minutesAgo = 0,
    String marker = 'm0',
    int rows = 1,
  }) {
    final asOf = now.subtract(Duration(minutes: minutesAgo)).toIso8601String();
    return {
      'kind': k,
      'scope': scope,
      'asOf': asOf,
      'payload': {
        'kind': k,
        'scope': scope,
        'asOf': asOf,
        'limit': 50,
        'marker': marker,
        'rows': [for (var i = 0; i < rows; i++) row(i)],
      },
      'signature': 'ed25519:AAAA',
    };
  }

  Future<(int, Map<String, dynamic>)> push(List<Map<String, Object?>> items) =>
      h.call('POST', '/desktop/snapshots', headers: desk, body: {'items': items});

  Future<List<Map>> read(Map<String, String> s, [String q = '?kinds=$kind']) async {
    final (st, b) = await h.call('GET', '/manage/snapshots$q', headers: s);
    expect(st, 200, reason: '$b');
    return (b['items'] as List).cast<Map>();
  }

  test('the kind is registered under the existing sales code and is not daily', () {
    expect(AdminService.kindCodes[kind], ['dashboard_sales_today']);
    expect(AdminService.dailyKinds.contains(kind), isFalse);
  });

  test('the desktop pushes all + branch:1 (50 rows each) and the cloud accepts it', () async {
    final (st, b) = await push([item('all', rows: 50), item('branch:1', rows: 50)]);
    expect(st, 200, reason: '$b');
    expect(b['stored'], 2);
  });

  test('50 rows for 20 branches plus all stay under the request limits', () async {
    final items = [
      item('all', rows: 50),
      for (var i = 1; i <= 20; i++) item('branch:$i', rows: 50),
    ];
    final (st, b) = await push(items);
    expect(st, 200, reason: '$b');
    expect(b['stored'], 21);
  });

  test('an unrestricted user with dashboard_sales_today reads all and a branch', () async {
    final s = await f.phone(desk, 'ow-1', 'ow1');
    await push([item('all', marker: 'ALL'), item('branch:1', marker: 'B1')]);
    final r = await read(s);
    expect({for (final x in r) x['scope']: x['payload']['marker']}, {'all': 'ALL', 'branch:1': 'B1'});
    expect((await read(s, '?kinds=$kind&branch=1')).single['scope'], 'branch:1');
    expect(r.every((x) => (x['payload']['rows'] as List).first['key'] == 'sale:0'), isTrue);
  });

  test('a user restricted to branch 2 reads neither all nor branch:1, but branch:2', () async {
    final s = await f.phone(desk, 'ow-2', 'ow2', branchScope: [2]);
    await push([
      item('all', marker: 'ALL-SECRET'),
      item('branch:1', marker: 'B1-SECRET'),
      item('branch:2', marker: 'B2'),
    ]);
    final r = await read(s);
    expect([for (final x in r) x['scope']], ['branch:2']);
    expect('$r', isNot(contains('SECRET')));
  });

  test('a user without dashboard_sales_today never reads it', () async {
    final s = await f.phone(
      desk,
      'ow-3',
      'ow3',
      permissions: ['mobile_admin_access', 'dashboard_profit', 'reports_view', 'treasury_view'],
    );
    await push([item('all', marker: 'HIDDEN'), item('branch:1', marker: 'HIDDEN')]);
    expect(await read(s), isEmpty);
    expect(await read(s, '?kinds=$kind&branch=1'), isEmpty);
    expect(await read(s, ''), isEmpty);
  });

  test('only the latest snapshot per scope is returned, not the log', () async {
    final s = await f.phone(desk, 'ow-4', 'ow4');
    await push([item('all', minutesAgo: 10, marker: 'old')]);
    await push([item('all', minutesAgo: 5, marker: 'mid')]);
    await push([item('all', minutesAgo: 0, marker: 'new')]);
    // An older snapshot arriving late must not displace the newer one.
    await push([item('all', minutesAgo: 20, marker: 'late-old')]);
    final r = await read(s);
    expect(r.length, 1);
    expect(r.single['payload']['marker'], 'new');
    expect(r.single.containsKey('day'), isFalse);
    final stored = await h.db.query("SELECT COUNT(*) FROM snapshots WHERE kind=@k", {'k': kind});
    expect(stored.first[0], 1);
  });

  test('history of ops.recent is refused (not a daily kind)', () async {
    final s = await f.phone(desk, 'ow-5', 'ow5');
    await push([item('branch:1')]);
    final (st, b) = await h.call(
      'GET',
      '/manage/snapshots?history=1&kinds=$kind&branch=1',
      headers: s,
    );
    expect(st, 400, reason: '$b');
  });

  test('another unknown kind is still rejected (whitelist intact) and rejects the whole request', () async {
    final (st, b) = await push([item('all'), item('all', k: 'ops.recent2'), item('all', k: 'ops')]);
    expect(st, 400, reason: '$b');
    expect('$b', contains('unknown_snapshot_kind'));
    final (st2, b2) = await push([item('all', k: 'ops.other')]);
    expect(st2, 400, reason: '$b2');
  });
}
