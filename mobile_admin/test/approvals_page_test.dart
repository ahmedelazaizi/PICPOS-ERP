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

enum _ApprovalsMode { readOnly, withActions }

typedef _MountOptions = ({
  List<String> grants,
  FakeHandler? handler,
  Map<String, List<Map<String, Object?>>>? items,
  _ApprovalsMode mode,
});

void main() {
  setUpAll(loadTestFonts);
  late ReadyPhone lastPhone;
  DateTime Function()? clockNow;
  var mountLocale = 'ar';
  setUp(() {
    clockNow = null;
    mountLocale = 'ar';
  });

  final approvalRows = <String, List<Map<String, Object?>>>{
    SnapshotKinds.approvalsSalesReturns: [
      {
        'draftId': 'sr1',
        'ref': 'SR-1',
        'summary': 'Sales return',
        'status': 'draft',
      },
    ],
    SnapshotKinds.approvalsPurchaseReturns: [
      {
        'draftId': 'pr1',
        'ref': 'PR-1',
        'summary': 'Purchase return',
        'status': 'draft',
      },
    ],
    SnapshotKinds.approvalsLeave: [
      {
        'requestId': 'leave1',
        'ref': 'LV-1',
        'summary': 'Leave',
        'status': 'pending',
      },
    ],
    SnapshotKinds.approvalsPayroll: [
      {
        'runId': 'pay1',
        'ref': 'PY-1',
        'summary': 'Payroll',
        'status': 'reviewed',
      },
    ],
    SnapshotKinds.approvalsJournals: [
      {
        'entryId': 'journal1',
        'ref': 'JN-1',
        'summary': 'Journal',
        'status': 'pending',
      },
    ],
  };
  const permissions = [
    'sales_return_approve',
    'purchases_return_approve',
    'hr_leave_approve',
    'hr_payroll_approve',
    'approve_journal',
  ];

  Future<(AdminSession, FakeTransport)> mount(
    WidgetTester tester, {
    _MountOptions options = (
      grants: permissions,
      handler: null,
      items: null,
      mode: _ApprovalsMode.readOnly,
    ),
  }) async {
    final grants = options.grants;
    final handler = options.handler;
    final items = options.items;
    final mode = options.mode;
    final transport = FakeTransport(
      TransportKind.cloud,
      handler:
          handler ??
          (_) {
            return const ApiResponse(
              200,
              '{"status":"done","result":{"ok":true}}',
            );
          },
    );
    // `readOnly` = the office computer has not verified this phone, so
    // `commandsReady` is false and no button may appear.
    final phone = (await tester.runAsync(
      () => ReadyPhone.create(
        transport: transport,
        grants: grants,
        items: items ?? approvalRows,
        verified: mode == _ApprovalsMode.withActions,
        now: clockNow,
      ),
    ))!;
    lastPhone = phone;
    final session = phone.session;
    // Commands need a recent PIN entry (S2); the tests that exercise the
    // PIN gate itself close the window again.
    if (mode == _ApprovalsMode.withActions) session.commandPinWindow.open();
    await tester.pumpWidget(
      PicPosMaterialApp(
        key: UniqueKey(),
        settings: PicPosAppSettings(locale: Locale(mountLocale)),
        title: (_) => 'Test',
        home: Scaffold(
          body: ApprovalsPage(session: session),
        ),
      ),
    );
    return (session, transport);
  }

  testWidgets(
    'shows actions for all five permission grants and hides unauthorized categories',
    (tester) async {
      setSurface(tester, kTablet);
      await mount(
        tester,
        options: (
          grants: permissions,
          handler: null,
          items: null,
          mode: _ApprovalsMode.withActions,
        ),
      );
      expect(find.textContaining('SR-1'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsNWidgets(5));
      expect(find.byIcon(Icons.cancel_outlined), findsNWidgets(5));

      await mount(
        tester,
        options: (
          grants: const ['sales_return_approve'],
          handler: null,
          items: null,
          mode: _ApprovalsMode.withActions,
        ),
      );
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);

      await mount(
        tester,
        options: (
          grants: const ['sales_return_approve'],
          handler: null,
          mode: _ApprovalsMode.withActions,
          items: {
            SnapshotKinds.approvalsSalesReturns: [
              {'ref': 'SR-WITHOUT-ID', 'status': 'draft'},
            ],
          },
        ),
      );
      expect(find.textContaining('SR-WITHOUT-ID'), findsNWidgets(2));
      expect(find.byIcon(Icons.check_circle_outline), findsNothing);
      expect(find.byIcon(Icons.cancel_outlined), findsNothing);
    },
  );

  testWidgets('approval actions are hidden by default', (tester) async {
    setSurface(tester, kTablet);
    final (_, transport) = await mount(tester);
    expect(find.byIcon(Icons.check_circle_outline), findsNothing);
    expect(find.byIcon(Icons.cancel_outlined), findsNothing);
    expect(find.text('تحديث الحالة'), findsNothing);
    expect(find.text('إعادة المحاولة'), findsNothing);
    expect(transport.requests, isEmpty);
  });

  testWidgets('approve requires confirmation before a single POST', (
    tester,
  ) async {
    setSurface(tester, kTablet);
    final (_, transport) = await mount(
      tester,
      options: (
        grants: permissions,
        handler: null,
        items: null,
        mode: _ApprovalsMode.withActions,
      ),
    );
    await tester.tap(find.byIcon(Icons.check_circle_outline).first);
    await tester.pumpAndSettle();
    expect(find.text('تأكيد الموافقة'), findsOneWidget);
    expect(transport.requests.where((r) => r.method == 'POST'), isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'موافقة').last);
    await tester.pumpAndSettle();
    expect(transport.requests.where((r) => r.method == 'POST'), hasLength(1));
    expect(
      jsonEncode(transport.requests.single.body),
      contains('approve.sales_return_draft'),
    );
  });

  testWidgets(
    'reject without a reason sends nothing; valid reason sends one reject command',
    (tester) async {
      setSurface(tester, kTablet);
      final (_, transport) = await mount(
        tester,
        options: (
          grants: permissions,
          handler: null,
          items: null,
          mode: _ApprovalsMode.withActions,
        ),
      );
      await tester.tap(find.byIcon(Icons.cancel_outlined).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'رفض').last);
      await tester.pumpAndSettle();
      expect(find.text('رفض الطلب'), findsOneWidget);
      expect(transport.requests, isEmpty);
      await tester.enterText(find.byType(TextField), 'مستند غير مكتمل');
      await tester.tap(find.widgetWithText(FilledButton, 'رفض').last);
      await tester.pumpAndSettle();
      expect(transport.requests.where((r) => r.method == 'POST'), hasLength(1));
      expect(
        jsonEncode(transport.requests.single.body),
        contains('مستند غير مكتمل'),
      );
    },
  );

  Future<void> expectApprovalCommand(
    WidgetTester tester, {
    required String kind,
    required String idKey,
    required String type,
    required String id,
  }) async {
    setSurface(tester, kTablet);
    final (_, transport) = await mount(
      tester,
      options: (
        grants: const [
          'sales_return_approve',
          'purchases_return_approve',
          'hr_leave_approve',
          'hr_payroll_approve',
          'approve_journal',
        ],
        handler: null,
        items: {
          kind: [
            {idKey: id, 'ref': 'display-only', 'status': 'pending'},
          ],
        },
        mode: _ApprovalsMode.withActions,
      ),
    );
    await tester.tap(find.byIcon(Icons.check_circle_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'موافقة').last);
    await tester.pumpAndSettle();
    final body = transport.requests.single.body as Map;
    final envelope = body['envelope'] as Map;
    expect(envelope['type'], type);
    expect((envelope['params'] as Map)[idKey], id);
    expect((envelope['params'] as Map).containsKey('display-only'), isFalse);
    final verdict = (await tester.runAsync(() => lastPhone.verify(body)))!;
    expect(verdict.rejection, isNull, reason: 'the desktop must accept it');
  }

  testWidgets('sales return approval command', (tester) async {
    await expectApprovalCommand(
      tester,
      kind: SnapshotKinds.approvalsSalesReturns,
      idKey: 'draftId',
      type: 'approve.sales_return_draft',
      id: 'sale-draft',
    );
  });

  testWidgets('purchase return approval command', (tester) async {
    await expectApprovalCommand(
      tester,
      kind: SnapshotKinds.approvalsPurchaseReturns,
      idKey: 'draftId',
      type: 'approve.purchase_return_draft',
      id: 'purchase-draft',
    );
  });

  testWidgets('leave approval command', (tester) async {
    await expectApprovalCommand(
      tester,
      kind: SnapshotKinds.approvalsLeave,
      idKey: 'requestId',
      type: 'leave.approve',
      id: 'leave-request',
    );
  });

  testWidgets('payroll approval command', (tester) async {
    await expectApprovalCommand(
      tester,
      kind: SnapshotKinds.approvalsPayroll,
      idKey: 'runId',
      type: 'payroll.approve',
      id: 'payroll-run',
    );
  });

  testWidgets('journal approval command', (tester) async {
    await expectApprovalCommand(
      tester,
      kind: SnapshotKinds.approvalsJournals,
      idKey: 'entryId',
      type: 'journal.approve',
      id: 'journal-entry',
    );
  });

  testWidgets(
    'queued command suppresses new decisions and polling keeps its command id',
    (tester) async {
      setSurface(tester, kTablet);
      var getCount = 0;
      final (_, transport) = await mount(
        tester,
        options: (
          grants: permissions,
          items: {
            SnapshotKinds.approvalsLeave: [
              {'requestId': 'leave-queued', 'ref': 'LV-Q', 'status': 'pending'},
            ],
          },
          handler: (request) {
            if (request.method == 'POST') {
              return const ApiResponse(202, '{"status":"queued"}');
            }
            getCount++;
            return ApiResponse(
              200,
              getCount == 1
                  ? '{"status":"queued"}'
                  : '{"status":"done","result":{"ok":true}}',
            );
          },
          mode: _ApprovalsMode.withActions,
        ),
      );
      await tester.tap(find.byIcon(Icons.check_circle_outline).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'موافقة').last);
      await tester.pumpAndSettle();
      expect(find.text('تحديث الحالة'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsNothing);
      expect(find.byIcon(Icons.cancel_outlined), findsNothing);
      expect(transport.requests.where((r) => r.method == 'POST'), hasLength(1));
      final postedId =
          ((transport.requests.first.body as Map)['envelope'] as Map)['id'];
      final firstPollPath = transport.requests.last.path;
      await tester.tap(find.text('تحديث الحالة'));
      await tester.pumpAndSettle();
      expect(transport.requests.where((r) => r.method == 'POST'), hasLength(1));
      final polls = transport.requests.where((r) => r.method == 'GET').toList();
      expect(polls, hasLength(2));
      expect(polls.every((r) => r.path == firstPollPath), isTrue);
      expect(firstPollPath, ManageRoutes.command('$postedId'));
      expect(find.textContaining('تم الاعتماد'), findsOneWidget);
    },
  );

  testWidgets('network retry reuses the original commandId', (tester) async {
    setSurface(tester, kTablet);
    var postCount = 0;
    final (_, transport) = await mount(
      tester,
      options: (
        grants: permissions,
        items: null,
        mode: _ApprovalsMode.withActions,
        handler: (request) {
          if (request.method == 'POST' && ++postCount == 1) {
            throw ApiError.network(StateError('offline'));
          }
          return const ApiResponse(
            200,
            '{"status":"done","result":{"ok":true}}',
          );
        },
      ),
    );
    await tester.tap(find.byIcon(Icons.check_circle_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'موافقة').last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('تعذّر الاتصال؛ لم يُحفظ الأمر دون اتصال'),
      findsOneWidget,
    );
    await tester.tap(find.text('إعادة المحاولة').first);
    await tester.pumpAndSettle();
    final posts = transport.requests.where((r) => r.method == 'POST').toList();
    expect(posts, hasLength(2));
    expect(
      posts[0].headers[ApiHeaderNames.idempotencyKey],
      posts[1].headers[ApiHeaderNames.idempotencyKey],
    );
    // The retry re-sends the stored signed bytes, never a re-signed copy.
    expect(jsonEncode(posts[0].body), jsonEncode(posts[1].body));
    expect(find.textContaining('تم الاعتماد'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsNWidgets(4));
  });

  group('S5: readiness, signature, cancel, messages', () {
    Future<ReadyPhone> mountPhone(
      WidgetTester tester, {
      bool verified = true,
      bool v2 = true,
      bool withPin = true,
      FakeHandler? handler,
      DateTime Function()? now,
    }) async {
      setSurface(tester, kTablet);
      final transport = FakeTransport(
        TransportKind.cloud,
        handler:
            handler ??
            (_) => const ApiResponse(200, '{"status":"done","result":{"ok":true}}'),
      );
      final phone = (await tester.runAsync(
        () => ReadyPhone.create(
          transport: transport,
          grants: permissions,
          items: approvalRows,
          verified: verified,
          v2: v2,
          withPin: withPin,
          now: now,
        ),
      ))!;
      phone.session.commandPinWindow.open();
      lastPhone = phone;
      await tester.pumpWidget(
        PicPosMaterialApp(
          key: UniqueKey(),
          settings: PicPosAppSettings(locale: const Locale('ar')),
          title: (_) => 'Test',
          home: Scaffold(body: ApprovalsPage(session: phone.session)),
        ),
      );
      return phone;
    }

    Future<void> approveFirst(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.check_circle_outline).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'موافقة').last);
      await tester.pumpAndSettle();
    }

    for (final c in [
      (name: 'device not verified by the office computer', verified: false, v2: true, pin: true),
      (name: 'office computer without commands.v2', verified: true, v2: false, pin: true),
      (name: 'no local PIN', verified: true, v2: true, pin: false),
    ]) {
      testWidgets('no buttons and a hint when ${c.name}', (tester) async {
        final phone = await mountPhone(
          tester,
          verified: c.verified,
          v2: c.v2,
          withPin: c.pin,
        );
        expect(phone.session.commandsReady, isFalse);
        expect(find.byIcon(Icons.check_circle_outline), findsNothing);
        expect(find.byIcon(Icons.cancel_outlined), findsNothing);
        expect(find.byKey(const Key('approval.notReady')), findsOneWidget);
      });
    }

    testWidgets('all preconditions met: ten buttons (5 approve + 5 reject)', (
      tester,
    ) async {
      final phone = await mountPhone(tester);
      expect(phone.session.commandsReady, isTrue);
      expect(find.byIcon(Icons.check_circle_outline), findsNWidgets(5));
      expect(find.byIcon(Icons.cancel_outlined), findsNWidgets(5));
      expect(find.byKey(const Key('approval.notReady')), findsNothing);
    });

    testWidgets('the signed envelope is exactly what the desktop expects', (
      tester,
    ) async {
      final phone = await mountPhone(tester);
      await approveFirst(tester);
      final posted = phone.session.client!.transport as FakeTransport;
      final body = posted.requests.single.body as Map;
      final e = Map<String, Object?>.from(body['envelope'] as Map);
      expect(e['ctx'], commandEnvelopeContext);
      expect(e['did'], ReadyPhone.deviceId);
      expect(e['uid'], ReadyPhone.userId);
      expect(e['aud'], await tester.runAsync(
        () async => commandAudience(await phone.desktopSigner.publicKeyBase64()),
      ));
      expect(e['id'], matches(RegExp(r'^[0-9a-f]{32}$')));
      expect((e['exp'] as int) - (e['iat'] as int), const Duration(days: 7).inMilliseconds);
      final age = (e['iat'] as int) - (e['pinAt'] as int);
      expect(age, inInclusiveRange(0, const Duration(minutes: 5).inMilliseconds));
      expect(body['sig'], startsWith('ed25519:'));
      final verdict = (await tester.runAsync(() => phone.verify(body)))!;
      expect(verdict.rejection, isNull);
      // Nobody can alter a field after signing.
      (body['envelope'] as Map)['params'] = {'draftId': 'other'};
      final tampered = (await tester.runAsync(() => phone.verify(body)))!;
      expect(tampered.rejection, CommandRejectCodes.signatureInvalid);
    });

    testWidgets('a wrong phone clock is corrected by the cloud serverTime', (
      tester,
    ) async {
      // Within the ±10 min cap (review I1); a larger error is refused, see
      // s6_adversarial_test.dart.
      final slow = DateTime.now().subtract(const Duration(minutes: 8));
      final phone = await mountPhone(tester, now: () => slow);
      phone.session.syncClock(DateTime.now());
      await approveFirst(tester);
      final body = (phone.session.client!.transport as FakeTransport)
          .requests
          .single
          .body as Map;
      final iat = (body['envelope'] as Map)['iat'] as int;
      expect(
        (iat - DateTime.now().millisecondsSinceEpoch).abs(),
        lessThan(const Duration(seconds: 30).inMilliseconds),
      );
    });

    testWidgets('a queued command shows its countdown and can be cancelled', (
      tester,
    ) async {
      final inSixDays = DateTime.now().toUtc().add(const Duration(days: 6, hours: 1));
      final phone = await mountPhone(
        tester,
        handler: (request) {
          if (request.path.endsWith('/cancel')) {
            return const ApiResponse(200, '{"status":"expired","reason":"cancelled"}');
          }
          return ApiResponse(
            request.method == 'POST' ? 202 : 200,
            '{"status":"queued","expiresAt":"${inSixDays.toIso8601String()}"}',
          );
        },
      );
      await approveFirst(tester);
      expect(find.textContaining('بانتظار جهاز المكتب'), findsOneWidget);
      expect(find.textContaining('6 يوم'), findsOneWidget);
      final cancel = find.text('إلغاء الأمر');
      expect(cancel, findsOneWidget);
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      final transport = phone.session.client!.transport as FakeTransport;
      final id = ((transport.requests.first.body as Map)['envelope'] as Map)['id'];
      expect(transport.requests.last.path, ManageRoutes.commandCancel('$id'));
      expect(find.textContaining('أُلغي الأمر'), findsOneWidget);
      expect(find.text('إلغاء الأمر'), findsNothing);
    });

    testWidgets('a command the desktop already took cannot be cancelled: human message', (
      tester,
    ) async {
      await mountPhone(
        tester,
        handler: (request) {
          if (request.path.endsWith('/cancel')) {
            return const ApiResponse(409, '{"error":"command_not_cancellable"}');
          }
          return const ApiResponse(202, '{"status":"queued"}');
        },
      );
      await approveFirst(tester);
      await tester.tap(find.text('إلغاء الأمر'));
      await tester.pumpAndSettle();
      expect(find.textContaining('استلم جهاز المكتب الأمر'), findsOneWidget);
      expect(find.textContaining('command_not_cancellable'), findsNothing);
    });

    for (final code in CommandRejectCodes.all) {
      testWidgets('desktop rejection $code is shown as human text, never the raw code', (
        tester,
      ) async {
        await mountPhone(
          tester,
          handler: (_) => ApiResponse(200, '{"status":"rejected","reason":"$code"}'),
        );
        await approveFirst(tester);
        expect(find.textContaining(code), findsNothing);
        expect(find.textContaining('رفض الخادم الأمر'), findsNothing);
      });
    }

    testWidgets('an unknown rejection reason falls back to a generic text', (
      tester,
    ) async {
      await mountPhone(
        tester,
        handler: (_) => const ApiResponse(200, '{"status":"rejected","reason":"weird_code_x"}'),
      );
      await approveFirst(tester);
      expect(find.textContaining('weird_code_x'), findsNothing);
      expect(find.textContaining('رفض الخادم الأمر'), findsWidgets);
    });

    testWidgets('a command voided by device revocation says so', (tester) async {
      await mountPhone(
        tester,
        handler: (_) => const ApiResponse(200, '{"status":"expired","reason":"device_revoked"}'),
      );
      await approveFirst(tester);
      expect(find.textContaining('أُلغي ربط هذا الهاتف'), findsOneWidget);
    });
  });

  group('PIN gate and 401 handling', () {
    const goodPin = '483921';

    Future<(AdminSession, FakeTransport)> mountWithPin(
      WidgetTester tester, {
      FakeHandler? handler,
    }) async {
      setSurface(tester, kTablet);
      final mounted = await mount(
        tester,
        options: (
          grants: permissions,
          handler: handler,
          items: null,
          mode: _ApprovalsMode.withActions,
        ),
      );
      await tester.runAsync(() => mounted.$1.setLocalPin(goodPin));
      mounted.$1.commandPinWindow.close();
      return mounted;
    }

    Future<void> approveFirst(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.check_circle_outline).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'موافقة').last);
      await tester.pumpAndSettle();
    }

    testWidgets('approve asks for the PIN first and sends nothing before it', (
      tester,
    ) async {
      final (session, transport) = await mountWithPin(tester);
      await approveFirst(tester);
      expect(find.byKey(const Key('admin.commandPin')), findsOneWidget);
      expect(transport.requests, isEmpty);

      await tester.enterText(find.byKey(const Key('admin.commandPin')), goodPin);
      final submit = find.byKey(const Key('admin.commandPinSubmit'));
      await tester.tap(submit);
      // PBKDF2 completes on real timers: wait until the dialog is gone.
      for (var i = 0; i < 200 && submit.evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(transport.requests.where((r) => r.method == 'POST'), hasLength(1));
      expect(session.commandPinWindow.isOpen, isTrue);

      // Same window: the next approval needs no new PIN.
      await tester.tap(find.byIcon(Icons.check_circle_outline).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'موافقة').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin.commandPin')), findsNothing);
      expect(transport.requests.where((r) => r.method == 'POST'), hasLength(2));
    });

    testWidgets('cancelling the PIN dialog sends nothing', (tester) async {
      final (_, transport) = await mountWithPin(tester);
      await approveFirst(tester);
      await tester.tap(find.byKey(const Key('admin.commandPinCancel')));
      await tester.pumpAndSettle();
      expect(transport.requests, isEmpty);
    });

    testWidgets('rejecting also needs the PIN', (tester) async {
      final (_, transport) = await mountWithPin(tester);
      await tester.tap(find.byIcon(Icons.cancel_outlined).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'سبب');
      await tester.tap(find.widgetWithText(FilledButton, 'رفض').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin.commandPin')), findsOneWidget);
      expect(transport.requests, isEmpty);
    });

    testWidgets('401 on submit clears the session and drops the PIN window', (
      tester,
    ) async {
      final (session, transport) = await mountWithPin(
        tester,
        handler: (_) => const ApiResponse(401, '{"error":"session_expired"}'),
      );
      session.commandPinWindow.open();
      await approveFirst(tester);
      expect(transport.requests.where((r) => r.method == 'POST'), hasLength(1));
      expect(session.loggedIn, isFalse);
      expect(session.paired, isTrue);
      expect(session.commandPinWindow.isOpen, isFalse);
    });
  });

  // AD-2: the approvals list on a phone, the card layout, and the rejection
  // reason dialog under the keyboard. The approve/reject calls are the ones
  // exercised above; here only the layout and the touch targets.
  group('AD-2 phone layout', () {
    final longRows = <String, List<Map<String, Object?>>>{
      SnapshotKinds.approvalsSalesReturns: [
        for (var i = 1; i <= 3; i++)
          {
            'draftId': 'sr$i',
            'ref': 'SR-$i',
            'summary': 'مرتجع مبيعات للعميل شركة الأفق الجديد للتجارة العامة رقم $i',
            'amount': '-1,234,567.89$i',
            'status': 'draft',
          },
      ],
    };
    const labels = {'ar': ('موافقة', 'رفض'), 'en': ('Approve', 'Reject')};

    for (final locale in ['ar', 'en']) {
      for (final scale in [.85, 1.0, 1.3]) {
        testWidgets('cards fit 360x640 $locale at $scale and keep 48 dp actions', (tester) async {
          setSurface(tester, const Size(360, 640));
          mountLocale = locale;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await mount(tester, options: (
            grants: permissions,
            handler: null,
            items: longRows,
            mode: _ApprovalsMode.withActions,
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(PicPosHeroBar), findsOneWidget);
          final (approve, reject) = labels[locale]!;
          final approveButton = find.widgetWithText(FilledButton, approve).first;
          final rejectButton = find.widgetWithText(OutlinedButton, reject).first;
          // Visible text, not an icon alone.
          expect(approveButton, findsOneWidget);
          expect(rejectButton, findsOneWidget);
          for (final button in [approveButton, rejectButton]) {
            final size = tester.getSize(button);
            expect(size.height >= 47.99 && size.width >= 47.99, isTrue, reason: '$size');
          }
          // Direction: the first action sits at the start side.
          final dxApprove = tester.getCenter(approveButton).dx;
          final dxReject = tester.getCenter(rejectButton).dx;
          expect(dxReject < dxApprove, locale == 'en');
          // The amount is LTR tabular text.
          final amount = find.widgetWithText(AmountText, '-1,234,567.891');
          expect(amount, findsOneWidget);
          expect(tester.widget<Text>(find.descendant(of: amount, matching: find.byType(Text))).textDirection,
              TextDirection.ltr);
          // Every title is fully laid out (wraps, not ellipsised away) and
          // no text is below the 12 floor.
          for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
            final fontSize = rich.text.style?.fontSize;
            expect(fontSize == null || fontSize >= 12, isTrue, reason: '${rich.text.toPlainText()} $fontSize');
          }
          // The last card is reachable by scrolling.
          await tester.scrollUntilVisible(find.textContaining('SR-3'), 120);
          expect(tester.takeException(), isNull);
        });
      }
    }

    for (final locale in ['ar', 'en']) {
      for (final kb in [260.0, 330.0]) {
        testWidgets('reject reason dialog above a $kb keyboard ($locale, 1.3)', (tester) async {
          setSurface(tester, const Size(360, 640));
          mountLocale = locale;
          tester.platformDispatcher.textScaleFactorTestValue = 1.3;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await mount(tester, options: (
            grants: permissions,
            handler: null,
            items: longRows,
            mode: _ApprovalsMode.withActions,
          ));
          await tester.tap(find.byIcon(Icons.cancel_outlined).first);
          await tester.pumpAndSettle();
          tester.view.viewInsets = FakeViewPadding(bottom: kb);
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), 'سبب الرفض');
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final submit = find.widgetWithText(FilledButton, labels[locale]!.$2).last;
          expect(submit.hitTestable(), findsOneWidget);
          expect(tester.getRect(submit).bottom <= 640 - kb + .5, isTrue);
          expect(tester.getRect(find.byType(TextField)).top >= -.5, isTrue);
        });
      }
    }
  });
}
