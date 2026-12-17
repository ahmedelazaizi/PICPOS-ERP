@Tags(['postgres'])
library;

import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:test/test.dart';

import 'support/con_q_fixture.dart';
import 'support/harness.dart';
import 'support/signed_command.dart';

/// CON-AA. (1) Gross profit is guarded by `dashboard_profit`: it lives only in
/// `profit.*`, so a user with the sales code but not the profit code never
/// receives it in any snapshot. (2) Defect 374: the office-local `day` inside
/// a signed daily payload becomes `as_of_day` when it is strict and plausible.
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

  final now = DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch, isUtc: true);
  String dayAt(int offsetDays) => now.add(Duration(days: offsetDays)).toIso8601String().substring(0, 10);

  Map<String, Object?> item(
    String kind,
    String scope,
    Map<String, Object?> data, {
    DateTime? asOf,
    int seed = 1,
  }) {
    final at = (asOf ?? now).toIso8601String();
    return {
      'kind': kind,
      'scope': scope,
      'asOf': at,
      'payload': {'kind': kind, 'scope': scope, 'asOf': at, ...data},
      'signature': fakeSignature(seed),
    };
  }

  Future<void> push(List<Map<String, Object?>> items) async {
    final (st, b) = await h.call('POST', '/desktop/snapshots', headers: desk, body: {'items': items});
    expect(st, 200, reason: '$b');
  }

  Future<List<Map>> read(Map<String, String> s, String q) async {
    final (st, b) = await h.call('GET', '/manage/snapshots$q', headers: s);
    expect(st, 200, reason: '$b');
    return (b['items'] as List).cast<Map>();
  }

  group('grossProfit is guarded by dashboard_profit', () {
    // The office signs this shape: no grossProfit in kpi.*, it is in profit.*.
    List<Map<String, Object?>> officeShape() => [
      for (final scope in ['all', 'branch:2']) ...[
        item('kpi.today', scope, {'netSales': '5.000', 'invoiceCount': 1, 'returns': '0.000'}),
        item('kpi.month', scope, {'netSales': '9.000', 'invoiceCount': 2, 'returns': '0.000'}),
        item('profit.today', scope, {'netProfit': '2.000', 'grossProfit': 'GP-SECRET-T'}),
        item('profit.month', scope, {'netProfit': '3.000', 'grossProfit': 'GP-SECRET-M'}),
      ],
    ];

    test('sales-only user never receives grossProfit in any snapshot or history', () async {
      final s = await f.phone(
        desk,
        'aa-1',
        'aa1',
        permissions: ['mobile_admin_access', 'dashboard_sales_today'],
      );
      await push(officeShape());
      final all = await read(s, '');
      expect({for (final x in all) x['kind']}, {'kpi.today', 'kpi.month'});
      expect('$all', isNot(contains('grossProfit')));
      expect('$all', isNot(contains('GP-SECRET')));
      for (final q in [
        '?history=1&kinds=kpi.today,profit.today&branch=2',
        '?history=1&kinds=kpi.today,profit.today&branch=all',
      ]) {
        final hist = await read(s, q);
        expect(hist, isNotEmpty);
        expect('$hist', isNot(contains('grossProfit')), reason: q);
      }
    });

    test('owner of both codes gets grossProfit from profit.* only', () async {
      final s = await f.phone(desk, 'aa-2', 'aa2');
      await push(officeShape());
      final all = await read(s, '');
      for (final x in all) {
        final has = (x['payload'] as Map).containsKey('grossProfit');
        expect(has, (x['kind'] as String).startsWith('profit.'), reason: '${x['kind']}/${x['scope']}');
      }
      expect({for (final x in all) x['kind']}, containsAll(['profit.today', 'profit.month']));
    });

    test('profit-only user (no sales code) gets no kpi.* row', () async {
      final s = await f.phone(
        desk,
        'aa-3',
        'aa3',
        permissions: ['mobile_admin_access', 'dashboard_profit'],
      );
      await push(officeShape());
      expect({for (final x in await read(s, '')) x['kind']}, {'profit.today', 'profit.month'});
    });
  });

  group('payload day becomes as_of_day (defect 374)', () {
    Future<List<Map>> stored(Map<String, String> s) =>
        read(s, '?history=1&kinds=kpi.today,profit.today&branch=all');

    test('a valid local day is used for both daily kinds, even a day ahead of UTC', () async {
      final s = await f.phone(desk, 'aa-4', 'aa4');
      await push([
        item('kpi.today', 'all', {'netSales': '1.000', 'day': dayAt(1)}),
        item('profit.today', 'all', {'netProfit': '1.000', 'day': dayAt(1)}),
      ]);
      expect([for (final x in await stored(s)) '${x['kind']}/${x['day']}'], [
        'kpi.today/${dayAt(1)}',
        'profit.today/${dayAt(1)}',
      ]);
    });

    test('two pushes of the same local day share one row; the payload stays as signed', () async {
      final s = await f.phone(desk, 'aa-5', 'aa5');
      await push([
        item('kpi.today', 'all', {'netSales': '1.000', 'day': dayAt(1)}, asOf: now.subtract(const Duration(hours: 1))),
        item('kpi.today', 'all', {'netSales': '2.000', 'day': dayAt(1)}),
      ]);
      final rows = await stored(s);
      expect(rows.length, 1);
      expect((rows.single['payload'] as Map)['netSales'], '2.000');
      expect((rows.single['payload'] as Map)['day'], dayAt(1));
    });

    test('absent, malformed, impossible or far days fall back to the UTC day of asOf', () async {
      final s = await f.phone(desk, 'aa-6', 'aa6');
      final bad = <Object?>[
        null,
        '',
        'garbage',
        '2026-13-01',
        '2026-02-30',
        '${dayAt(0)} ',
        '${dayAt(0)}T00:00:00Z',
        dayAt(0).replaceAll('-', '/'),
        '٢٠٢٦-٠١-٠١',
        20260101,
        dayAt(3),
        dayAt(-3),
        '1999-01-01',
        '9999-12-31',
      ];
      for (final (i, d) in bad.indexed) {
        await h.db.query('DELETE FROM snapshots');
        await push([
          item('kpi.today', 'all', {'netSales': '1.000', if (d != null) 'day': d}, seed: i + 1),
        ]);
        expect([for (final x in await stored(s)) x['day']], [dayAt(0)], reason: 'day=$d');
      }
    });

    test('a day near the receive time but far from the asOf is ignored', () async {
      final s = await f.phone(desk, 'aa-7', 'aa7');
      final old = now.subtract(const Duration(days: 10));
      await push([item('kpi.today', 'all', {'netSales': '1.000', 'day': dayAt(0)}, asOf: old)]);
      final rows = await stored(s);
      expect([for (final x in rows) x['day']], [old.toIso8601String().substring(0, 10)]);
    });

    test('non-daily kinds keep the latest key whatever the payload day says', () async {
      await push([item('kpi.month', 'all', {'netSales': '1.000', 'day': dayAt(1)})]);
      final r = await h.db.query("SELECT as_of_day FROM snapshots WHERE kind='kpi.month'");
      expect(r.single[0], 'latest');
    });
  });

  group('officeDay (pure)', () {
    final recv = DateTime.utc(2026, 12, 17, 23, 30);
    final asOf = DateTime.utc(2026, 12, 17, 23, 22);
    test('accepts the local day a day ahead, rejects drift beyond two days', () {
      expect(AdminService.officeDay({'day': '2026-12-18'}, asOf, recv), '2026-12-18');
      expect(AdminService.officeDay({'day': '2026-12-15'}, asOf, recv), '2026-12-15');
      expect(AdminService.officeDay({'day': '2026-12-20'}, asOf, recv), '2026-12-17');
      expect(AdminService.officeDay({'day': '2026-12-14'}, asOf, recv), '2026-12-17');
      expect(AdminService.officeDay({}, asOf, recv), '2026-12-17');
    });
  });
}
