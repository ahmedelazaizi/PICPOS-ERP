import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_admin/shell/admin_shell.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      testWidgets('RC1 admin phone destinations fit $locale at $scale', (tester) async {
        setSurface(tester, kPhone);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        for (var index = 0; index < AdminShell.destinationCount; index++) {
          await tester.pumpWidget(PicPosAdminApp(key: ValueKey('$locale-$scale-$index'),
            settings: PicPosAppSettings(locale: Locale(locale)), startInShell: true,
            initialDestination: index));
          await tester.pumpAndSettle();
          expect(Directionality.of(tester.element(find.byType(AdminShell))),
            locale == 'ar' ? TextDirection.rtl : TextDirection.ltr);
          expect(tester.takeException(), isNull, reason: 'destination $index');
        }
      });
    }
  }
}
