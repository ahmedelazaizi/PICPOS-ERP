// D04: the moment a NEW admin phone shows up, or one is trusted, a sync cycle
// starts (the phone must not wait a whole interval to read «مفعّل»). A listing
// that shows nothing new pushes nothing, and cycles never overlap.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/admin_commands/admin_pair_bind_store.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_api.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_controller.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_sync_service.dart';
import 'package:picpos_erp/services/secure_storage_service.dart';

const _linkId = '3f2a9c1e-7b4d-4e0a-9d51-2c8f6a0b1e34';
const _user = 'u-owner';
const _code = 'ABCDEFGH';

class _Accounting implements AccountingService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Secure implements SecureStorageService {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _enableLink(AppDatabase db) => db.saveSettings({
  CloudLinkKeys.enabled: 'true',
  CloudLinkKeys.url: 'https://cloud.example.com',
  CloudLinkKeys.linkId: _linkId,
  CloudLinkKeys.postingUserId: '1',
});

void main() {
  group('controller pushes only on a real change', () {
    late AppDatabase db;
    late _Secure secure;
    late CloudLinkController controller;
    late AdminPairBindStore binds;
    var cloudList = <Map<String, dynamic>>[];
    var pushes = 0;

    Future<String> phoneKey(int seed) async =>
        (await PayloadSigner.fromSeed(List<int>.generate(32, (i) => seed * 7 + i)))
            .publicKeyBase64();

    Map<String, dynamic> manualPhone(String id, String pub) => {
      'deviceId': id,
      'userGlobalId': _user,
      'devicePublicKey': pub,
      'deviceKeyProof': null,
      'deviceKeySetAt': 1,
      'revoked': false,
    };

    Future<Map<String, dynamic>> provenPhone(String id, String pub) async {
      final bind = await binds.issue(code: _code, userGlobalId: _user);
      return {
        ...manualPhone(id, pub),
        'deviceKeyProof': computeBindProof(
          bind: bind, deviceId: id, devicePublicKey: pub, cloudCode: _code,
        ),
      };
    }

    setUp(() async {
      pushes = 0;
      cloudList = [];
      db = AppDatabase.forTesting();
      secure = _Secure();
      secure.values[CloudLinkConfigStore.secretKey] = 'k' * 43;
      await _enableLink(db);
      binds = AdminPairBindStore(
        readSecret: (k) async => secure.values[k],
        writeSecret: (k, v) async => secure.values[k] = v,
      );
      controller = CloudLinkController(
        db,
        _Accounting(),
        secure,
        apiFactory: (c) => CloudLinkApi(
          c,
          client: MockClient((req) async => http.Response(
            jsonEncode({'devices': cloudList}),
            200,
            headers: {'content-type': 'application/json'},
          )),
        ),
        pushSoon: () async => pushes++,
      );
    });
    tearDown(() => db.close());

    test('the first listing only records what already exists', () async {
      cloudList = [manualPhone('d1', await phoneKey(1))];
      await controller.listAdminDevices();
      expect(pushes, 0);
    });

    test('polling the same list again pushes nothing, however often', () async {
      cloudList = [manualPhone('d1', await phoneKey(1))];
      for (var i = 0; i < 5; i++) {
        await controller.listAdminDevices();
      }
      expect(pushes, 0);
    });

    test('a NEW phone pushes once; the next listings stay quiet', () async {
      cloudList = [manualPhone('d1', await phoneKey(1))];
      await controller.listAdminDevices();

      cloudList = [...cloudList, manualPhone('d2', await phoneKey(2))];
      await controller.listAdminDevices();
      expect(pushes, 1);

      await controller.listAdminDevices();
      await controller.listAdminDevices();
      expect(pushes, 1, reason: 'nothing changed since');
    });

    test('a phone trusted by its proof pushes exactly once', () async {
      await controller.listAdminDevices(); // baseline: empty cloud
      cloudList = [await provenPhone('d3', await phoneKey(3))];
      await controller.listAdminDevices();
      // New AND just verified in the same listing: still ONE push.
      expect(pushes, 1);

      await controller.listAdminDevices(); // already trusted: nothing new
      await controller.listAdminDevices();
      expect(pushes, 1);
    });

    test('trusting an already-known phone pushes too', () async {
      await controller.listAdminDevices();
      final pub = await phoneKey(4);
      cloudList = [manualPhone('d4', pub)]; // seen first without a proof
      await controller.listAdminDevices();
      expect(pushes, 1, reason: 'new phone');

      cloudList = [await provenPhone('d4', pub)]; // then the proof arrives
      await controller.listAdminDevices();
      expect(pushes, 2, reason: 'trusted now');
    });
  });

  group('scheduler: cycles never overlap', () {
    late AppDatabase db;
    late CloudSyncScheduler scheduler;
    var started = 0;
    var active = 0;
    var maxActive = 0;
    final gates = <Future<void>>[];

    setUp(() async {
      started = active = maxActive = 0;
      gates.clear();
      db = AppDatabase.forTesting();
      final secure = _Secure()..values[CloudLinkConfigStore.secretKey] = 'k' * 43;
      await _enableLink(db);
      scheduler = CloudSyncScheduler.instance
        ..attachForTests(
          db,
          _Accounting(),
          CloudLinkConfigStore(db, readSecret: secure.read, writeSecret: secure.write),
        )
        ..debugRun = (config) async {
          started++;
          active++;
          if (active > maxActive) maxActive = active;
          if (gates.length >= started) await gates[started - 1];
          active--;
          return CloudSyncRunResult();
        };
    });

    tearDown(() async {
      scheduler.debugRun = null;
      await db.close();
    });

    test('requests during a run collapse into ONE follow-up run', () async {
      final first = Completer<void>();
      gates.add(first.future);

      final running = scheduler.syncNow();
      await pumpEventQueue();
      expect(started, 1);

      await scheduler.syncSoon();
      await scheduler.syncSoon();
      await scheduler.syncSoon();
      await pumpEventQueue();
      expect(started, 1, reason: 'no second cycle while the first runs');

      first.complete();
      await running;
      await pumpEventQueue();
      expect(started, 2, reason: 'exactly one follow-up for the three requests');
      expect(maxActive, 1, reason: 'never two cycles at once');

      await pumpEventQueue();
      expect(started, 2, reason: 'and then it stays quiet');
    });

    test('the timer or a manual syncNow during a run never starts a second cycle', () async {
      final first = Completer<void>();
      gates.add(first.future);

      final running = scheduler.syncNow();
      await pumpEventQueue();
      expect(await scheduler.syncNow(), isNull, reason: 'skipped while one runs');
      await scheduler.syncSoon();
      await pumpEventQueue();
      expect(started, 1);
      expect(maxActive, 1, reason: 'never two cycles at once');

      first.complete();
      await running;
      await pumpEventQueue();
      expect(maxActive, 1);
    });

    test('with nothing running, one request is one run', () async {
      await scheduler.syncSoon();
      await pumpEventQueue();
      expect(started, 1);
      await pumpEventQueue();
      expect(started, 1);
    });
  });
}
