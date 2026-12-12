import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_api_client/picpos_api_client.dart' show UrlPolicy;
import 'package:picpos_van/data/cloud_api.dart';
import 'package:picpos_van/data/local_store.dart';
import 'package:picpos_van/domain/sale_math.dart';
import 'package:picpos_van/l10n/strings.dart';

import 'support/fakes.dart';

/// REP-1 (ن-24): a build older than the cloud's minimum is refused with an
/// explicit code; the pending documents stay on the device and the screen
/// says «يلزم تحديث التطبيق» instead of a raw code.
void main() {
  CartLine bread() => CartLine(productGlobalId: 'p2', name: 'b', unitPrice: 1, taxRate: 0);
  DeviceCredentials creds() =>
      DeviceCredentials(baseUrl: 'https://cloud.example.com', deviceId: 'd', deviceToken: 't');

  test('kAppVersion matches mobile/pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(r'^version:\s*([0-9.]+)', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(kAppVersion, version);
  });

  test('every cloud call carries x-app-version; a 426 surfaces as app_update_required', () async {
    final seen = <Map<String, String>>[];
    final client = MockClient((http.Request r) async {
      seen.add(r.headers);
      return http.Response('{"error":"app_update_required","message":"minimum app version is 0.2.0"}', 426);
    });
    final api = HttpCloudApi(client, UrlPolicy.release);
    await expectLater(
        api.push(creds(), 's', const [{'globalId': 'g'}]),
        throwsA(isA<CloudApiException>()
            .having((e) => e.status, 'status', 426)
            .having((e) => e.code, 'code', kAppUpdateRequired)));
    expect(seen.single['x-app-version'], kAppVersion);
  });

  test('the update-required message exists in both languages and is not the raw code', () {
    for (final locale in const [Locale('ar'), Locale('en')]) {
      final text = S(locale).t('appUpdateRequired');
      expect(text, isNot('appUpdateRequired'));
      expect(text, isNot(contains(kAppUpdateRequired)));
    }
    expect(S(const Locale('ar')).t('appUpdateRequired'), contains('تحديث التطبيق'));
  });

  test('refused sync: documents stay pending on the device and the error is the update code', () async {
    final (c, api) = await readyController();
    final entry = await c.createSale(customerGlobalId: 'c2', lines: [bread()], paid: 1);

    api.failWith = kAppUpdateRequired;
    expect(await c.syncNow(), isFalse);
    expect(c.lastSyncError, kAppUpdateRequired);
    expect(c.isPaired, isTrue, reason: 'not wiped / not unpaired');
    expect((await c.store.outbox()).single.status, OutboxStatus.pending);
    expect(api.pushed, isEmpty);

    api.failWith = null; // the app was updated
    expect(await c.syncNow(), isTrue);
    expect(api.pushed.expand((b) => b).map((d) => d['globalId']), [entry.globalId]);
    expect((await c.store.outbox()).single.status, OutboxStatus.accepted);
  });
}
