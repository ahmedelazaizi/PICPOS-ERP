// PG-backed twin of `LanHost` (test/helpers/lan_host_harness.dart): the REAL
// router + rate limiter + auth middleware over a REAL loopback socket, but the
// server database is INJECTED (a disposable PostgreSQL `AppDatabase`) instead
// of the hard-wired in-memory SQLite one. Additive: LanHost is untouched.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_auth_middleware.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/api/api_session_token.dart';
import 'package:picpos_erp/services/api/lan_pairing_api_handler.dart';
import 'package:picpos_erp/services/api/lan_pairing_service.dart';
import 'package:picpos_erp/services/api/server_login_throttle.dart';
import 'package:picpos_erp/services/password_collision_scanner.dart';

import 'lan_host_harness.dart' show ApiResp, LanHost, Transport;

/// `implements LanHost`: a fleet built on [LanHost] can take either engine.
class PgLanHost implements LanHost {
  PgLanHost._(this.db, this.pairing);

  @override
  final AppDatabase db;
  @override
  final LanPairingService pairing;
  @override
  DateTime Function() clock = DateTime.now;
  @override
  late final shelf.Handler handler;
  HttpServer? _server;

  static Future<PgLanHost> start({
    required AppDatabase db,
    bool legacyToken = false,
    DateTime Function()? now,
    shelf.Middleware? innerShim,
    shelf.Middleware? outerShim,
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    DiagnosticLogger.enableTestMode();
    ApiRateLimiter.reset();
    ServerLoginThrottle.reset();
    ApiSessionToken.setKeyForTesting('lan-host-harness-key');
    ApiSessionToken.clearRevokedForTesting();
    
    await db.ensureLanPairingSchema();
    late PgLanHost host;
    final pairing = LanPairingService.forTesting(
      installSecret: 'per-install-secret-with-at-least-32-bytes',
      db: db,
      now: now == null ? null : () => host.clock(),
      hasPermission: (_, _) async => true,
    );
    host = PgLanHost._(db, pairing);
    if (now != null) host.clock = now;
    await pairing.initializeLegacyTransition();
    ApiAuthMiddleware.setPairingService(pairing);
    LanPairingApiHandler.setService(pairing);
    ApiAuthMiddleware.clearToken();
    if (legacyToken) {
      // A new host starts with the shared bearer OFF (SEC-006); tests that
      // exercise it switch it on exactly as the owner would.
      await pairing.setLegacyTokenEnabled(true, actorUserId: 1);
      ApiAuthMiddleware.setToken('legacy-shared-token');
    }
    ApiAuthMiddleware.markReady();
    var pipeline = const shelf.Pipeline()
        .addMiddleware(ApiRateLimiter.createMiddleware());
    // Fleet harness only: BEFORE auth (answers routes the router lacks).
    if (outerShim != null) pipeline = pipeline.addMiddleware(outerShim);
    pipeline = pipeline.addMiddleware(ApiAuthMiddleware.createMiddleware());
    // Fleet harness only: sits AFTER auth (sees the authenticated context).
    if (innerShim != null) pipeline = pipeline.addMiddleware(innerShim);
    host.handler = pipeline.addHandler(ApiHandler(db).buildRouter().call);
    return host;
  }

  /// Serves [handler] on loopback; returns the base URL.
  /// [port] lets a fleet restart the SAME address after [stopServing].
  @override
  Future<String> serve({int port = 0}) async {
    _server = await shelf_io.serve(handler, InternetAddress.loopbackIPv4, port);
    return 'http://127.0.0.1:${_server!.port}';
  }

  /// Stops the socket only (database and pairing state survive): the main is
  /// "down" for its devices while its data stays.
  @override
  Future<void> stopServing() async {
    final s = _server;
    _server = null;
    await s?.close(force: true);
  }

  @override
  bool get isServing => _server != null;

  @override
  Future<PairingOffer> issue({
    String? kind,
    int? branchId,
    int actor = 1,
    String? fingerprint,
  }) =>
      pairing.issuePairingCode(
        serverHost: 'host.test',
        port: 8080,
        serverFingerprint: fingerprint,
        actorUserId: actor,
        deviceKind: kind,
        branchId: branchId,
      );

  /// In-process transport: the request goes through the full middleware chain.
  @override
  Transport get direct => (method, path, headers, body) async {
        final res = await handler(shelf.Request(
          method,
          Uri.parse('http://lan.test$path'),
          headers: headers,
          body: body,
        ));
        return ApiResp(res.statusCode, await res.readAsString());
      };

  /// Socket transport for a server started with [serve].
  @override
  Transport overHttp(String base) => (method, path, headers, body) async {
        final req = http.Request(method, Uri.parse('$base$path'))
          ..headers.addAll(headers);
        if (body != null) req.body = body;
        final res = await http.Response.fromStream(await req.send());
        return ApiResp(res.statusCode, res.body);
      };

  @override
  Future<void> close() async {
    // updateUserPassword fires a password-collision scan without awaiting it;
    // wait for exactly those scans (not a fixed sleep: Argon2 under load takes
    // longer than any guess) before the database goes away.
    await PasswordCollisionScanner.drain(db);
    await _server?.close(force: true);
    ApiAuthMiddleware.clearPairingService();
    ApiAuthMiddleware.clearReady();
    ApiAuthMiddleware.clearToken();
    LanPairingApiHandler.clearService();
    await db.close();
  }
}
