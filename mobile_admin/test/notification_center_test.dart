import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_admin/notifications/app_notification.dart';
import 'package:picpos_admin/notifications/notification_center.dart';
import 'package:picpos_admin/screens/notifications_page.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'reports_fixture.dart';
import 'support.dart';

final _t0 = DateTime.utc(2026, 5, 1, 12);

Map<String, Object?> _approval(String ref, String summary) => {
  'ref': ref,
  'draftId': int.parse(ref),
  'branchId': 1,
  'expectedVersion': 0,
  'summary': summary,
};

SignedPayload _approvals(List<Map<String, Object?>> items, {String scope = 'all'}) =>
    snap(SnapshotKinds.approvalsSalesReturns, scope, {'count': items.length, 'items': items}, asOf: _t0);

VerifiedSnapshots _read(
  List<SignedPayload> items, {
  Duration? officeSilence,
  DateTime? serverTime,
  int rejected = 0,
}) {
  final server = serverTime ?? _t0;
  return VerifiedSnapshots(
    items: items,
    rejected: rejected,
    serverTime: server,
    desktopLastSeenAt: officeSilence == null ? server : server.subtract(officeSilence),
  );
}

NotificationCenter _center(MemorySecretStore store, {DateTime? phoneNow}) =>
    NotificationCenter(store, now: () => phoneNow ?? _t0);

List<NotificationKind> _kinds(NotificationCenter c) => [for (final n in c.items) n.kind];

