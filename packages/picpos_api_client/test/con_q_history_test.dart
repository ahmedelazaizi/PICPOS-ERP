// CON-Q: ManageClient.commandHistory / snapshotHistory (design admin_tabs
// §5.2 O-A and §5.1 R-B) against a scripted transport (no network).
import 'dart:convert';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

void main() {
  late PayloadSigner signer;
  late PayloadVerifier verifier;
  late FakeTransport t;
  late CloudManageClient c;
  ApiResponse Function(ApiRequest) answer = (_) => const ApiResponse(200, '{}');

  setUp(() async {
    signer = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => i + 9));
    verifier = PayloadVerifier.fromBase64(await signer.publicKeyBase64());
    t = FakeTransport(TransportKind.cloud, handler: (r) => answer(r));
    c = CloudManageClient(
      transport: t,
      headers: const ApiHeaderBuilder(appVersion: '0.1.0+1'),
      credentials: const ApiCredentials(
        deviceId: 'dev',
        deviceToken: 'tok',
        sessionToken: 'sess',
      ),
    );
  });

  ApiResponse json(Object body, [int status = 200]) =>
      ApiResponse(status, jsonEncode(body));

  group('commandHistory', () {
    test('route constant and request shape', () async {
      expect(ManageRoutes.commandHistory, '/manage/commands');
      answer = (_) => json({'commands': [], 'hasMore': false});
      await c.commandHistory(limit: 20, before: DateTime.utc(2026, 12, 1));
      final r = t.requests.single;
      expect(r.method, 'GET');
      expect(r.path, '/manage/commands');
      expect(r.query, {
        'limit': '20',
        'before': '${DateTime.utc(2026, 12, 1).millisecondsSinceEpoch}',
      });
      expect(r.headers['x-session-token'], 'sess');
      await c.commandHistory();
      expect(t.requests.last.query, {'limit': '50'});
    });

    test('parses a page, keeps order, exposes the next cursor', () async {
      answer = (_) => json({
        'commands': [
          {
            'id': 'c2',
            'type': 'reject.sales_return_draft',
            'params': {'draftId': 7, 'branchId': 1},
            'status': 'rejected',
            'created_at': 2000,
            'delivered_at': 2500,
            'reason': 'stale',
          },
          {
            'id': 'c1',
            'type': 'approve.sales_return_draft',
            'params': {'draftId': 6},
            'status': 'done',
            'created_at': 1000,
            'result': {'id': 6},
          },
        ],
        'hasMore': true,
        'serverTime': 5000,
        'futureField': 'ignored',
      });
      final p = await c.commandHistory();
      expect([for (final e in p.items) e.id], ['c2', 'c1']);
      expect(p.items[0].status, RemoteStatus.rejected);
      expect(p.items[0].params, {'draftId': 7, 'branchId': 1});
      expect(p.items[0].reason, 'stale');
      expect(p.items[0].deliveredAt, DateTime.utc(1970).add(const Duration(milliseconds: 2500)));
      expect(p.items[1].result, {'id': 6});
      expect(p.items[1].deliveredAt, isNull);
      expect(p.hasMore, isTrue);
      expect(p.skipped, 0);
      expect(p.nextBefore, DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true));
      expect(p.serverTime, DateTime.fromMillisecondsSinceEpoch(5000, isUtc: true));
    });

    test('unreadable rows and unknown statuses are skipped, never guessed', () async {
      answer = (_) => json({
        'commands': [
          {'id': 'ok', 'type': 't', 'status': 'queued', 'created_at': 9},
          {'id': 'weird', 'type': 't', 'status': 'teleported', 'created_at': 8},
          {'id': 'no-time', 'type': 't', 'status': 'done'},
          'junk',
          null,
          {'type': 't', 'status': 'done', 'created_at': 5},
        ],
      });
      final p = await c.commandHistory();
      expect([for (final e in p.items) e.id], ['ok']);
      expect(p.items.single.params, isEmpty);
      expect(p.skipped, 5);
      expect(p.hasMore, isFalse);
      expect(p.nextBefore, DateTime.fromMillisecondsSinceEpoch(9, isUtc: true));
    });

    test('an empty page has no cursor', () async {
      answer = (_) => json({'commands': [], 'hasMore': false});
      final p = await c.commandHistory();
      expect(p.items, isEmpty);
      expect(p.nextBefore, isNull);
    });

    test('old cloud: 404 (text or JSON) is ApiErrorKind.notFound', () async {
      for (final res in [
        const ApiResponse(404, 'Route not found'),
        json({'error': 'not_found'}, 404),
      ]) {
        answer = (_) => res;
        await expectLater(
          c.commandHistory(),
          throwsA(
            isA<ApiError>()
                .having((e) => e.kind, 'kind', ApiErrorKind.notFound)
                .having((e) => e.status, 'status', 404),
          ),
        );
      }
    });

    test('bad replies: not an object / no commands list ⇒ invalid_response; 401 ⇒ unauthorized', () async {
      for (final body in ['[]', '{"hasMore":false}', '{"commands":"x"}']) {
        answer = (_) => ApiResponse(200, body);
        await expectLater(
          c.commandHistory(),
          throwsA(isA<ApiError>().having((e) => e.code, 'code', 'invalid_response')),
        );
      }
      answer = (_) => json({'error': 'invalid_session'}, 401);
      await expectLater(
        c.commandHistory(),
        throwsA(isA<ApiError>().having((e) => e.kind, 'kind', ApiErrorKind.unauthorized)),
      );
    });
  });

  group('snapshotHistory', () {
    Future<Map<String, Object?>> row(
      String kind,
      String scope,
      DateTime asOf, {
      String sales = '1.000',
    }) async => {
      ...await buildSignedSnapshot(
        signer,
        kind: kind,
        scope: scope,
        asOf: asOf,
        data: {'netSales': sales},
      ),
      'day': asOf.toIso8601String().substring(0, 10),
    };

    test('returns (day, signed snapshot) oldest first; every row passes verifySnapshot', () async {
      final d0 = DateTime.utc(2026, 12, 16, 18);
      final d1 = DateTime.utc(2026, 12, 15, 18);
      final d2 = DateTime.utc(2026, 12, 14, 18);
      final d2late = DateTime.utc(2026, 12, 14, 22);
      final items = [
        await row('kpi.today', 'branch:2', d0, sales: '30'),
        await row('kpi.today', 'branch:2', d2, sales: '10-early'),
        await row('kpi.today', 'branch:2', d2late, sales: '10'),
        await row('kpi.today', 'branch:2', d1, sales: '20'),
        await row('kpi.today', 'branch:3', d1, sales: 'OTHER-BRANCH'),
        await row('profit.today', 'branch:2', d1, sales: 'OTHER-KIND'),
      ];
      answer = (_) => json({
        'serverTime': 2,
        'items': [...items, 'junk', {'kind': 'kpi.today'}],
      });
      final h = await c.snapshotHistory(kind: 'kpi.today', branch: 2);

      final q = t.requests.single;
      expect(q.method, 'GET');
      expect(q.path, '/manage/snapshots');
      expect(q.query, {'history': '1', 'kinds': 'kpi.today', 'branch': '2'});

      expect([for (final x in h) x.day], ['2026-12-14', '2026-12-15', '2026-12-16']);
      expect([for (final x in h) (x.snapshot.payload as Map)['netSales']], ['10', '20', '30']);
      for (final x in h) {
        expect(await verifySnapshot(x.snapshot, verifier), isTrue, reason: x.day);
      }
    });

    test('a tampered row fails verifySnapshot (the phone drops it)', () async {
      final good = await row('kpi.today', 'branch:2', DateTime.utc(2026, 12, 15, 9));
      final forged = {
        ...good,
        'payload': {...(good['payload'] as Map), 'netSales': '999999'},
      };
      answer = (_) => json({'items': [forged]});
      final h = await c.snapshotHistory(kind: 'kpi.today', branch: 2);
      expect(h.single.day, '2026-12-15');
      expect(await verifySnapshot(h.single.snapshot, verifier), isFalse);
    });

    test('old cloud ignoring history (latest row only) still parses; 404/empty are safe', () async {
      final one = await row('kpi.today', 'branch:2', DateTime.utc(2026, 12, 16, 8));
      answer = (_) => json({'items': [one]});
      expect((await c.snapshotHistory(kind: 'kpi.today', branch: 2)).length, 1);
      answer = (_) => json({'items': []});
      expect(await c.snapshotHistory(kind: 'kpi.today', branch: 2), isEmpty);
      answer = (_) => json({'error': 'history_requires_kinds_and_branch'}, 400);
      await expectLater(
        c.snapshotHistory(kind: 'kpi.today', branch: 2),
        throwsA(isA<ApiError>().having((e) => e.kind, 'kind', ApiErrorKind.rejected)),
      );
    });

    test('allBranches: asks branch=all, keeps only `all` rows, each verifies', () async {
      final a1 = await row('kpi.today', 'all', DateTime.utc(2026, 12, 15, 9), sales: '5');
      final a2 = await row('kpi.today', 'all', DateTime.utc(2026, 12, 16, 9), sales: '6');
      final b2 = await row('kpi.today', 'branch:2', DateTime.utc(2026, 12, 16, 9), sales: 'B2');
      answer = (_) => json({'items': [a2, b2, a1]});
      final h = await c.snapshotHistory(kind: 'kpi.today', allBranches: true);
      expect(t.requests.single.query, {'history': '1', 'kinds': 'kpi.today', 'branch': 'all'});
      expect([for (final x in h) (x.snapshot.payload as Map)['netSales']], ['5', '6']);
      for (final x in h) {
        expect(await verifySnapshot(x.snapshot, verifier), isTrue, reason: x.day);
      }
      // A branch request still drops `all` rows.
      final h2 = await c.snapshotHistory(kind: 'kpi.today', branch: 2);
      expect([for (final x in h2) x.snapshot.scope], ['branch:2']);
    });

    test('exactly one of branch / allBranches', () async {
      expect(() => c.snapshotHistory(kind: 'kpi.today'), throwsArgumentError);
      expect(() => c.snapshotHistory(kind: 'kpi.today', branch: 2, allBranches: true), throwsArgumentError);
      expect(t.requests, isEmpty);
    });

    test('find(kind) of the verified latest read is unchanged', () async {
      final latest = await row('kpi.today', 'all', DateTime.utc(2026, 12, 16, 8));
      answer = (_) => json({'items': [latest], 'serverTime': 1});
      final v = await c.verifiedSnapshots(verifier);
      expect(v.find('kpi.today'), isNotNull);
      expect(t.requests.single.query.containsKey('history'), isFalse);
    });
  });
}
