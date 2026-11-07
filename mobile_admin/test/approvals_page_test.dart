import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/screens/approvals_page.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

enum _ApprovalsMode { readOnly, withActions }

typedef _MountOptions = ({
  List<String> grants,
  FakeHandler? handler,
  Map<String, List<Map<String, Object?>>>? items,
  _ApprovalsMode mode,
});

void main() {
  setUpAll(loadTestFonts);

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
    final session = AdminSession(MemorySecretStore())
      ..client = CloudManageClient(
        transport: transport,
        headers: const ApiHeaderBuilder(appVersion: 'widget-test'),
        credentials: const ApiCredentials(
          deviceId: 'device',
          deviceToken: 'token',
          sessionToken: 'session',
        ),
      )
      ..permissions = grants
      ..snapshots = VerifiedSnapshots(
        items: [
          for (final entry in (items ?? approvalRows).entries)
            SignedPayload(
              kind: entry.key,
              scope: 'all',
              asOf: DateTime.utc(2026, 1, 1),
              payload: {'items': entry.value},
              signature: 'verified-fixture',
            ),
        ],
        rejected: 0,
      );
    await tester.pumpWidget(
      PicPosMaterialApp(
        key: UniqueKey(),
        settings: PicPosAppSettings(locale: const Locale('ar')),
        title: (_) => 'Test',
        home: Scaffold(
          body: mode == _ApprovalsMode.withActions
              ? ApprovalsPage.withActionsForTesting(session: session)
              : ApprovalsPage(session: session),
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
    expect(body['type'], type);
    expect((body['params'] as Map)[idKey], id);
    expect((body['params'] as Map).containsKey('display-only'), isFalse);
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
      final postedId = (transport.requests.first.body as Map)['commandId'];
      final firstPollPath = transport.requests.last.path;
      await tester.tap(find.text('تحديث الحالة'));
      await tester.pumpAndSettle();
      expect(transport.requests.where((r) => r.method == 'POST'), hasLength(1));
      final polls = transport.requests.where((r) => r.method == 'GET').toList();
      expect(polls, hasLength(2));
      expect(polls.every((r) => r.path == firstPollPath), isTrue);
      expect(firstPollPath, ManageRoutes.command('$postedId'));
      expect(find.textContaining('تم التنفيذ'), findsOneWidget);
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
    expect(
      (posts[0].body as Map)['commandId'],
      (posts[1].body as Map)['commandId'],
    );
    expect(find.textContaining('تم التنفيذ'), findsOneWidget);
    expect(find.byTooltip('موافقة'), findsNWidgets(4));
  });
}
