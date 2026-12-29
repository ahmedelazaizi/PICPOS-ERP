// DEFECT-030 — a definitive server REJECTION is not an outage.
//
// `ClientWriteInterceptor.tryOrQueue` used to park EVERY failed server call in
// the offline outbox, including a 403/422/409 answer: the cashier was told
// nothing, the document looked saved, and the outbox replayed it forever.
//
// These tests drive the REAL interceptor over a REAL loopback HTTP server that
// answers with a chosen status, and read the real `sync_outbox` table.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/sale_permission_gate.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/server_proxy.dart';

import '../support/unsent_outbox.dart';

void main() {
  setUpAll(() => HttpOverrides.global = null);

  group('classification (pure)', () {
    test('definitive client rejections are 4xx except 401/408/425/429', () {
      for (final s in [400, 403, 404, 409, 410, 422, 423, 451]) {
        expect(isDefinitiveRejectionStatus(s), isTrue, reason: '$s rejects');
      }
      for (final s in [200, 201, 301, 401, 408, 425, 429, 500, 502, 503, 504]) {
        expect(isDefinitiveRejectionStatus(s), isFalse, reason: '$s is not a verdict');
      }
    });

    test('permission denial keeps the machine code, the permission and an '
        'Arabic message the approval flow can parse', () {
      final e = ServerRejectedException.fromResponse(
          403,
          jsonEncode({
            'error': 'permission_denied:pos_payment_credit',
            'code': 'permission_denied',
            'permission': 'pos_payment_credit',
          }))!;
      expect(e.statusCode, 403);
      expect(e.code, 'permission_denied');
      expect(e.permission, 'pos_payment_credit');
      expect(e.isPermissionDenied, isTrue);
      // the exact shape retrySaleWithManagerApproval / the POS already parse
      expect(permissionDeniedCodeOf(e.message), 'pos_payment_credit');
      // legacy text is preserved for the outbox worker's string matching
      expect(e.toString(), startsWith('Server error (403): '));
    });

    test('a 422 carries the server\'s own Arabic message and machine code', () {
      final e = ServerRejectedException.fromResponse(
          422,
          jsonEncode({
            'error': 'totals_mismatch',
            'code': 'totals_mismatch',
            'message': 'تغيّرت أسعار أو ضرائب السلة',
          }))!;
      expect(e.code, 'totals_mismatch');
      expect(e.message, 'تغيّرت أسعار أو ضرائب السلة');
      expect(e.isPermissionDenied, isFalse);
    });

    test('serverRejectionOf: legacy text rejects, network/5xx/timeouts do not', () {
      expect(serverRejectionOf(Exception('Server error (409): {"error":"x"}')),
          isNotNull);
      expect(serverRejectionOf(Exception('Server error (400): {"error":"bad"}')),
        isNotNull);
    // ردٌّ بلا جسم JSON من تطبيقنا (فارغ/HTML من وسيط/نص حرّ) ليس رفضاً من
    // الخادم بل عطلٌ في الطريق ⇒ يُوضع في الطابور.
    expect(serverRejectionOf(Exception('Server error (400): bad')), isNull);
    expect(serverRejectionOf(Exception('Server error (400): ')), isNull);
    expect(serverRejectionOf(Exception('Server error (403): <html>x</html>')),
        isNull);
      expect(serverRejectionOf(Exception('Server error (502): bad gateway')),
          isNull);
      expect(serverRejectionOf(Exception('Server error (503): down')), isNull);
      expect(serverRejectionOf(Exception('Server error (429): slow')), isNull);
      expect(serverRejectionOf(Exception('Server error (401): token')), isNull);
      expect(
          serverRejectionOf(Exception(
              'Server error after 3 attempts (504): upstream')),
          isNull);
      expect(serverRejectionOf(const SocketException('refused')), isNull);
      expect(serverRejectionOf(TimeoutException('slow')), isNull);
      expect(serverRejectionOf(StateError('boom')), isNull);
    });

    test('isTerminalClientRejection (outbox): 403/422/400 dead-letter; '
        '404/409 keep their own paths; transient never', () {
      const body = '{"error":"x","code":"c"}';
      expect(isTerminalClientRejection(Exception('Server error (403): $body')), isTrue);
      expect(isTerminalClientRejection(Exception('Server error (422): $body')), isTrue);
      expect(isTerminalClientRejection(Exception('Server error (400): $body')), isTrue);
      expect(isTerminalClientRejection(Exception('Server error (404): $body')), isFalse);
      expect(isTerminalClientRejection(Exception('Server error (409): $body')), isFalse);
      expect(isTerminalClientRejection(Exception('Server error (503): $body')), isFalse);
      expect(isTerminalClientRejection(TimeoutException('x')), isFalse);
      // بلا جسم من تطبيقنا (عطلٌ في الطريق/وسيط): ليس نهائياً ⇒ يُعاد للطابور.
      expect(isTerminalClientRejection(Exception('Server error (400): {}')), isFalse);
    });
  });

  group('interceptor over real HTTP', () {
    late AppDatabase db;
    late HttpServer server;
    late int status;
    late String body;
    late Duration delay;
    var hits = 0;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      // Open, as it is at the till: creating it inside a verdict window blocks
      // the isolate for seconds.
      await db.customSelect('SELECT 1').get();
      ClientWriteInterceptor.setup();
      ClientWriteInterceptor.initialize(db);
      NetworkService.instance.debugSetModeForTests(NetworkMode.client);
      status = 200;
      body = '{"serverId": 7}';
      delay = Duration.zero;
      hits = 0;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      unawaited(server.forEach((req) async {
        hits++;
        await utf8.decoder.bind(req).drain<void>();
        if (delay > Duration.zero) await Future<void>.delayed(delay);
        req.response
          ..statusCode = status
          ..headers.contentType = ContentType.json
          ..write(body);
        await req.response.close();
      }));
      NetworkService.instance
          .setServerAddress('http://127.0.0.1:${server.port}');
    });

    tearDown(() async {
      ServerProxy.requestTimeout = const Duration(seconds: 8);
      await server.close(force: true);
      NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
      SyncInterceptor.instance = null;
      await db.close();
    });

    Future<int?> submitReturn() => ClientWriteInterceptor.submitSalesReturn({
          'globalId': 'gid-ret-${DateTime.now().microsecondsSinceEpoch}',
          'items': <Map<String, dynamic>>[],
          'total': 10.0,
        });

    Future<List<SyncOutboxItem>> outbox() => unsentOutbox(db);

    for (final entry in {
      400: '{"error":"bad request"}',
      403: '{"error":"permission_denied:pos_return","code":"permission_denied","permission":"pos_return"}',
      409: '{"error":"conflict"}',
      422: '{"error":"customer_required_for_credit","code":"customer_required_for_credit","message":"يلزم تحديد عميل"}',
    }.entries) {
      test('${entry.key} is a REJECTION: typed error thrown, nothing queued',
          () async {
        status = entry.key;
        body = entry.value;
        await expectLater(
          submitReturn(),
          throwsA(isA<ServerRejectedException>()
              .having((e) => e.statusCode, 'status', entry.key)),
        );
        expect(hits, 1, reason: 'one request, no retry of a verdict');
        expect(await outbox(), isEmpty,
            reason: 'a rejected write must never reach the outbox');
      });
    }

    test('403 permission_denied surfaces code + permission for the approval '
        'flow', () async {
      status = 403;
      body = jsonEncode({
        'error': 'permission_denied:pos_return',
        'code': 'permission_denied',
        'permission': 'pos_return',
      });
      try {
        await submitReturn();
        fail('expected ServerRejectedException');
      } on ServerRejectedException catch (e) {
        expect(e.isPermissionDenied, isTrue);
        expect(e.permission, 'pos_return');
        expect(permissionDeniedCodeOf(e.message), 'pos_return');
      }
    });

    for (final s in [408, 429, 401, 500, 502, 503, 504]) {
      test('$s is transient: queued offline exactly as before', () async {
        status = s;
        body = '{"error":"transient"}';
        expect(await submitReturn(), isNull, reason: 'queued ⇒ no server id');
        final rows = await outbox();
        expect(rows, hasLength(1));
        expect(rows.single.status, 'pending');
        expect(rows.single.targetTable, 'sales_returns');
      });
    }

    test('connection refused is queued', () async {
      await server.close(force: true);
      expect(await submitReturn(), isNull);
      expect((await outbox()).where((o) => o.status == 'pending'), hasLength(1));
      // restart a server so tearDown has something to close
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    });

    test('a timeout is queued', () async {
      ServerProxy.requestTimeout = const Duration(milliseconds: 150);
      delay = const Duration(milliseconds: 900);
      expect(await submitReturn(), isNull);
      expect((await outbox()).where((o) => o.status == 'pending'), hasLength(1));
    });

    test('success still returns the server id and queues nothing', () async {
      expect(await submitReturn(), 7);
      expect(await outbox(), isEmpty);
    });

    test('dispatchWrite(surfaceRejection) rethrows a verdict BEFORE the '
        'caller\'s local write; offline queues and returns', () async {
      status = 403;
      body = jsonEncode({
        'error': 'permission_denied:pos_return',
        'code': 'permission_denied',
        'permission': 'pos_return',
      });
      var localWritten = false;
      await expectLater(() async {
        await ClientWriteInterceptor.dispatchWrite(
          submitReturn,
          tag: 'T',
          surfaceRejection: true,
        );
        localWritten = true; // what the repositories do after dispatch
      }(), throwsA(isA<ServerRejectedException>()));
      expect(localWritten, isFalse, reason: 'rejected ⇒ no local row');
      expect(await outbox(), isEmpty);

      // offline (5xx): dispatch returns normally, the write is parked
      status = 503;
      await ClientWriteInterceptor.dispatchWrite(
        submitReturn,
        tag: 'T',
        surfaceRejection: true,
      );
      expect((await outbox()).where((o) => o.status == 'pending'), hasLength(1));
    });

    test('dispatchWrite copes with Future<bool> submits that reject '
        '(runtime-typed futures: no catchError/onTimeout type error)', () async {
      Future<bool> rejectingBool() async => throw ServerRejectedException(
          statusCode: 422, body: '{}', code: 'x', message: 'x');
      Future<bool> slowBool() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        throw ServerRejectedException(
            statusCode: 422, body: '{}', code: 'x', message: 'x');
      }

      // legacy fire-and-forget: the failure is logged, never thrown/unhandled
      await ClientWriteInterceptor.dispatchWrite(rejectingBool, tag: 'T');
      // verdict surfaced
      await expectLater(
          ClientWriteInterceptor.dispatchWrite(rejectingBool,
              tag: 'T', surfaceRejection: true),
          throwsA(isA<ServerRejectedException>()));
      // verdict after the window: returns, late failure absorbed
      await ClientWriteInterceptor.dispatchWrite(slowBool,
          tag: 'T',
          surfaceRejection: true,
          verdictWindow: const Duration(milliseconds: 20));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });

    test('a verdict slower than the window does not stall the till', () async {
      status = 403;
      body = '{"error":"permission_denied:pos_return","code":"permission_denied","permission":"pos_return"}';
      delay = const Duration(milliseconds: 500);
      final watch = Stopwatch()..start();
      await ClientWriteInterceptor.dispatchWrite(
        submitReturn,
        tag: 'T',
        surfaceRejection: true,
        verdictWindow: const Duration(milliseconds: 100),
      );
      expect(watch.elapsedMilliseconds, lessThan(450),
          reason: 'dispatch returned at the window, not at the answer');
      await Future<void>.delayed(const Duration(milliseconds: 800));
      // BUGS-1 (م-7): never queued for sending, but kept in sight as refused.
      expect([for (final o in await outbox()) o.status], ['dead_letter'],
          reason: 'the late verdict is still a rejection: not queued');
    });
  });
}
