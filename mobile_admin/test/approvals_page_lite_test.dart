import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/screens/approvals_page.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';
import 'support_signing.dart';

/// LITE-3e: the approvals page hides the categories the host's edition lacks
/// and never shows "no permission" or the raw code for an edition refusal.
/// An absent edition field (older host) is `full`: nothing is hidden.
void main() {
  setUpAll(loadTestFonts);

  const notInPlan = 'هذه الميزة ليست ضمن باقتك الحالية';

  final rows = <String, List<Map<String, Object?>>>{
    SnapshotKinds.approvalsSalesReturns: [
      {'draftId': 'sr1', 'ref': 'SR-1', 'summary': 'Sales return', 'status': 'draft'},
    ],
    SnapshotKinds.approvalsPurchaseReturns: [
      {'draftId': 'pr1', 'ref': 'PR-1', 'summary': 'Purchase return', 'status': 'draft'},
    ],
    SnapshotKinds.approvalsLeave: [
      {'requestId': 'leave1', 'ref': 'LV-1', 'summary': 'Leave', 'status': 'pending'},
    ],
    SnapshotKinds.approvalsPayroll: [
      {'runId': 'pay1', 'ref': 'PY-1', 'summary': 'Payroll', 'status': 'reviewed'},
    ],
    SnapshotKinds.approvalsJournals: [
      {'entryId': 'journal1', 'ref': 'JN-1', 'summary': 'Journal', 'status': 'pending'},
    ],
  };
  const grants = [
    'sales_return_approve',
    'purchases_return_approve',
    'hr_leave_approve',
    'hr_payroll_approve',
    'approve_journal',
  ];

  /// [edition] goes into the office computer's signed `admin.devices` payload
  /// as the host will add it; [_absent] leaves the field out (older host).
  Future<ReadyPhone> mount(
    WidgetTester tester, {
    Object? edition = _absent,
    FakeHandler? handler,
  }) async {
    setSurface(tester, kTablet);
    final transport = FakeTransport(
      TransportKind.cloud,
      handler: handler ?? (_) => const ApiResponse(200, '{"status":"done","result":{"ok":true}}'),
    );
    final phone = (await tester.runAsync(
      () => ReadyPhone.create(transport: transport, grants: grants, items: rows),
    ))!;
    if (!identical(edition, _absent)) {
      final old = phone.session.snapshots!;
      phone.session.snapshots = VerifiedSnapshots(
        rejected: 0,
        items: [
          for (final s in old.items)
            if (s.kind == SnapshotKinds.adminDevices)
              SignedPayload(
                kind: s.kind,
                scope: s.scope,
                asOf: s.asOf,
                payload: {...(s.payload as Map).cast<String, Object?>(), 'edition': edition},
                signature: s.signature,
              )
            else
              s,
        ],
      );
    }
    phone.session.commandPinWindow.open();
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

  void expectRows({required bool sales, required bool leave, required bool payroll, required bool journal}) {
    expect(find.textContaining('SR-1'), sales ? findsWidgets : findsNothing);
    expect(find.textContaining('PR-1'), findsWidgets);
    expect(find.textContaining('LV-1'), leave ? findsWidgets : findsNothing);
    expect(find.textContaining('PY-1'), payroll ? findsWidgets : findsNothing);
    expect(find.textContaining('JN-1'), journal ? findsWidgets : findsNothing);
  }

  Future<void> approveFirst(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.check_circle_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'موافقة').last);
    await tester.pumpAndSettle();
  }

  group('what is hidden', () {
    testWidgets('an older host without the field: full, all five categories show', (tester) async {
      await mount(tester);
      expectRows(sales: true, leave: true, payroll: true, journal: true);
      expect(find.byIcon(Icons.check_circle_outline), findsNWidgets(5));
    });

    testWidgets('full with an empty list hides nothing', (tester) async {
      await mount(tester, edition: {'edition_effective': 'full', 'edition_blocked_modules': <String>[]});
      expectRows(sales: true, leave: true, payroll: true, journal: true);
    });

    testWidgets('lite with the host list hides leave, payroll and journals', (tester) async {
      await mount(tester, edition: {
        'edition_effective': 'lite',
        'edition_blocked_modules': ['accounting', 'fixed_assets', 'hr', 'einvoice'],
      });
      expectRows(sales: true, leave: false, payroll: false, journal: false);
      expect(find.byIcon(Icons.check_circle_outline), findsNWidgets(2));
    });

    testWidgets('only the listed modules are hidden', (tester) async {
      await mount(tester, edition: {
        'edition_effective': 'lite',
        'edition_blocked_modules': ['accounting'],
      });
      expectRows(sales: true, leave: true, payroll: true, journal: false);
    });

    for (final odd in <Object?>[
      'lite',
      7,
      null,
      <Object?>[],
      {'edition_effective': 5, 'edition_blocked_modules': 'hr'},
      {'edition_effective': 'lite', 'edition_blocked_modules': 'hr'},
      {'edition_effective': 'lite', 'edition_blocked_modules': {'hr': 1}},
      {'edition_effective': 'lite'},
    ]) {
      testWidgets('a strange edition value ($odd) does not crash and hides nothing', (tester) async {
        await mount(tester, edition: odd);
        expect(tester.takeException(), isNull);
        expectRows(sales: true, leave: true, payroll: true, journal: true);
      });
    }

    testWidgets('a list with non-string items hides only the valid names', (tester) async {
      await mount(tester, edition: {
        'edition_effective': 'lite',
        'edition_blocked_modules': [3, null, 'hr', ['accounting'], {'x': 1}],
      });
      expect(tester.takeException(), isNull);
      expectRows(sales: true, leave: false, payroll: false, journal: true);
    });
  });

  group('what the user reads', () {
    testWidgets('a 403 edition_not_enabled says it is not in the plan, not "no permission"', (tester) async {
      await mount(
        tester,
        handler: (_) => const ApiResponse(
          403,
          '{"error":"edition_not_enabled","code":"edition_not_enabled","module":"hr","edition":"lite"}',
        ),
      );
      await approveFirst(tester);
      expect(find.textContaining(notInPlan), findsOneWidget);
      expect(find.textContaining('edition_not_enabled'), findsNothing);
      expect(find.textContaining('لا تملك صلاحية'), findsNothing);
    });

    testWidgets('an ordinary 403 still reads as no permission', (tester) async {
      await mount(tester, handler: (_) => const ApiResponse(403, '{"error":"permission_denied"}'));
      await approveFirst(tester);
      expect(find.textContaining('لا تملك صلاحية الاعتماد'), findsOneWidget);
      expect(find.textContaining(notInPlan), findsNothing);
    });

    testWidgets('a command rejected with edition_not_enabled reads the same, never the raw code', (tester) async {
      await mount(
        tester,
        handler: (_) => const ApiResponse(200, '{"status":"rejected","reason":"edition_not_enabled"}'),
      );
      await approveFirst(tester);
      expect(find.textContaining(notInPlan), findsOneWidget);
      expect(find.textContaining('edition_not_enabled'), findsNothing);
      expect(find.textContaining('لا تملك صلاحية'), findsNothing);
      expect(find.textContaining('رفض الخادم الأمر'), findsNothing);
    });
  });
}

const Object _absent = Object();
