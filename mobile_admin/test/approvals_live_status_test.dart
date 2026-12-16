import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/screens/approvals_page.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';
import 'support_signing.dart';

/// Defects 352 / 353: the approvals screen must show a command's outcome and
/// new approvals without the user pressing «تحديث» elsewhere.
///
/// The fake cloud answers with exactly what `server/lib/src/service/
/// admin_commands.dart` returns (`_jsonRow`): `id`, `status`, `result` (only
/// when set), `reason` (only when set), `expiresAt` (ISO-8601 UTC) and
/// `serverTime` (epoch ms). `POST /manage/commands` answers 202, `GET
/// /manage/commands/{id}` answers 200 at once (the server ignores `waitMs`
/// there), `GET /manage/snapshots` answers `{items, serverTime}`.
class _Cloud {
  _Cloud(this.phone, this.signer, this.items);

  final ReadyPhone phone;
  final PayloadSigner signer;

  /// Approval rows by snapshot kind, as the office computer last published.
  Map<String, List<Map<String, Object?>>> items;

  String commandStatus = 'queued';
  String? commandReason;
  Object? commandFailure;
  Map<String, Object?>? snapshotBody;
  final transportLog = <String>[];

  int get commandReads =>
      transportLog.where((p) => p.startsWith('GET /manage/commands/')).length;
  int get snapshotReads =>
      transportLog.where((p) => p == 'GET /manage/snapshots').length;

  Future<void> publish(
    Map<String, List<Map<String, Object?>>> next,
  ) async {
    items = next;
    final asOf = DateTime.utc(2026, 12, 16, 9);
    snapshotBody = {
      'items': [
        for (final entry in next.entries)
          await buildSignedSnapshot(
            signer,
            kind: entry.key,
            scope: 'all',
            asOf: asOf,
            data: {'items': entry.value},
          ),
        await buildSignedSnapshot(
          signer,
          kind: SnapshotKinds.adminDevices,
          scope: 'all',
          asOf: asOf,
          data: {
            'devices': [
              AdminDeviceEntry(
                deviceId: ReadyPhone.deviceId,
                fingerprint: phone.session.deviceFingerprint!,
                verifiedAt: 1,
              ).toJson(),
            ],
            'capabilities': [AdminCapabilities.commandsV2],
          },
        ),
      ],
      'serverTime': DateTime.now().millisecondsSinceEpoch,
    };
  }

  Map<String, Object?> row(String id) => {
    'id': id,
    'status': commandStatus,
    if (commandStatus == 'done') 'result': <String, Object?>{},
    'reason': ?commandReason,
    'expiresAt': DateTime.now()
        .toUtc()
        .add(const Duration(days: 7))
        .toIso8601String(),
    'serverTime': DateTime.now().millisecondsSinceEpoch,
  };

  ApiResponse handle(ApiRequest r) {
    transportLog.add('${r.method} ${r.path}');
    if (r.method == 'GET' && r.path == ManageRoutes.snapshots) {
      return ApiResponse(200, jsonEncode(snapshotBody));
    }
    if (r.method == 'POST' && r.path == ManageRoutes.commands) {
      final id = ((r.body as Map)['envelope'] as Map)['id'] as String;
      return ApiResponse(202, jsonEncode(row(id)));
    }
    if (r.method == 'GET' && r.path.startsWith('/manage/commands/')) {
      final failure = commandFailure;
      if (failure != null) throw failure;
      return ApiResponse(200, jsonEncode(row(r.path.split('/').last)));
    }
    return const ApiResponse(404, '{"error":"not_found"}');
  }
}

Map<String, List<Map<String, Object?>>> _oneReturn([
  String id = 'sr1',
  String ref = 'SR-1',
]) => {
  SnapshotKinds.approvalsSalesReturns: [
    {'draftId': id, 'ref': ref, 'summary': 'Sales return $ref', 'status': 'draft'},
  ],
};