void main() {
  setUpAll(loadTestFonts);

  group('new approval requests', () {
    test('the first list read is the baseline: no notification', () async {
      final c = _center(MemorySecretStore());
      await c.observe(_read([_approvals([_approval('11', 'D-11'), _approval('12', 'D-12')])]));
      expect(c.items, isEmpty);
      expect(c.unread, 0);
    });

    test('one notification per new item, never repeated on later refreshes', () async {
      final c = _center(MemorySecretStore());
      await c.observe(_read([_approvals([_approval('11', 'D-11')])]));
      final grown = _read([_approvals([_approval('11', 'D-11'), _approval('12', 'D-12')])]);
      await c.observe(grown);
      await c.observe(grown);
      await c.observe(grown);
      expect(_kinds(c), [NotificationKind.approval]);
      expect(c.items.single.arg, contains('D-12'));
      expect(c.items.single.sub, SnapshotKinds.approvalsSalesReturns);
      // A second new item adds exactly one more.
      await c.observe(_read([_approvals([_approval('11', 'D-11'), _approval('12', 'D-12'), _approval('13', 'D-13')])]));
      expect(c.items, hasLength(2));
      // An item that leaves and comes back (an older snapshot) is not news.
      await c.observe(_read([_approvals([_approval('11', 'D-11')])]));
      await c.observe(grown);
      expect(c.items, hasLength(2));
    });

    test('the same item in `all` and in its branch scope counts once', () async {
      final c = _center(MemorySecretStore());
      await c.observe(_read([_approvals([])]));
      await c.observe(_read([
        _approvals([_approval('21', 'D-21')]),
        _approvals([_approval('21', 'D-21')], scope: 'branch:1'),
      ]));
      expect(c.items, hasLength(1));
    });
  });

  group('office offline (the cloud\'s clock, never the phone\'s)', () {
    test('29 minutes of silence raises nothing, 30 raises one with the minutes', () async {
      final c = _center(MemorySecretStore());
      await c.observe(_read(const [], officeSilence: const Duration(minutes: 29)));
      expect(c.items, isEmpty);
      await c.observe(_read(const [], officeSilence: const Duration(minutes: 30)));
      expect(_kinds(c), [NotificationKind.officeOffline]);
      expect(c.items.single.minutes, 30);
      // Still offline at the next refreshes: not raised again.
      await c.observe(_read(const [], officeSilence: const Duration(minutes: 35)));
      await c.observe(_read(const [], officeSilence: const Duration(minutes: 40)));
      expect(c.items, hasLength(1));
      // Back, then gone again: a new episode raises a new one.
      await c.observe(_read(const [], officeSilence: const Duration(minutes: 1)));
      await c.observe(_read(const [], officeSilence: const Duration(minutes: 50), serverTime: _t0.add(const Duration(hours: 2))));
      expect(c.items, hasLength(2));
    });

    test('a wrong phone clock changes nothing: the gap is server time minus last seen', () async {
      // Phone clock a day ahead and a year behind: same answer both times.
      for (final phone in [_t0.add(const Duration(days: 1)), _t0.subtract(const Duration(days: 365))]) {
        final fresh = _center(MemorySecretStore(), phoneNow: phone);
        await fresh.observe(_read(const [], officeSilence: const Duration(minutes: 5)));
        expect(fresh.items.where((n) => n.kind == NotificationKind.officeOffline), isEmpty, reason: '$phone, 5 min');
        final gone = _center(MemorySecretStore(), phoneNow: phone);
        await gone.observe(_read(const [], officeSilence: const Duration(minutes: 31)));
        expect(gone.items.where((n) => n.kind == NotificationKind.officeOffline), hasLength(1), reason: '$phone, 31 min');
      }
    });

    test('without the cloud\'s serverTime nothing is guessed from the phone clock', () async {
      final c = _center(MemorySecretStore(), phoneNow: _t0.add(const Duration(days: 3)));
      await c.observe(VerifiedSnapshots(
        items: const [],
        rejected: 0,
        desktopLastSeenAt: _t0.subtract(const Duration(hours: 5)),
      ));
      expect(c.items.where((n) => n.kind == NotificationKind.officeOffline), isEmpty);
    });
  });

  group('stale and unverified data', () {
    test('a snapshot older than 15 minutes (server time) raises «بيانات قديمة» once', () async {
      final c = _center(MemorySecretStore());
      final items = [snap(SnapshotKinds.kpiToday, 'all', {}, asOf: _t0)];
      await c.observe(_read(items, serverTime: _t0.add(const Duration(minutes: 15))));
      expect(c.items, isEmpty, reason: '15 minutes is not older than 15');
      await c.observe(_read(items, serverTime: _t0.add(const Duration(minutes: 16))));
      await c.observe(_read(items, serverTime: _t0.add(const Duration(minutes: 20))));
      expect(_kinds(c), [NotificationKind.staleData]);
      expect(c.items.single.minutes, 16);
    });

    test('rejected snapshots raise «تعذّر التحقق» once per episode', () async {
      final c = _center(MemorySecretStore());
      await c.observe(_read(const [], rejected: 2));
      await c.observe(_read(const [], rejected: 2));
      expect(_kinds(c), [NotificationKind.unverified]);
      await c.observe(_read(const [], serverTime: _t0.add(const Duration(minutes: 1))));
      await c.observe(_read(const [], rejected: 1, serverTime: _t0.add(const Duration(minutes: 2))));
      expect(_kinds(c), [NotificationKind.unverified, NotificationKind.unverified]);
    });
  });

  group('command outcomes', () {
    test('executed and refused (with the reason), once per command id', () async {
      final c = _center(MemorySecretStore());
      await c.recordCommandEvent(commandId: 'c1', status: 'done');
      await c.recordCommandEvent(commandId: 'c1', status: 'done');
      await c.recordCommandEvent(commandId: 'c2', status: 'rejected', reason: 'permission_denied');
      await c.recordCommandEvent(commandId: 'c3', status: 'queued');
      expect(_kinds(c), [NotificationKind.commandRejected, NotificationKind.commandDone]);
      expect(c.items.first.arg, 'permission_denied');
    });
  });

  group('command log events (CON-S)', () {
    CommandHistoryEntry entry(String id, RemoteStatus status, {String? reason, Duration age = const Duration(hours: 1)}) =>
        CommandHistoryEntry(id: id, type: 'approve.sales_return_draft', params: const {}, status: status, createdAt: _t0.subtract(age), reason: reason);

    test('«نُفِّذ» / «رُفض: السبب» once per command however often the log is read', () async {
      final store = MemorySecretStore();
      final c = _center(store);
      final log = [entry('a', RemoteStatus.done), entry('b', RemoteStatus.rejected, reason: 'period_closed')];
      for (var i = 0; i < 4; i++) {
        await c.observeCommands(log);
      }
      expect(_kinds(c), [NotificationKind.commandRejected, NotificationKind.commandDone]);
      expect(c.items.first.arg, 'period_closed');
      // A restart and a new read: still once.
      final again = _center(store);
      await again.observeCommands(log);
      expect(again.items, hasLength(2));
      // The same command announced by the approvals page is not repeated.
      await again.recordCommandEvent(commandId: 'a', status: 'done');
      expect(again.items, hasLength(2));
    });

    test('a command read as done after the list dropped its notification is not announced again', () async {
      final c = _center(MemorySecretStore());
      await c.observeCommands([entry('old', RemoteStatus.done)]);
      for (var i = 0; i < 100; i++) {
        await c.recordCommandEvent(commandId: 'n$i', status: 'done');
      }
      expect(c.items.any((n) => n.id == 'cmd:old'), isFalse);
      await c.observeCommands([entry('old', RemoteStatus.done)]);
      expect(c.items.any((n) => n.id == 'cmd:old'), isFalse, reason: 'seen: not news');
    });

    test('only final states of recent commands count; a cancel by the user is silent', () async {
      final c = _center(MemorySecretStore());
      await c.observeCommands([
        entry('q', RemoteStatus.queued),
        entry('d', RemoteStatus.delivered),
        entry('x', RemoteStatus.executing),
        entry('c', RemoteStatus.expired, reason: 'cancelled'),
        entry('ancient', RemoteStatus.done, age: const Duration(days: 30)),
      ]);
      expect(c.items, isEmpty);
      await c.observeCommands([entry('e', RemoteStatus.expired)]);
      expect(_kinds(c), [NotificationKind.commandExpired]);
    });

    test('a command that was queued and later ends is announced when it ends', () async {
      final c = _center(MemorySecretStore());
      await c.observeCommands([entry('a', RemoteStatus.queued)]);
      expect(c.items, isEmpty);
      await c.observeCommands([entry('a', RemoteStatus.done)]);
      await c.observeCommands([entry('a', RemoteStatus.done)]);
      expect(_kinds(c), [NotificationKind.commandDone]);
    });

    test('wipe forgets which commands were announced', () async {
      final c = _center(MemorySecretStore());
      await c.observeCommands([entry('a', RemoteStatus.done)]);
      await c.wipe();
      await c.observeCommands([entry('a', RemoteStatus.done)]);
      expect(c.items, hasLength(1));
    });
  });

  group('storage', () {
    test('only the last 100 are kept', () async {
      final c = _center(MemorySecretStore());
      for (var i = 0; i < 130; i++) {
        await c.recordCommandEvent(commandId: 'c$i', status: 'done');
      }
      expect(c.items, hasLength(100));
      expect(c.items.first.id, 'cmd:c129', reason: 'newest first');
      expect(c.items.any((n) => n.id == 'cmd:c29'), isFalse);
      expect(c.items.any((n) => n.id == 'cmd:c30'), isTrue);
    });

    test('save and restore: items, read flags and the seen list survive a restart', () async {
      final store = MemorySecretStore();
      final a = _center(store);
      await a.observe(_read([_approvals([_approval('11', 'D-11')])]));
      await a.observe(_read([_approvals([_approval('11', 'D-11'), _approval('12', 'D-12')])]));
      await a.recordCommandEvent(commandId: 'c1', status: 'done');
      await a.markRead(a.items.last.id);
      expect(a.unread, 1);
      expect(store.values.containsKey(NotificationCenter.storageKey), isTrue);

      final b = _center(store);
      await b.load();
      expect([for (final n in b.items) n.id], [for (final n in a.items) n.id]);
      expect(b.unread, 1);
      expect(b.items.last.read, isTrue);
      // The restarted phone does not announce D-12 again.
      await b.observe(_read([_approvals([_approval('11', 'D-11'), _approval('12', 'D-12')])]));
      expect(b.items, hasLength(2));
    });

    test('marking read lowers the unread count', () async {
      final c = _center(MemorySecretStore());
      await c.recordCommandEvent(commandId: 'a', status: 'done');
      await c.recordCommandEvent(commandId: 'b', status: 'done');
      expect(c.unread, 2);
      await c.markRead('cmd:a');
      expect(c.unread, 1);
      await c.markAllRead();
      expect(c.unread, 0);
    });

    test('a damaged record starts empty instead of failing', () async {
      final store = MemorySecretStore()..values[NotificationCenter.storageKey] = '{not json';
      final c = _center(store);
      await c.load();
      expect(c.items, isEmpty);
    });

    test('wipe of the phone removes every notification and the stored copy', () async {
      final store = MemorySecretStore();
      final session = AdminSession(store);
      await session.notifications.recordCommandEvent(commandId: 'c1', status: 'done');
      await session.notifications.observe(_read([_approvals([_approval('11', 'D-11')])]));
      expect(store.values.containsKey(NotificationCenter.storageKey), isTrue);
      await session.wipe();
      expect(store.values.containsKey(NotificationCenter.storageKey), isFalse);
      expect(session.notifications.items, isEmpty);
      expect(session.notifications.unread, 0);
      // Nothing from before comes back from the store either.
      final again = _center(store);
      await again.load();
      expect(again.items, isEmpty);
    });
  });

  group('wired into the session', () {
    test('a refresh derives notifications; reading the same answer again adds none', () async {
      final signer = await PayloadSigner.fromSeed(List<int>.filled(32, 5));
      final key = await signer.publicKeyBase64();
      final now = DateTime.now().toUtc();
      Future<Map<String, Object?>> approvals(List<Map<String, Object?>> list) => buildSignedSnapshot(
        signer,
        kind: SnapshotKinds.approvalsSalesReturns,
        scope: 'all',
        asOf: now,
        data: {'count': list.length, 'items': list},
      );
      var body = {
        'items': [await approvals([_approval('11', 'D-11')])],
        'desktop': {'lastSeenAt': now.millisecondsSinceEpoch},
        'serverTime': now.millisecondsSinceEpoch,
      };
      final session = AdminSession(
        MemorySecretStore(),
        clientFactory: (url, credentials) => CloudManageClient(
          transport: FakeTransport(TransportKind.cloud, handler: (_) => ApiResponse(200, jsonEncode(body))),
          headers: const ApiHeaderBuilder(appVersion: 'test'),
          credentials: credentials,
        ),
      );
      session.client = CloudManageClient(
        transport: FakeTransport(TransportKind.cloud, handler: (_) => ApiResponse(200, jsonEncode(body))),
        headers: const ApiHeaderBuilder(appVersion: 'test'),
        credentials: const ApiCredentials(deviceId: 'd', deviceToken: 't', sessionToken: 's'),
      );
      session.verifier = PayloadVerifier.fromBase64(key);
      await session.refresh();
      expect(session.snapshots!.items, hasLength(1));
      expect(session.notifications.items, isEmpty, reason: 'first read = baseline');
      body = {...body, 'items': [await approvals([_approval('11', 'D-11'), _approval('12', 'D-12')])]};
      await session.refresh();
      await session.refresh();
      expect(session.notifications.items, hasLength(1));
      expect(session.notifications.unread, 1);
    });
  });

  group('screen and tab badge', () {
    testWidgets('the owner is told plainly that nothing arrives while the app is closed', (tester) async {
      setSurface(tester, kPhone);
      final session = AdminSession(MemorySecretStore());
      await tester.pumpWidget(PicPosAdminApp(
        settings: PicPosAppSettings(locale: const Locale('ar')),
        session: session,
        startInShell: true,
        initialDestination: 4,
      ));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationsPage), findsOneWidget);
      expect(find.text('لا تصل الإشعارات والتطبيق مغلق'), findsOneWidget);
      expect(find.text('لا توجد إشعارات'), findsOneWidget);
    });

    testWidgets('items are worded in the language, refusal shows its reason, tap marks read', (tester) async {
      setSurface(tester, kPhone);
      final session = AdminSession(MemorySecretStore());
      await session.notifications.recordCommandEvent(commandId: 'c1', status: 'done');
      await session.notifications.recordCommandEvent(commandId: 'c2', status: 'rejected', reason: 'permission_denied');
      await session.notifications.observe(_read(const [], officeSilence: const Duration(minutes: 45)));
      await tester.pumpWidget(PicPosAdminApp(
        settings: PicPosAppSettings(locale: const Locale('ar')),
        session: session,
        startInShell: true,
        initialDestination: 4,
      ));
      await tester.pumpAndSettle();
      expect(find.text('نُفِّذ أمرك'), findsOneWidget);
      expect(find.textContaining('رُفض أمرك: '), findsOneWidget);
      expect(find.text('المكتب غير متصل منذ 45 دقيقة'), findsOneWidget);
      expect(find.text('غير المقروء: 3'), findsOneWidget);
      await tester.tap(find.byKey(const Key('notification.cmd:c1')));
      await tester.pumpAndSettle();
      expect(find.text('غير المقروء: 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('notifications.markAllRead')));
      await tester.pumpAndSettle();
      expect(session.notifications.unread, 0);
    });

    testWidgets('the tab shows the unread count and drops it once read', (tester) async {
      setSurface(tester, kPhone);
      final session = AdminSession(MemorySecretStore());
      await session.notifications.recordCommandEvent(commandId: 'c1', status: 'done');
      await session.notifications.recordCommandEvent(commandId: 'c2', status: 'done');
      await tester.pumpWidget(PicPosAdminApp(
        settings: PicPosAppSettings(locale: const Locale('ar')),
        session: session,
        startInShell: true,
      ));
      await tester.pumpAndSettle();
      final bar = find.byType(NavigationBar);
      expect(find.descendant(of: bar, matching: find.text('النشاط (2)')), findsOneWidget);
      await session.notifications.markAllRead();
      await tester.pumpAndSettle();
      expect(find.descendant(of: bar, matching: find.text('النشاط')), findsOneWidget);
      expect(find.descendant(of: bar, matching: find.textContaining('(')), findsNothing);
    });
  });
}
