// T1: the PO list says WHY it is empty (draft / other warehouse / no scope),
// refreshes by pull-down and by the retry button.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'docs_flow_test.dart' show kClerk, openApp;
import 'fake_office.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  Future<FakeOffice> open(WidgetTester tester, Map<String, Object?>? diag, {Locale locale = const Locale('en')}) async {
    final office = FakeOffice()
      ..permissions = kClerk
      ..orders = []
      ..poDiagnostics = diag;
    await openApp(tester, office, locale: locale);
    await tester.tap(find.byKey(const Key('doc.receive')));
    await tester.pumpAndSettle();
    return office;
  }

  testWidgets('drafts: names the branch and the draft count', (tester) async {
    await open(tester, {'hiddenDraft': 2, 'scopeBranchId': 1, 'scopeBranchName': 'Amman', 'scopeWarehouseCount': 1});
    expect(find.text('No open purchase orders for branch Amman'), findsOneWidget);
    expect(find.textContaining('2 order(s) still a draft'), findsOneWidget);
  });

  testWidgets('drafts in Arabic', (tester) async {
    await open(tester, {'hiddenDraft': 3, 'scopeBranchId': 1, 'scopeBranchName': 'عمان', 'scopeWarehouseCount': 1},
        locale: const Locale('ar'));
    expect(find.text('لا توجد أوامر شراء مفتوحة لفرع عمان'), findsOneWidget);
    expect(find.text('3 أمر ما زال مسودة (يجب إرساله من النظام)'), findsOneWidget);
  });

  testWidgets('other warehouse / other branch', (tester) async {
    await open(tester, {
      'hiddenOtherWarehouse': 1, 'hiddenOtherBranch': 4, 'scopeBranchId': 1, 'scopeBranchName': 'Amman', 'scopeWarehouseCount': 1,
    });
    expect(find.textContaining('1 open order(s) belong to a warehouse outside'), findsOneWidget);
    expect(find.textContaining('4 open order(s) belong to a warehouse in another branch'), findsOneWidget);
  });

  testWidgets('no warehouses in scope', (tester) async {
    await open(tester, {'scopeBranchId': 1, 'scopeBranchName': 'Amman', 'scopeWarehouseCount': 0});
    expect(find.text("No warehouses in this device's scope"), findsOneWidget);
    expect(find.byKey(const Key('po.empty.reason')), findsOneWidget);
  });

  testWidgets('an older office without diagnostics still shows a plain empty state', (tester) async {
    await open(tester, null);
    expect(find.byKey(const Key('po.empty.title')), findsOneWidget);
    expect(find.byKey(const Key('po.empty.reason')), findsNothing);
  });

  testWidgets('retry picks up a newly sent order', (tester) async {
    final office = await open(tester, {'hiddenDraft': 1, 'scopeBranchId': 1, 'scopeBranchName': 'Amman', 'scopeWarehouseCount': 1});
    office
      ..orders = [
        {'ref': 'PO9', 'id': 9, 'orderNumber': 'PO-0099', 'status': 'sent', 'warehouseId': 1, 'items': <Object>[]},
      ]
      ..poDiagnostics = {'scopeBranchId': 1, 'scopeBranchName': 'Amman', 'scopeWarehouseCount': 1};
    await tester.tap(find.byKey(const Key('po.retry')));
    await tester.pumpAndSettle();
    expect(find.text('PO-0099'), findsOneWidget);
    expect(find.byKey(const Key('po.empty')), findsNothing);
  });

  testWidgets('pull to refresh reloads', (tester) async {
    final office = await open(tester, {'hiddenDraft': 1, 'scopeBranchId': 1, 'scopeBranchName': 'Amman', 'scopeWarehouseCount': 1});
    office.orders = [
      {'ref': 'PO9', 'id': 9, 'orderNumber': 'PO-0099', 'status': 'sent', 'warehouseId': 1, 'items': <Object>[]},
    ];
    await tester.fling(find.byKey(const Key('po.empty')), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.text('PO-0099'), findsOneWidget);
  });
}
