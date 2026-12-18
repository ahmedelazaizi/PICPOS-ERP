// CON-AD: «approve» on a transfer is hidden from the person who requested it
// (the office refuses self-approval anyway) and shown to anyone else; signing
// out asks first.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'docs_flow_test.dart' show kSupervisor, openApp, signedIn;
import 'fake_office.dart';

void main() {
  Map<String, Object?> requested({Object? createdBy}) => {
        'state': 'requested',
        'createdBy': createdBy,
        'lines': [
          {'lineGlobalId': 'tline-0001-a', 'productId': 5, 'quantity': '4', 'condition': 'ok'},
        ],
      };

  Future<FakeOffice> openTransfers(WidgetTester tester, Object? createdBy) async {
    final office = FakeOffice()..permissions = kSupervisor;
    office.transfers['transfer-0001'] = requested(createdBy: createdBy);
    await openApp(tester, office);
    await tester.tap(find.byKey(const Key('doc.transfers')));
    await tester.pumpAndSettle();
    return office;
  }

  testWidgets('the requester (user 7) does not see approve; reject stays', (tester) async {
    await openTransfers(tester, 7);
    expect(find.byKey(const Key('transfer-0001.approve')), findsNothing);
    expect(find.byKey(const Key('transfer-0001.reject')), findsOneWidget);
  });

  testWidgets('another user sees approve', (tester) async {
    await openTransfers(tester, 99);
    expect(find.byKey(const Key('transfer-0001.approve')), findsOneWidget);
  });

  testWidgets('a transfer whose requester is not reported keeps its approve button', (tester) async {
    await openTransfers(tester, null);
    expect(find.byKey(const Key('transfer-0001.approve')), findsOneWidget);
  });

  testWidgets('sign out asks first: cancel stays signed in, confirm signs out', (tester) async {
    final office = FakeOffice();
    final session = await signedIn(office);
    await openApp(tester, office, dest: 4, session: session);

    await tester.tap(find.byKey(const Key('settings.signOut')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signout.dialog')), findsOneWidget);
    expect(session.loggedIn, isTrue, reason: 'nothing happens before the confirmation');

    await tester.tap(find.byKey(const Key('signout.cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signout.dialog')), findsNothing);
    expect(session.loggedIn, isTrue);

    await tester.tap(find.byKey(const Key('settings.signOut')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('signout.confirm')));
    await tester.pumpAndSettle();
    expect(session.loggedIn, isFalse);
    expect(session.paired, isTrue, reason: 'signing out keeps the pairing');
  });
}
