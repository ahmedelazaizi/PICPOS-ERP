// URG-1 (م-ح-35): no unpair path deletes unsent operations. A manual unpair is
// refused while any exist (clear message, nothing wiped); an office revocation
// keeps them and shows a permanent alert; they are dropped only after being
// sent or by an explicit, logged decision.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_warehouse/screens/onboarding_page.dart';
import 'package:picpos_warehouse/session/wh_session.dart';
import 'package:picpos_warehouse/store/wh_local_store.dart';
import 'package:picpos_warehouse/sync/wh_outbox.dart';

import 'docs_flow_test.dart' show kClerk, openApp, signedIn;
import 'fake_office.dart';

Future<(WhSession, WhLocalStore, WhOutbox, MemorySecretStore, List<int>)> _phone(FakeOffice office) async {
  final secrets = MemorySecretStore();
  final wipes = <int>[];
  final store = WhLocalStore.memory();
  final session = office.session(secrets, onWipe: () async {
    wipes.add(1);
    await store.wipe();
  });
  await session.restore();
  await session.pair(PairingPayload.parse(office.qr()));
  await session.login('ali', 'pw');
  return (session, store, WhOutbox(store, session, WhSyncState()), secrets, wipes);
}

void main() {
  test('manual unpair with 2 unsent operations: refused, nothing is wiped', () async {
    final office = FakeOffice();
    final (session, store, outbox, secrets, wipes) = await _phone(office);
    await outbox.enqueue('voucher_create', '/api/m1/wh/vouchers', {'globalId': 'v1'});
    await outbox.enqueue('voucher_create', '/api/m1/wh/vouchers', {'globalId': 'v2'});

    expect(await session.tryUnpair(), 2);
    expect(session.paired, isTrue);
    expect(wipes, isEmpty);
    expect(await secrets.read('wh.deviceToken'), isNotNull);
    expect(await store.store.outbox(), hasLength(2));

    // the lower-level wipe never drops them either
    await session.wipe();
    expect(await store.store.outbox(), hasLength(2));
    expect(wipes, isEmpty);
  });

  test('manual unpair with nothing unsent still works as before', () async {
    final office = FakeOffice();
    final (session, _, _, secrets, wipes) = await _phone(office);
    expect(await session.tryUnpair(), 0);
    expect(session.paired, isFalse);
    expect(wipes, hasLength(1));
    expect(await secrets.read('wh.deviceToken'), isNull);
  });

  test('accepted and dismissed operations do not block; rejected-not-dismissed does', () async {
    final office = FakeOffice();
    final (session, store, outbox, _, _) = await _phone(office);
    final id = await outbox.enqueue('voucher_create', '/api/m1/wh/vouchers', {'globalId': 'v1'});
    final e = (await store.store.outbox()).single;
    e.status = OutboxStatus.rejected;
    e.error = 'stale';
    await store.store.updateOutbox(e);
    expect(await session.unsentNow(), 1);
    await outbox.dismiss((await store.store.outboxEntry(id))!);
    expect(await session.unsentNow(), 0);
  });

  test('office revocation keeps the unsent operations; the store is not cleared', () async {
    final office = FakeOffice();
    final (session, store, outbox, secrets, wipes) = await _phone(office);
    await outbox.enqueue('voucher_create', '/api/m1/wh/vouchers', {'globalId': 'v1'});
    office.revoked = true;
    await outbox.drain();
    expect(session.paired, isFalse);
    expect(await secrets.read('wh.deviceToken'), isNull);
    expect(wipes, isEmpty);
    expect((await store.store.outbox()).single.status, OutboxStatus.pending);
    expect(session.retainedUnsent, 1);
    expect(session.unpairNotice!.retainedOperations, 1);
  });

  test('after a restart the unpaired phone still knows it holds unsent operations', () async {
    final office = FakeOffice();
    final (_, store, outbox, secrets, _) = await _phone(office);
    await outbox.enqueue('voucher_create', '/api/m1/wh/vouchers', {'globalId': 'v1'});
    office.revoked = true;
    await outbox.drain();
    final restarted = office.session(secrets)..unsentCount = store.unsentCount;
    await restarted.restore();
    expect(restarted.paired, isFalse);
    expect(restarted.retainedUnsent, 1);
  });

  test('explicit decision: logged first, then the unsent operations are dropped', () async {
    final office = FakeOffice();
    final (session, store, outbox, secrets, wipes) = await _phone(office);
    await outbox.enqueue('voucher_create', '/api/m1/wh/vouchers', {'globalId': 'v1'});
    office.revoked = true;
    await outbox.drain();
    await session.discardUnsentByDecision();
    expect(await store.store.outbox(), isEmpty);
    expect(wipes, hasLength(1));
    expect(session.retainedUnsent, 0);
    final log = await secrets.read('wh.discardLog');
    expect(log, allOf(contains('"unsent":1'), contains('explicit')));
  });

  testWidgets('settings: unpair with unsent operations shows the Arabic message and wipes nothing', (tester) async {
    final office = FakeOffice()..permissions = kClerk;
    final session = await signedIn(office);
    final store = WhLocalStore.memory();
    final outbox = WhOutbox(store, session, WhSyncState());
    await outbox.enqueue('voucher_create', '/api/m1/wh/vouchers', {'globalId': 'v1'});
    for (final t in office.transports) {
      t.failWith = const ApiError(kind: ApiErrorKind.network, code: 'network'); // offline: the operation stays queued
    }
    await openApp(tester, office, session: session, store: store);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    final btn = find.byKey(const Key('settings.unpair'));
    expect(btn, findsOneWidget);
    tester.widget<OutlinedButton>(btn).onPressed!();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unpair.confirm')), findsNothing);
    expect(find.text('Cannot unpair: 1 operations have not been sent yet. Send them first or wait for the sync to finish'), findsOneWidget);
    expect(session.paired, isTrue);
    expect(await store.store.outbox(), hasLength(1));
  });

  test('the exact Arabic refusal text is in the string table', () {
    final src = File('lib/l10n/strings.dart').readAsStringSync();
    expect(src, contains('لا يمكن فك الربط: توجد {n} عملية لم تُرسَل بعد. أرسلها أولاً أو انتظر اكتمال المزامنة'));
  });

  testWidgets('pairing screen: permanent alert with unsent operations; the discard asks for confirmation', (tester) async {
    final office = FakeOffice();
    final (session, store, outbox, _, _) = await _phone(office);
    await outbox.enqueue('voucher_create', '/api/m1/wh/vouchers', {'globalId': 'v1'});
    office.revoked = true;
    await outbox.drain();
    await openApp(tester, office, session: session, store: store);
    expect(find.byType(OnboardingPage), findsOneWidget);
    expect(find.byKey(const Key('onboarding.retained')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('onboarding.discard')));
    await tester.tap(find.byKey(const Key('onboarding.discard')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('discard.cancel')));
    await tester.pumpAndSettle();
    expect(await store.store.outbox(), hasLength(1));
    await tester.tap(find.byKey(const Key('onboarding.discard')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('discard.confirm')));
    await tester.pumpAndSettle();
    expect(await store.store.outbox(), isEmpty);
    expect(find.byKey(const Key('onboarding.retained')), findsNothing);
  });
}