void main() {
  setUpAll(loadTestFonts);

  Future<(_Cloud, AdminSession)> mount(
    WidgetTester tester, {
    Map<String, List<Map<String, Object?>>>? items,
  }) async {
    setSurface(tester, kTablet);
    late _Cloud cloud;
    final transport = FakeTransport(
      TransportKind.cloud,
      handler: (r) => cloud.handle(r),
    );
    final start = items ?? _oneReturn();
    final phone = (await tester.runAsync(
      () => ReadyPhone.create(
        transport: transport,
        grants: const ['sales_return_approve'],
        items: start,
      ),
    ))!;
    final signer = phone.desktopSigner;
    cloud = _Cloud(phone, signer, start);
    await tester.runAsync(() async {
      await cloud.publish(start);
      phone.session.verifier = PayloadVerifier.fromBase64(
        await signer.publicKeyBase64(),
      );
    });
    phone.session.commandPinWindow.open();
    await tester.pumpWidget(
      PicPosMaterialApp(
        key: UniqueKey(),
        settings: PicPosAppSettings(locale: const Locale('ar')),
        title: (_) => 'Test',
        home: Scaffold(body: ApprovalsPage(session: phone.session)),
      ),
    );
    await tester.pump();
    return (cloud, phone.session);
  }

  Future<void> approveFirst(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.check_circle_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'موافقة').last);
    await tester.pumpAndSettle();
  }

  // Lets a timer fire and the work it started (a real signature check)
  // finish, which needs the real event loop.
  Future<void> advance(WidgetTester tester, Duration by) async {
    await tester.pump(by);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump();
  }

  group('353: the card follows the command to its final state', () {
    testWidgets('queued -> done turns «بانتظار» into «تم الاعتماد», then leaves the list', (
      tester,
    ) async {
      final (cloud, _) = await mount(tester);
      await approveFirst(tester);
      expect(find.textContaining('بانتظار جهاز المكتب'), findsOneWidget);
      expect(find.text('تحديث الحالة'), findsOneWidget);

      // The office computer executes; the approval leaves its next snapshot.
      cloud.commandStatus = 'done';
      await tester.runAsync(() => cloud.publish(const {}));
      await advance(tester, kCommandPollFast);

      expect(find.textContaining('تم الاعتماد'), findsOneWidget);
      expect(find.textContaining('بانتظار جهاز المكتب'), findsNothing);
      expect(find.text('تحديث الحالة'), findsNothing);

      await advance(tester, kDoneLinger);
      await advance(tester, const Duration(milliseconds: 100));
      expect(find.textContaining('SR-1'), findsNothing);
      expect(find.text('لا توجد موافقات معلّقة'), findsOneWidget);
    });

    testWidgets('a stale snapshot never brings the approved card back with live buttons', (
      tester,
    ) async {
      final (cloud, _) = await mount(tester);
      await approveFirst(tester);
      cloud.commandStatus = 'done'; // the snapshot still lists SR-1
      await advance(tester, kCommandPollFast);
      await advance(tester, kDoneLinger);
      await advance(tester, kApprovalsPoll);
      expect(find.textContaining('SR-1'), findsNothing);
      expect(find.byIcon(Icons.check_circle_outline), findsNothing);
    });

    for (final (reason, text) in [
      ('execution_failed', 'تعذّر تنفيذ الأمر على جهاز المكتب'),
      ('no_cash_safe', 'لا توجد خزنة نقدية صالحة'),
      ('executor_rejected', 'رفض جهاز المكتب الأمر'),
    ]) {
      testWidgets('rejected($reason) shows a readable reason and keeps the card', (
        tester,
      ) async {
        final (cloud, _) = await mount(tester);
        await approveFirst(tester);
        cloud.commandStatus = 'rejected';
        cloud.commandReason = reason;
        await advance(tester, kCommandPollFast);
        expect(find.textContaining(text), findsOneWidget);
        expect(find.textContaining(reason), findsNothing);
        expect(find.textContaining('بانتظار جهاز المكتب'), findsNothing);
        expect(find.textContaining('SR-1'), findsWidgets);
        final reads = cloud.commandReads;
        await advance(tester, const Duration(minutes: 1));
        expect(cloud.commandReads, reads, reason: 'a final state ends the polling');
      });
    }

    testWidgets('«تحديث الحالة» reads the cloud and updates the card at once', (
      tester,
    ) async {
      final (cloud, _) = await mount(tester);
      await approveFirst(tester);
      cloud.commandStatus = 'done';
      final before = cloud.commandReads;
      await tester.tap(find.text('تحديث الحالة'));
      await tester.pumpAndSettle();
      expect(cloud.commandReads, greaterThan(before));
      expect(find.textContaining('تم الاعتماد'), findsOneWidget);
      expect(find.textContaining('بانتظار جهاز المكتب'), findsNothing);
    });

    testWidgets('a failed status read is shown, not hidden behind «بانتظار»', (
      tester,
    ) async {
      final (cloud, _) = await mount(tester);
      await approveFirst(tester);
      cloud.commandFailure = ApiError.network(StateError('offline'));
      await tester.tap(find.text('تحديث الحالة'));
      await tester.pumpAndSettle();
      expect(find.textContaining('تعذّر الاتصال'), findsOneWidget);
      expect(find.textContaining('بانتظار جهاز المكتب'), findsNothing);
    });

    testWidgets('polls every 2 s for 30 s, then every 10 s', (tester) async {
      final (cloud, _) = await mount(tester);
      await approveFirst(tester);
      var base = cloud.commandReads;
      for (var i = 0; i < 15; i++) {
        await advance(tester, kCommandPollFast);
      }
      expect(cloud.commandReads - base, 15);
      base = cloud.commandReads;
      for (var i = 0; i < 10; i++) {
        await advance(tester, kCommandPollFast);
      }
      expect(cloud.commandReads - base, 2);
    });

    testWidgets('leaving the screen stops the polling', (tester) async {
      final (cloud, _) = await mount(tester);
      await approveFirst(tester);
      await advance(tester, kCommandPollFast);
      final reads = cloud.commandReads;
      final snaps = cloud.snapshotReads;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 2));
      expect(cloud.commandReads, reads);
      expect(cloud.snapshotReads, snaps);
    });
  });

  group('352: new approvals appear without pressing «تحديث» elsewhere', () {
    testWidgets('a sales return that reaches the snapshot shows up by itself', (
      tester,
    ) async {
      final (cloud, _) = await mount(tester, items: const {});
      expect(find.text('لا توجد موافقات معلّقة'), findsOneWidget);
      await tester.runAsync(() => cloud.publish(_oneReturn('sr9', 'SR-9')));
      await advance(tester, kApprovalsPoll);
      expect(find.textContaining('SR-9'), findsWidgets);
      expect(find.text('لا توجد موافقات معلّقة'), findsNothing);
      expect(cloud.snapshotReads, 1);
    });

    testWidgets('re-reading never erases the card of a pending command', (
      tester,
    ) async {
      final (cloud, _) = await mount(tester);
      await approveFirst(tester);
      expect(find.textContaining('بانتظار جهاز المكتب'), findsOneWidget);
      // the next snapshot no longer lists the item while the command waits
      await tester.runAsync(() => cloud.publish(const {}));
      await advance(tester, kApprovalsPoll);
      expect(cloud.snapshotReads, greaterThanOrEqualTo(1));
      expect(find.textContaining('SR-1'), findsWidgets);
      expect(find.textContaining('بانتظار جهاز المكتب'), findsOneWidget);
    });

    testWidgets('pull-to-refresh and the refresh button read the snapshot', (
      tester,
    ) async {
      final (cloud, _) = await mount(tester, items: const {});
      await tester.runAsync(() => cloud.publish(_oneReturn('sr7', 'SR-7')));
      await tester.tap(find.byTooltip('تحديث'));
      await advance(tester, const Duration(milliseconds: 50));
      expect(find.textContaining('SR-7'), findsWidgets);

      await tester.runAsync(() => cloud.publish(_oneReturn('sr8', 'SR-8')));
      final reads = cloud.snapshotReads;
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await advance(tester, const Duration(seconds: 1));
      await advance(tester, const Duration(seconds: 1));
      expect(cloud.snapshotReads, greaterThan(reads));
      expect(find.textContaining('SR-8'), findsWidgets);
    });

    testWidgets('no reads while the app is in the background', (tester) async {
      final (cloud, _) = await mount(tester);
      await approveFirst(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      final snaps = cloud.snapshotReads;
      final cmds = cloud.commandReads;
      await tester.pump(const Duration(minutes: 2));
      expect(cloud.snapshotReads, snaps);
      expect(cloud.commandReads, cmds);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await advance(tester, const Duration(milliseconds: 50));
      expect(cloud.snapshotReads, greaterThan(snaps));
      expect(cloud.commandReads, greaterThan(cmds));
    });
  });
}
