// CON-AD: «تسجيل الخروج» in the cashier settings asks first. A dialog opens,
// cancelling stays in the shell, confirming leaves it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/app.dart';
import 'package:picpos_pos/screens/onboarding_screen.dart';
import 'package:picpos_pos/shell/pos_shell.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  for (final lang in ['ar', 'en']) {
    testWidgets('$lang: sign out asks first; cancel stays, confirm leaves', (tester) async {
      setSurface(tester, kPhone);
      await tester.pumpWidget(PicPosPosApp(
        settings: PicPosAppSettings(locale: Locale(lang)),
        startInShell: true,
        initialDestination: 4,
      ));
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('settings.signOut'));
      expect(find.descendant(of: button, matching: find.text(lang == 'ar' ? 'تسجيل الخروج' : 'Sign out')), findsOneWidget);

      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('signout.dialog')), findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing, reason: 'nothing happens before confirming');

      await tester.tap(find.byKey(const Key('signout.cancel')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('signout.dialog')), findsNothing);
      expect(find.byType(PosShell), findsOneWidget);

      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('signout.confirm')));
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
