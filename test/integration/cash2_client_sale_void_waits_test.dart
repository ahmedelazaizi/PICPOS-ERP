// CASH-2: on a client device a sale is cancelled only when the main device says
// so. Real screen controller, repository, interceptor and outbox over a
// stand-in host.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:picpos_erp/services/tls_trust.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../scenarios/scenario_world.dart';

/// Answers `POST /api/sales/void` with [status] after [delay].
Future<HttpServer> _host(int Function() status,
    {Duration delay = Duration.zero}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  unawaited(server.forEach((request) async {
    await utf8.decoder.bind(request).drain<void>();
    final isVoid = request.uri.path == '/api/sales/void';
    if (isVoid) await Future<void>.delayed(delay);
    final code = isVoid ? status() : 200;
    request.response
      ..statusCode = code
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(code == 200
          ? {'success': true, 'serverId': 1}
          : {'error': 'لا يمكن إلغاء هذه الفاتورة'}));
    await request.response.close();
  }));
  return server;
}

class _Device {
  _Device(this.w, this.invoiceId);
  final ScenarioWorld w;
  final int invoiceId;
  AppDatabase get db => w.db;

  /// A client device holding one unpaid credit sale, pointed at [port].
  static Future<_Device> create(int port) async {
    final w = await ScenarioWorld.create();
    final product = await w.addProduct('C2', stock: 10);
    final customer = await w.addCustomer('c2 credit');
    final sale = await w.sell([w.line(product, 1, 100)],
        customerId: customer, method: 'credit');
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(w.db);
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    NetworkService.instance.setServerAddress('http://127.0.0.1:$port');
    addTearDown(() async {
      NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
      SyncInterceptor.instance = null;
      TlsTrust.resetSharedClientForTest();
      await w.dispose();
    });
    return _Device(w, sale.invoiceId!);
  }

  Future<void> cancel() => w.container
      .read(salesRepositoryProvider)
      .cancelInvoice(invoiceId, userId: w.userId);

  Future<String> status() async => (await (db.select(db.salesInvoices)
            ..where((i) => i.id.equals(invoiceId)))
          .getSingle())
      .status;

  Future<List<SyncOutboxItem>> voids() async => [
        for (final o in await db.getAllSyncItems())
          if (o.operation == 'void' &&
              o.targetTable == 'sales' &&
              o.status != 'synced')
            o,
      ];
}

final _waits = throwsA(isA<Exception>()
    .having((e) => '$e', 'message', contains('بانتظار الجهاز الرئيسي')));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('unreachable: it stays live, waits, and is queued once', () async {
    final gone = await _host(() => 200);
    final port = gone.port;
    await gone.close(force: true);
    final d = await _Device.create(port);

    await expectLater(d.cancel(), _waits);
    await expectLater(d.cancel(), _waits);

    expect(await d.status(), isNot('voided'));
    expect((await d.voids()).map((o) => o.status), ['pending']);
  });

  test('accepted: it is cancelled here', () async {
    final host = await _host(() => 200);
    addTearDown(() => host.close(force: true));
    final d = await _Device.create(host.port);

    await d.cancel();

    expect(await d.status(), 'voided');
    expect(await d.voids(), isEmpty);
  });

  test('refused at once: the reason is shown and nothing was cancelled',
      () async {
    final host = await _host(() => 403);
    addTearDown(() => host.close(force: true));
    final d = await _Device.create(host.port);

    await expectLater(d.cancel(),
        throwsA(predicate((e) => '$e'.contains('لا يمكن إلغاء هذه الفاتورة'))));

    expect(await d.status(), isNot('voided'));
    expect(await d.voids(), isEmpty);
  });

  test('a slow refusal is not silent and nothing was cancelled', () async {
    final host = await _host(() => 403, delay: const Duration(seconds: 4));
    addTearDown(() => host.close(force: true));
    final d = await _Device.create(host.port);
    OfflineSyncWorker.instance.lastDeadLetterEvent.value = null;

    await expectLater(d.cancel(), _waits);
    await Future<void>.delayed(const Duration(seconds: 3));

    expect(await d.status(), isNot('voided'));
    final row = (await d.voids()).single;
    expect(row.status, 'dead_letter');
    expect(row.lastError, contains('لا يمكن إلغاء هذه الفاتورة'));
    final event = OfflineSyncWorker.instance.lastDeadLetterEvent.value;
    expect((event?.table, event?.operation), ('sales', 'void'));
  });

  test('a slow yes cancels it when it arrives', () async {
    final host = await _host(() => 200, delay: const Duration(seconds: 4));
    addTearDown(() => host.close(force: true));
    final d = await _Device.create(host.port);

    await expectLater(d.cancel(), _waits);
    await Future<void>.delayed(const Duration(seconds: 3));

    expect(await d.status(), 'voided');
  });
}
