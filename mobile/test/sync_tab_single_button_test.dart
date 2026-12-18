import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_van/app.dart';

import 'support/fakes.dart';

/// The sync tab shows exactly one «sync now» button (the body one); the header
/// one stays on the other tabs.
void main() {
  testWidgets('sync tab has a single syncNow button; header one only elsewhere', (tester) async {
    final (c, _) = await readyController();
    await tester.pumpWidget(PicposVanApp(controller: c, initialLocale: const Locale('en')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('headerSyncNow')), findsOneWidget);

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.byIcon(Icons.sync)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('headerSyncNow')), findsNothing);
    expect(find.byKey(const Key('syncNow')), findsOneWidget);
    expect(find.byTooltip('Sync now'), findsNothing);
  });
}
