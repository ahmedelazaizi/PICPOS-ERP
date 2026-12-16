@Tags(['postgres'])
library;

import 'dart:convert';

import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'support/con_q_fixture.dart';
import 'support/harness.dart';

/// CON-Q (design admin_tabs §5.2 O-A): `GET /manage/commands` returns the
/// requester's OWN commands only (company + user + device), newest first,
/// capped at 50, with a whitelisted `params` and `result` summary.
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

  int nowMs() => DateTime.now().millisecondsSinceEpoch;

  group('isolation: company + user + device', () {
    test('each of four requesters sees only its own commands', () async {
      // Same company, same user, two devices; another user; another company.
      final u1d1 = await f.phone(deskA, 'cq-u1', 'cqu1');
      final u1d2 = await f.phone(deskA, 'cq-u1', 'cqu1');
      final u2d3 = await f.phone(deskA, 'cq-u2', 'cqu2');
      final b1 = await f.phone(deskB, 'cq-b1', 'cqb1');

      final a1 = await f.send(u1d1, 'cq-u1', 'approve.sales_return_draft', {'draftId': 1});
      final a2 = await f.send(u1d1, 'cq-u1', 'approve.sales_return_draft', {'draftId': 2});
      final c1 = await f.send(u1d2, 'cq-u1', 'approve.sales_return_draft', {'draftId': 3});
      final d1 = await f.send(u2d3, 'cq-u2', 'approve.sales_return_draft', {'draftId': 4});
      final e1 = await f.send(b1, 'cq-b1', 'approve.sales_return_draft', {'draftId': 5});

      Future<List<String>> ids(Map<String, String> s) async {
        final (st, b) = await f.history(s);
        expect(st, 200, reason: '$b');
        return [for (final c in b['commands'] as List) (c as Map)['id'] as String];
      }

      expect(await ids(u1d1), [a2, a1], reason: 'newest first, own device only');
      expect(await ids(u1d2), [c1], reason: 'same user, other device: not shared');
      expect(await ids(u2d3), [d1], reason: 'other user: not shared');
      expect(await ids(b1), [e1], reason: 'other company: not shared');
    });
  });

  group('each key of the filter on its own (rows sharing the other two)', () {
    test('same company+device with another user, and same user+device in another company, stay hidden', () async {
      final s = await f.phone(deskA, 'cq-k1', 'cqk1');
      await f.phone(deskA, 'cq-k2', 'cqk2');
      final (cidA, uidMe) = await f.userKeys('cq-k1');
      final (_, uidOther) = await f.userKeys('cq-k2');
      final cidB = (await h.db.query(
        'SELECT id FROM companies WHERE global_id=@g',
        {'g': ConQFixture.companyBGid},
      )).first[0] as int;
      final dev = s['x-device-id']!;
      final t0 = nowMs() - 5000;
      // mine
      await f.insertRow(companyId: cidA, userId: uidMe, userGid: 'cq-k1', deviceId: dev, createdAt: t0);
      // company A, my device id, ANOTHER user
      await f.insertRow(companyId: cidA, userId: uidOther, userGid: 'cq-k2', deviceId: dev, createdAt: t0 + 1);
      // ANOTHER company, my user id and my device id
      await f.insertRow(companyId: cidB, userId: uidMe, userGid: 'cq-k1', deviceId: dev, createdAt: t0 + 2);
      // company A, my user, ANOTHER device id
      await f.insertRow(companyId: cidA, userId: uidMe, userGid: 'cq-k1', deviceId: 'other-device', createdAt: t0 + 3);

      final (st, b) = await f.history(s);
      expect(st, 200, reason: '$b');
      expect([for (final c in b['commands'] as List) (c as Map)['created_at']], [t0]);
    });
  });

  group('what is returned', () {
    test('params are reduced to reference+branch; result to its id; no secrets', () async {
      final s = await f.phone(deskA, 'cq-f', 'cqf');
      final id = await f.send(s, 'cq-f', 'reject.sales_return_draft', {
        'draftId': 55,
        'branchId': 1,
        'reason': 'PRIVATE-REASON-TEXT',
        'token': 'SECRET-TOKEN-XYZ',
        'nested': {'k': 'NESTED-LEAK'},
      });
      await f.desktopTakes(deskA);
      await f.desktopReports(deskA, [
        {
          'id': id,
          'status': 'done',
          'payload': {'id': 55, 'customer': 'CUSTOMER-LEAK', 'amount': '9999.000'},
        },
      ]);
      final (st, b) = await f.history(s);
      expect(st, 200, reason: '$b');
      final raw = jsonEncode(b);
      for (final leak in [
        'PRIVATE-REASON-TEXT',
        'SECRET-TOKEN-XYZ',
        'NESTED-LEAK',
        'CUSTOMER-LEAK',
        '9999.000',
      ]) {
        expect(raw, isNot(contains(leak)), reason: leak);
      }
      final c = (b['commands'] as List).single as Map;
      expect(c['id'], id);
      expect(c['type'], 'reject.sales_return_draft');
      expect(c['params'], {'draftId': 55, 'branchId': 1});
      expect(c['status'], 'done');
      expect(c['result'], {'id': 55});
      expect(c['created_at'], isA<int>());
      expect(c['delivered_at'], isA<int>());
      expect(c.keys.toSet(), {
        'id', 'type', 'params', 'status', 'created_at', 'delivered_at', 'result', //
      });
      // Envelope, signature, hashes, owners and device ids never leave.
      for (final k in ['envelope', 'sig', 'signature', 'payload_hash', 'user_global_id', 'device_id', 'expiresAt']) {
        expect(c.containsKey(k), isFalse, reason: k);
      }
    });

    test('queued, delivered, rejected (with reason) and cancelled show their state', () async {
      final s = await f.phone(deskA, 'cq-st', 'cqst');
      final q = await f.send(s, 'cq-st', 'approve.sales_return_draft', {'draftId': 1});
      final cancelled = await f.send(s, 'cq-st', 'approve.sales_return_draft', {'draftId': 2});
      final (cs, cb) = await h.call('POST', '/manage/commands/$cancelled/cancel', headers: s);
      expect(cs, 200, reason: '$cb');
      final (_, before) = await f.history(s);
      Map byId(Map<String, dynamic> b, String id) =>
          (b['commands'] as List).cast<Map>().firstWhere((c) => c['id'] == id);
      expect(byId(before, q)['status'], 'queued');
      expect(byId(before, q).containsKey('delivered_at'), isFalse);
      expect(byId(before, cancelled)['status'], 'expired');
      expect(byId(before, cancelled)['reason'], 'cancelled');

      await f.desktopTakes(deskA);
      final (_, mid) = await f.history(s);
      expect(byId(mid, q)['status'], 'delivered');
      await f.desktopReports(deskA, [
        {'id': q, 'status': 'rejected', 'reason': 'stale'},
      ]);
      final (_, after) = await f.history(s);
      expect(byId(after, q)['status'], 'rejected');
      expect(byId(after, q)['reason'], 'stale');
    });
  });

  group('paging and limit cap', () {
    test('before=<created_at> pages without gaps or repeats, newest first', () async {
      final s = await f.phone(deskA, 'cq-pg', 'cqpg');
      final (cid, uid) = await f.userKeys('cq-pg');
      final base = nowMs() - 100000;
      for (var i = 0; i < 7; i++) {
        await f.insertRow(
          companyId: cid,
          userId: uid,
          userGid: 'cq-pg',
          deviceId: s['x-device-id']!,
          createdAt: base + i * 1000,
        );
      }
      final seen = <int>[];
      String? before;
      var pages = 0;
      while (true) {
        final (st, b) = await f.history(s, '?limit=3${before == null ? '' : '&before=$before'}');
        expect(st, 200, reason: '$b');
        final rows = (b['commands'] as List).cast<Map>();
        expect(rows.length, lessThanOrEqualTo(3));
        seen.addAll([for (final r in rows) r['created_at'] as int]);
        pages++;
        if (b['hasMore'] != true) break;
        expect(pages, lessThan(5));
        before = '${rows.last['created_at']}';
      }
      expect(pages, 3);
      expect(seen, [for (var i = 6; i >= 0; i--) base + i * 1000]);
    });

    test('limit above 50 is capped on the server; default is 50', () async {
      final s = await f.phone(deskA, 'cq-lim', 'cqlim');
      final (cid, uid) = await f.userKeys('cq-lim');
      final base = nowMs() - 200000;
      for (var i = 0; i < 55; i++) {
        await f.insertRow(
          companyId: cid,
          userId: uid,
          userGid: 'cq-lim',
          deviceId: s['x-device-id']!,
          createdAt: base + i * 10,
        );
      }
      for (final q in ['', '?limit=50', '?limit=51', '?limit=500', '?limit=999999']) {
        final (st, b) = await f.history(s, q);
        expect(st, 200, reason: '$q $b');
        expect((b['commands'] as List).length, 50, reason: q);
        expect(b['hasMore'], true, reason: q);
      }
      final (_, small) = await f.history(s, '?limit=5');
      expect((small['commands'] as List).length, 5);
    });

    test('malformed limit/before are 400', () async {
      final s = await f.phone(deskA, 'cq-bad', 'cqbad');
      for (final q in ['?limit=abc', '?limit=0', '?limit=-3', '?before=abc', '?before=-1']) {
        final (st, b) = await f.history(s, q);
        expect(st, 400, reason: '$q $b');
      }
    });
  });

  group('session', () {
    test('invalid, missing, foreign and revoked sessions are 401', () async {
      final s = await f.phone(deskA, 'cq-se', 'cqse');
      final other = await f.phone(deskA, 'cq-se2', 'cqse2');
      Map<String, String> without(Map<String, String> m, String k) => {...m}..remove(k);

      var (st, b) = await f.history(without(s, 'x-session-token'));
      expect(st, 401, reason: '$b');
      (st, b) = await f.history({...s, 'x-session-token': 'garbage'});
      expect(st, 401, reason: '$b');
      (st, b) = await f.history({...s, 'x-session-token': other['x-session-token']!});
      expect(st, 401, reason: 'session of another device/user: $b');
      (st, b) = await f.history(without(s, 'authorization'));
      expect(st, 401, reason: '$b');
      (st, b) = await f.history({...s, 'x-device-id': const Uuid().v4()});
      expect(st, 401, reason: '$b');

      final (ls, lb) = await h.call('POST', '/manage/logout', headers: s);
      expect(ls, 204, reason: '$lb');
      (st, b) = await f.history(s);
      expect(st, 401, reason: 'logged-out session: $b');
    });
  });
}
