import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/host_voucher_feature.dart';
import 'package:picpos_erp/services/mirror_state.dart';
import 'package:picpos_erp/services/network_service.dart';

/// The main device as a network client sees it: accepts every request, records
/// it, and settles [applies] of its allocation (all of it by default).
class RecordingMain {
  late HttpServer server;
  final posted = <(String path, Map<String, dynamic> body)>[];
  double? applies;

  /// Paths whose next request is carried out but its reply never arrives.
  final loses = <String>{};

  /// Paths refused with this reason (403).
  final refuses = <String, String>{};

  /// Refuses (422) the requests it says yes to.
  bool Function(String path, Map<String, dynamic> body)? refusesIf;

  /// Paths answered only once their completer completes.
  final holds = <String, Completer<void>>{};

  /// The vouchers sent to [path], retries included.
  List<Map<String, dynamic>> sentTo(String path) =>
      [for (final r in posted) if (r.$1 == path) r.$2];

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(server.forEach((req) async {
      final text = await utf8.decoder.bind(req).join();
      if (req.method == 'GET') {
        // A current main says what it records; without it a client refuses a
        // payment voucher's discount before sending.
        if (req.uri.path == '/api/health') {
          req.response
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'status': 'ok',
              'hostFeatures': [kHostVoucherDiscountBank],
            }));
        } else {
          req.response.statusCode = 404;
        }
        return req.response.close();
      }
      final body = jsonDecode(text) as Map<String, dynamic>;
      final path = req.uri.path;
      posted.add((path, body));
      await holds[path]?.future;
      if (loses.remove(path)) {
        return (await req.response.detachSocket(writeHeaders: false)).destroy();
      }
      if (refuses[path] case final reason?) {
        req.response
          ..statusCode = 403
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'error': reason}));
        return req.response.close();
      }
      if (refusesIf?.call(path, body) ?? false) {
        req.response
          ..statusCode = 422
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'error': 'refused'}));
        return req.response.close();
      }
      final asked = [
        for (final a in body['allocations'] as List? ?? const [])
          ((a as Map)['amount'] as num).toDouble(),
      ].fold(0.0, (s, a) => s + a);
      final applied = applies ?? asked;
      req.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({
          'success': true,
          'serverId': 1,
          if (body['allocations'] != null)
            'allocation': {
              'requested': asked,
              'applied': applied,
              'onAccount': asked - applied,
              'skipped': const [],
            },
        }));
      await req.response.close();
    }));
  }

  /// From here the app is a network client (or a [mirror]) of this main, over
  /// [db].
  void connect(AppDatabase db, {bool mirror = false}) {
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(db);
    NetworkService.instance.debugSetModeForTests(
        mirror ? NetworkMode.mirror : NetworkMode.client);
    if (mirror) {
      MirrorState.instance.debugSetForTests(
          serverDisplayName: 'main', lastHandshakeAt: DateTime.now());
    }
    NetworkService.instance
        .setServerAddress('http://127.0.0.1:${server.port}');
  }

  static void disconnect() {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    SyncInterceptor.instance = null;
    MirrorState.instance.debugSetForTests();
  }

  /// The one request that carried invoices.
  (String, Map<String, dynamic>) get allocated =>
      posted.singleWhere((r) => r.$2['allocations'] != null);
}
