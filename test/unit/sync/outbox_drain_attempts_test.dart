// ز1 وز2: ما لا يقوله الرئيسي «لا» لا يُميت بيعاً.
//  * 5xx عطل عابر: محاولة واحدة للصف في كل تصريف، ولا تُحسب عليه.
//  * 426 يعني «حدّث الجهاز»: الصف ينتظر الترقية، وما أماته إصدار سابق يعود بعدها.
//
// ون4: 5xx يسمّي سبباً (`code` غير `internal_error`) رفضُ عمل: تُحسب محاولته،
// وصفٌ مضى عليه يوم يُنبَّه عليه.
//
// العامل الحقيقي على رئيسي HTTP يردّ بما يُطلب منه.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _upgrade = '{"error":"حدّث هذا الجهاز","code":"client_upgrade_required"}';

void main() {
  late AppDatabase db;
  late HttpServer server;

  /// هويات المبيعات التي وصلت، بترتيبها.
  late List<String> sales;
  late (int, String) Function(String gid) answer;
  late Duration delay;

  setUpAll(() => HttpOverrides.global = null);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sales = [];
    delay = Duration.zero;
    answer = (_) => (200, '{"serverId": 7}');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(server.forEach((req) async {
      final body = await utf8.decoder.bind(req).join();
      var reply = (200, '{"status":"ok","rows":[],"hasMore":false}');
      if (req.method == 'POST' && req.uri.path == '/api/sales') {
        final gid = (jsonDecode(body) as Map)['globalId'] as String;
        sales.add(gid);
        reply = answer(gid);
        await Future<void>.delayed(delay);
      }
      req.response
        ..statusCode = reply.$1
        ..headers.contentType = ContentType.json
        ..write(reply.$2);
      await req.response.close();
    }));
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
    NetworkService.instance
      ..debugSetModeForTests(NetworkMode.client)
      ..setServerAddress('127.0.0.1', port: server.port);
    ServerProxy.instance.setApiToken('t');
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(db);
  });
  tearDown(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    SyncInterceptor.instance = null;
    ServerProxy.instance.setApiToken(null);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await server.close(force: true);
    await db.close();
  });

  Future<void> queue(String gid) => db.addToSyncOutbox(
      tableName: 'sales',
      recordId: gid,
      operation: 'insert',
      idempotencyKey: 'k-$gid',
      payload: {
        'globalId': gid,
        'idempotency_key': 'k-$gid',
        'items': <Object>[],
      });

  Future<Map<String, SyncOutboxItem>> rows() async => {
        for (final o in await db.select(db.syncOutbox).get())
          if (o.targetTable == 'sales')
            (jsonDecode(o.payload) as Map)['globalId'] as String: o,
      };

  /// تصريف واحد كامل. العامل يبدأ بنفسه حين يرى صفاً؛ نبدأه نحن وننتظره.
  Future<void> drainOnce() async {
    OfflineSyncWorker.instance.initialize(db);
    await OfflineSyncWorker.instance.drainOutbox(force: true);
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }

  test('503 قصيرة: الصف باقٍ بلا محاولة محسوبة، وما بعده يصل', () async {
    answer = (gid) => gid == 'stuck'
        ? (503, '{"error":"busy"}')
        : (200, '{"serverId": 7}');
    await queue('stuck');
    await queue('next');
    await drainOnce();

    final now = await rows();
    expect(now['stuck']!.status, 'pending');
    expect(now['stuck']!.attempts, 0);
    expect(now['stuck']!.lastError, contains('503'));
    expect(now['next']!.status, 'synced');

    // ولا دوران: كتابة الفشل نفسها لا تطلق تصريفاً جديداً.
    final sent = sales.where((g) => g == 'stuck').length;
    await Future<void>.delayed(const Duration(seconds: 8));
    expect(sales.where((g) => g == 'stuck').length, sent);

    // الرئيسي عاد: يصل.
    answer = (_) => (200, '{"serverId": 8}');
    await OfflineSyncWorker.instance.drainOutbox(force: true);
    expect((await rows())['stuck']!.status, 'synced');
  });

  test('خطأ يُحسب: محاولة واحدة في كل تصريف لا عشر', () async {
    answer = (_) => (404, '{"error":"route missing","code":"no_route"}');
    await queue('one');
    await drainOnce();
    final row = (await rows())['one']!;
    expect((row.status, row.attempts), ('pending', 1));
  });

  for (final (body, attempts) in [
    ('{"error":"internal_error","code":"sale_failed"}', 1),
    ('{"error":"internal_error","code":"internal_error"}', 0),
    ('{"error":"internal_error","request_id":"a1"}', 0),
    ('<html>502</html>', 0),
  ]) {
    test('500 بجسم $body: المحاولات $attempts', () async {
      answer = (_) => (500, body);
      await queue('one');
      await drainOnce();
      final row = (await rows())['one']!;
      expect((row.status, row.attempts), ('pending', attempts));
    });
  }

  test('500 بكودٍ: بعد عشر محاولاتٍ يظهر مرفوضاً لا يدور إلى الأبد', () async {
    answer = (_) => (500, '{"error":"internal_error","code":"sale_failed"}');
    await queue('one');
    await (db.update(db.syncOutbox))
        .write(const SyncOutboxCompanion(attempts: Value(10)));
    await drainOnce();
    expect((await rows())['one']!.status, 'dead_letter');
  });

  test('صفٌّ مضى عليه يوم يُنبَّه عليه مرةً، وصفُّ الساعة لا', () async {
    final worker = OfflineSyncWorker.instance;
    answer = (_) => (503, '{"error":"busy"}');
    await queue('fresh');
    await drainOnce();
    expect(worker.staleNotice.value, isNull);

    await queue('old');
    await (db.update(db.syncOutbox)..where((o) => o.recordId.equals('old')))
        .write(SyncOutboxCompanion(
            createdAt: Value(
                DateTime.now().subtract(const Duration(hours: 25)))));
    final said = <String>[];
    void listen() => said.add('${worker.staleNotice.value}');
    worker.staleNotice.addListener(listen);
    addTearDown(() => worker.staleNotice.removeListener(listen));
    await worker.drainOutbox(force: true);
    await worker.drainOutbox(force: true);
    expect(said, hasLength(1));
    expect(said.single, contains('أكثر من يوم: 1'));
    expect((await rows())['old']!.status, 'pending', reason: 'تنبيهٌ لا رفض');
  });

  test('426 متأخر: البيع المحفوظ ينتظر الترقية ولا يظهر مرفوضاً', () async {
    answer = (_) => (426, _upgrade);
    delay = const Duration(seconds: 1);
    await ClientWriteInterceptor.dispatchWrite(
      () => ClientWriteInterceptor.submitSale({
        'globalId': 'late',
        'invoiceNumber': 'L-1',
        'items': <Map<String, dynamic>>[],
      }),
      tag: 'T',
      alreadySaved: true,
      verdictWindow: const Duration(milliseconds: 100),
    );
    for (var i = 0; i < 40 && (await rows()).isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final row = (await rows())['late']!;
    expect(row.status, 'pending');
    expect(row.lastError, contains('client_upgrade_required'));
  });

  test('ما أماته إصدار سابق بـ426 يصل بعد الترقية، وغيره يبقى مرفوضاً',
      () async {
    await queue('upgrade');
    await queue('refused');
    final before = await rows();
    await db.markAsSyncDeadLetter(
        before['upgrade']!.id, 'Server error (426): $_upgrade');
    await db.markAsSyncDeadLetter(before['refused']!.id,
        'Server error (422): {"error":"totals_mismatch"}');
    // لا صف معلّق: الإقلاع وحده يعيده.
    OfflineSyncWorker.instance.initialize(db);
    for (var i = 0;
        i < 60 && (await rows())['upgrade']!.status != 'synced';
        i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final now = await rows();
    expect(now['upgrade']!.status, 'synced');
    expect(now['refused']!.status, 'dead_letter');
    expect(sales, ['upgrade']);
  });
}
