// REP-1 on PostgreSQL (NOT RUN where no PostgreSQL is reachable — it skips):
//  * the app-version gate refuses push / pull / bootstrap with 426
//    `app_update_required` and writes nothing (the documents stay on the device);
//    a new-enough build is served as before;
//  * a financial document accepted from a device AFTER its revocation is
//    flagged `heldForReview: device_revoked` in the desktop pending feed; the
//    document of a healthy device is not.
// Uses the shared Harness (own schema per test, dropped afterwards; TEST_DB_* env).
@Tags(['postgres'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'support/harness.dart';

const _uuid = Uuid();

Future<String?> _pgUnavailable() async {
  final env = Platform.environment;
  final host = env['TEST_DB_HOST'] ?? 'localhost';
  final port = int.parse(env['TEST_DB_PORT'] ?? '55432');
  try {
    final s = await Socket.connect(host, port, timeout: const Duration(seconds: 3));
    s.destroy();
    return null;
  } catch (_) {
    return 'PostgreSQL is not reachable at $host:$port (set TEST_DB_HOST/TEST_DB_PORT or run docker compose up -d postgres)';
  }
}

Future<void> main() async {
  final skipReason = await _pgUnavailable();
  group('REP-1 on PostgreSQL', _suite, skip: skipReason);
}

void _suite() {
  late Harness h;
  setUp(() async => h = await Harness.start());
  tearDown(() async => h.stop());

  Map<String, Object?> invoice(String number) => {
        'kind': 'sales_invoice',
        'globalId': _uuid.v4(),
        'number': number,
        'date': '2026-05-01T10:00:00.000Z',
        'customerGlobalId': Demo.cust2Gid,
        'lines': [
          {'productGlobalId': Demo.prodWaterGid, 'quantity': 2, 'unitPrice': 2.5},
        ],
        'paid': 0,
      };

  /// `prefix + (next + offset)` of the device's sales-invoice lease.
  Future<String> number(RepDevice d, [int offset = 0]) async {
    final (_, boot) = await h.call('GET', '/mobile/bootstrap', headers: d.headers);
    final lease = (boot['leases'] as List).firstWhere((l) => l['docType'] == 'sales_invoice');
    return '${lease['prefix']}${(lease['nextNumber'] as int) + offset}';
  }

  Future<(int, Map<String, dynamic>)> callOn(CloudApp app, String method, String path,
      {Map<String, String> headers = const {}, Object? body}) async {
    final res = await app.handler(Request(method, Uri.parse('http://localhost$path'),
        body: body == null ? null : jsonEncode(body), headers: headers));
    return (res.statusCode, (jsonDecode(await res.readAsString()) as Map).cast<String, dynamic>());
  }

  test('too-old app: push is refused (426 app_update_required) and nothing is stored', () async {
    final rep = await h.repDevice(Demo.rep1Gid, Demo.rep1Pin);
    final doc = invoice(await number(rep));
    final base = h.services.app;
    final gated = CloudApp(
        db: h.db,
        auth: base.auth,
        sync: base.sync,
        outbox: base.outbox,
        adminKey: Harness.adminKey,
        minAppVersion: '0.2.0');

    final (st, b) = await callOn(gated, 'POST', '/mobile/sync/push',
        headers: {...rep.headers, 'x-app-version': '0.1.0'}, body: {'documents': [doc]});
    expect((st, b['error']), (426, 'app_update_required'), reason: '$b');
    expect((await h.db.query('SELECT count(*) FROM sales_invoices')).first[0], 0,
        reason: 'refused before anything is stored');
    final (_, pull) = await callOn(gated, 'GET', '/mobile/sync/pull?since=0',
        headers: {...rep.headers, 'x-app-version': '0.1.0'});
    expect(pull['error'], 'app_update_required');

    final (ok, ob) = await callOn(gated, 'POST', '/mobile/sync/push',
        headers: {...rep.headers, 'x-app-version': '0.2.0'}, body: {'documents': [doc]});
    expect(ok, 200, reason: '$ob');
    expect(((ob['results'] as List).single as Map)['status'], 'accepted');
  });
  test('document accepted after the device was revoked is flagged in the pending feed', () async {
    final rep = await h.repDevice(Demo.rep1Gid, Demo.rep1Pin);
    final before = invoice(await number(rep));
    final after = invoice(await number(rep, 1));
    expect(
        (((await h.call('POST', '/mobile/sync/push', headers: rep.headers, body: {'documents': [before]})).$2['results']
                as List)
            .single as Map)['status'],
        'accepted');

    final (ls, lb) = await h.call('POST', '/admin/desktop-links',
        headers: {'x-admin-key': Harness.adminKey}, body: {'companyGlobalId': Demo.companyGid, 'name': 'HQ'});
    expect(ls, 201, reason: '$lb');
    final desk = {'authorization': 'Bearer ${lb['linkSecret']}', 'x-desktop-link': lb['linkId'] as String};

    // Revoked afterwards: the one accepted before stays unflagged; a later one is flagged.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect((await h.call('POST', '/admin/devices/${rep.deviceId}/revoke',
            headers: {'x-admin-key': Harness.adminKey}))
        .$1, 200);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final (ps, pb) = await h.call('POST', '/mobile/sync/push', headers: rep.headers, body: {'documents': [after]});
    expect(ps, 200, reason: '$pb');
    expect(((pb['results'] as List).single as Map)['status'], 'accepted');

    final (st, feed) = await h.call('GET', '/desktop/documents/pending', headers: desk);
    expect(st, 200, reason: '$feed');
    final docs = {
      for (final d in (feed['documents'] as List).cast<Map<String, dynamic>>()) d['globalId']: d,
    };
    expect(docs[before['globalId']]!['heldForReview'], isNull);
    expect(docs[after['globalId']]!['heldForReview'], 'device_revoked');
  });
}