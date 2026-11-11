// T2(e): the phone shows what became of the counts it sent — state only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'docs_flow_test.dart' show kClerk, openApp;
import 'fake_office.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  testWidgets('submitted / recounting / approved are shown, without any quantity', (tester) async {
    final office = FakeOffice()
      ..permissions = [...kClerk]
      ..countTasks = []
      ..myCounts = [
        {'ref': 'A', 'warehouse': 'Main', 'date': '2026-11-01T00:00:00.000', 'state': 'submitted'},
        {'ref': 'B', 'warehouse': 'Second', 'date': '2026-11-02T00:00:00.000', 'state': 'recounting'},
        {'ref': 'C', 'warehouse': 'Third', 'date': '2026-11-03T00:00:00.000', 'state': 'approved'},
      ];
    await openApp(tester, office);
    await tester.tap(find.byKey(const Key('doc.count')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('count.mine')), findsOneWidget);
    expect(find.text('Waiting for approval'), findsOneWidget);
    expect(find.text('Recount requested'), findsOneWidget);
    expect(find.text('Approved'), findsOneWidget);
    expect(find.textContaining('expected', findRichText: true), findsNothing);
    expect(find.textContaining('variance', findRichText: true), findsNothing);
  });

  testWidgets('nothing sent and nothing to count -> the plain empty state', (tester) async {
    final office = FakeOffice()
      ..permissions = [...kClerk]
      ..countTasks = [];
    await openApp(tester, office);
    await tester.tap(find.byKey(const Key('doc.count')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('count.mine')), findsNothing);
  });
}
