// PERM-1: a client device does not send a voucher discount or a bank choice to a
// main device that would drop it. Real interceptor over a stand-in host.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/host_voucher_feature.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/tls_trust.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;

/// A host whose health announces [features] and records every voucher body.
Future<HttpServer> _host(List<String>? features, List<String> sent) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  unawaited(server.forEach((request) async {
    final body = await utf8.decoder.bind(request).join();
    final health = request.uri.path == '/api/health';
    if (request.uri.path.startsWith('/api/vouchers')) sent.add(body);
    request.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(health
          ? {'status': 'ok', 'hostFeatures': ?features}
          : {'success': true, 'serverId': 7}));
    await request.response.close();
  }));
  return server;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  late AppDatabase db;
  late int cash, bank;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    cash = (await db.getDefaultSafeByType('cash'))!.id;
    bank = await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'bank', safeType: const Value('bank')));
  });

  tearDown(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    SyncInterceptor.instance = null;
    TlsTrust.resetSharedClientForTest();
    await db.close();
  });

  void pointAt(int port) {
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(db);
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    NetworkService.instance.setServerAddress('http://127.0.0.1:$port');
  }

  Future<Object?> pay(String id, {double discount = 0, required int safe}) =>
      ClientVoucherInterceptor.submit(
          isReceipt: false,
          transfer: false,
          globalId: id,
          amount: 100,
          discount: discount,
          category: 'supplier_payment',
          safeId: safe);

  test('an older host: neither a discount nor a bank payment is sent or queued',
      () async {
    final sent = <String>[];
    final host = await _host(null, sent);
    addTearDown(() => host.close(force: true));
    pointAt(host.port);
    final refused = throwsA(isA<HostCannotRecordVoucher>().having(
        (e) => e.message, 'message', contains('حدّث الجهاز الرئيسي')));

    await expectLater(pay('a', discount: 5, safe: cash), refused);
    await expectLater(pay('b', safe: bank), refused);

    expect(sent, isEmpty);
    expect(await db.getAllSyncItems(), isEmpty);
    // What an older host does record still goes.
    await pay('c', safe: cash);
    expect(sent, hasLength(1));
  });

  test('a host that announces it receives both', () async {
    final sent = <String>[];
    final host = await _host([kHostVoucherDiscountBank], sent);
    addTearDown(() => host.close(force: true));
    pointAt(host.port);

    await pay('a', discount: 5, safe: cash);
    await pay('b', safe: bank);

    expect(sent, hasLength(2));
  });

  test('this host announces it', () async {
    final res = await ApiHandler(db).buildRouter().call(shelf.Request(
        'GET', Uri.parse('http://localhost/api/health')));
    final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
    expect(body['hostFeatures'], contains(kHostVoucherDiscountBank));
  });
}
