import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/l10n/command_strings.dart';
import 'package:picpos_admin/screens/approvals_page.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';
import 'support_signing.dart';

/// CON-N 341: the approvals tab never shows a raw category key such as
/// `approvals.sales_returns`; every `SnapshotKinds.approvals*` has an Arabic
/// and an English label.
void main() {
  setUpAll(loadTestFonts);

  const labels = {
    SnapshotKinds.approvalsSalesReturns: ('مرتجع مبيعات', 'Sales return'),
    SnapshotKinds.approvalsPurchaseReturns: ('مرتجع مشتريات', 'Purchase return'),
    SnapshotKinds.approvalsLeave: ('طلب إجازة', 'Leave request'),
    SnapshotKinds.approvalsPayroll: ('مسيّر رواتب', 'Payroll'),
    SnapshotKinds.approvalsJournals: ('قيد يومية', 'Journal entry'),
  };

  test('the table covers every approvals kind, in both languages', () {
    expect(labels.keys.toSet(), SnapshotKinds.approvals.toSet());
    for (final kind in SnapshotKinds.approvals) {
      final key = approvalKindKey(kind);
      expect(key, isNot('kind_other'), reason: '$kind has its own label');
      final (ar, en) = commandStrings[key]!;
      expect(ar.trim(), isNotEmpty);
      expect(en.trim(), isNotEmpty);
      expect(ar, labels[kind]!.$1);
      expect(en, labels[kind]!.$2);
      expect(ar, isNot(contains('approvals')));
      expect(en, isNot(contains('approvals')));
      expect(RegExp('[a-zA-Z]').hasMatch(ar), isFalse, reason: '$kind Arabic label is Arabic');
    }
  });

  test('an unknown kind reads «طلب», never the key', () {
    for (final kind in ['approvals.future_thing', '', 'x']) {
      final (ar, en) = commandStrings[approvalKindKey(kind)]!;
      expect(ar, 'طلب');
      expect(en, 'Request');
    }
  });

  final rows = <String, List<Map<String, Object?>>>{
    SnapshotKinds.approvalsSalesReturns: [
      {'draftId': 'sr1', 'ref': 'SR-1', 'summary': 'S1', 'status': 'draft'},
    ],
    SnapshotKinds.approvalsPurchaseReturns: [
      {'draftId': 'pr1', 'ref': 'PR-1', 'summary': 'S2', 'status': 'draft'},
    ],
    SnapshotKinds.approvalsLeave: [
      {'requestId': 'leave1', 'ref': 'LV-1', 'summary': 'S3', 'status': 'pending'},
    ],
    SnapshotKinds.approvalsPayroll: [
      {'runId': 'pay1', 'ref': 'PY-1', 'summary': 'S4', 'status': 'reviewed'},
    ],
    SnapshotKinds.approvalsJournals: [
      {'entryId': 'journal1', 'ref': 'JN-1', 'summary': 'S5', 'status': 'pending'},
    ],
  };
  const grants = [
    'sales_return_approve',
    'purchases_return_approve',
    'hr_leave_approve',
    'hr_payroll_approve',
    'approve_journal',
  ];

  /// Every string on screen: Text, RichText, tooltips and semantics labels.
  List<String> everyString(WidgetTester tester) => [
    for (final w in tester.widgetList<Text>(find.byType(Text, skipOffstage: false)))
      w.data ?? w.textSpan?.toPlainText() ?? '',
    for (final w in tester.widgetList<Tooltip>(find.byType(Tooltip, skipOffstage: false)))
      w.message ?? '',
  ];

  void expectNoRawKey(WidgetTester tester, String where) {
    for (final s in everyString(tester)) {
      expect(s.contains('approvals.'), isFalse, reason: '$where shows "$s"');
      expect(s.contains('kind_'), isFalse, reason: '$where shows "$s"');
    }
  }

  for (final language in ['ar', 'en']) {
    Future<void> mount(
      WidgetTester tester,
      Map<String, List<Map<String, Object?>>> items,
    ) async {
      setSurface(tester, kTablet);
      final phone = (await tester.runAsync(
        () => ReadyPhone.create(
          transport: FakeTransport(
            TransportKind.cloud,
            handler: (_) => const ApiResponse(200, '{"status":"done","result":{"ok":true}}'),
          ),
          grants: grants,
          items: items,
        ),
      ))!;
      await tester.pumpWidget(
        PicPosMaterialApp(
          key: UniqueKey(),
          settings: PicPosAppSettings(locale: Locale(language)),
          title: (_) => 'Test',
          home: Scaffold(body: ApprovalsPage(session: phone.session)),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('$language: every kind row shows its label, no raw key anywhere', (tester) async {
      await mount(tester, rows);
      for (final kind in SnapshotKinds.approvals) {
        final label = language == 'ar' ? labels[kind]!.$1 : labels[kind]!.$2;
        expect(find.textContaining('$label · '), findsWidgets, reason: kind);
      }
      expectNoRawKey(tester, 'populated list');
    });

    testWidgets('$language: the empty state shows no raw key', (tester) async {
      await mount(tester, {for (final k in SnapshotKinds.approvals) k: <Map<String, Object?>>[]});
      expectNoRawKey(tester, 'empty list');
    });
  }
}
