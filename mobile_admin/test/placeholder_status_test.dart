import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_admin/screens/dashboard_page.dart';
import 'package:picpos_admin/shell/admin_shell.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

/// CON-N 342: the three «قيد الإنشاء» tabs (Reports, Operations,
/// Notifications) are out of the first delivery. `kShowPlaceholderTabs`
/// brings them back; their old indexes (2, 3, 4) fall back to the dashboard
/// and never show «قيد الإنشاء».
void main() {
  setUpAll(loadTestFonts);

  test('the owner decision is the default', () {
    expect(kShowPlaceholderTabs, isFalse);
    expect(AdminShell.destinationCount, 6);
  });

  for (final language in ['ar', 'en']) {
    final soon = language == 'ar' ? 'قيد الإنشاء' : 'Coming soon';
    final hidden = language == 'ar'
        ? ['التقارير', 'العمليات', 'الإشعارات']
        : ['Reports', 'Operations', 'Notifications'];
    final kept = language == 'ar'
        ? ['الرئيسية', 'الموافقات', 'الإعدادات']
        : ['Dashboard', 'Approvals', 'Settings'];

    for (final size in [kPhone, kTablet]) {
      testWidgets('$language ${size == kPhone ? 'phone' : 'tablet'}: only live tabs', (
        tester,
      ) async {
        setSurface(tester, size);
        for (var destination = 0; destination < AdminShell.destinationCount; destination++) {
          await tester.pumpWidget(
            PicPosAdminApp(
              key: ValueKey('$language-$destination'),
              settings: PicPosAppSettings(locale: Locale(language)),
              startInShell: true,
              initialDestination: destination,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'destination $destination');
          expect(find.text(soon), findsNothing, reason: 'destination $destination');
          final nav = size == kPhone ? find.byType(NavigationBar) : find.byType(NavigationRail);
          expect(nav, findsOneWidget);
          for (final label in hidden) {
            expect(
              find.descendant(of: nav, matching: find.text(label)),
              findsNothing,
              reason: '$label must not be in the navigation',
            );
          }
          // On a phone Settings sits under the last tab, «المزيد» / More.
          final expectedKept = size == kPhone ? [kept[0], kept[1], language == 'ar' ? 'المزيد' : 'More'] : kept;
          for (final label in expectedKept) {
            expect(
              find.descendant(of: nav, matching: find.text(label)),
              findsOneWidget,
              reason: '$label stays in the navigation',
            );
          }
          // A hidden index lands on the dashboard; live indexes keep theirs.
          if (destination >= 2 && destination <= 4) {
            expect(find.byType(DashboardPage), findsOneWidget);
          }
        }
      });
    }
  }
}
