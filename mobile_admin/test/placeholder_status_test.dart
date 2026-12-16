import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_admin/operations/operations_page.dart';
import 'package:picpos_admin/screens/activity_page.dart';
import 'package:picpos_admin/screens/notifications_page.dart';
import 'package:picpos_admin/screens/reports_page.dart';
import 'package:picpos_admin/shell/admin_shell.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

/// CON-S: every tab is real now, none shows «قيد الإنشاء». «العمليات» reads
/// the cloud's command log. On a phone it shares one tab, «النشاط», with
/// «الإشعارات» so the bar stays at five; the rail lists both.
void main() {
  setUpAll(loadTestFonts);

  test('the owner decision is the default: no tab is hidden', () {
    expect(kHiddenTabs, isEmpty);
    expect(AdminShell.destinationCount, 6);
  });

  for (final language in ['ar', 'en']) {
    final soon = language == 'ar' ? 'قيد الإنشاء' : 'Coming soon';
    final phoneBar = language == 'ar'
        ? ['الرئيسية', 'الموافقات', 'التقارير', 'النشاط', 'المزيد']
        : ['Dashboard', 'Approvals', 'Reports', 'Activity', 'More'];
    final rail = language == 'ar'
        ? ['الرئيسية', 'الموافقات', 'التقارير', 'العمليات', 'الإشعارات', 'الإعدادات']
        : ['Dashboard', 'Approvals', 'Reports', 'Operations', 'Notifications', 'Settings'];

    for (final size in [kPhone, kTablet]) {
      final phone = size == kPhone;
      testWidgets('$language ${phone ? 'phone' : 'tablet'}: live tabs only', (tester) async {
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
          final nav = phone ? find.byType(NavigationBar) : find.byType(NavigationRail);
          expect(nav, findsOneWidget);
          for (final label in phone ? phoneBar : rail) {
            expect(
              find.descendant(of: nav, matching: find.text(label)),
              findsOneWidget,
              reason: '$label is in the navigation',
            );
          }
          if (phone) {
            expect(tester.widget<NavigationBar>(nav).destinations, hasLength(5));
          }
          final expectedPage = switch (destination) {
            2 => find.byType(ReportsPage),
            3 => phone ? find.byType(ActivityPage) : find.byType(OperationsPage),
            4 => phone ? find.byType(ActivityPage) : find.byType(NotificationsPage),
            _ => null,
          };
          if (expectedPage != null) expect(expectedPage, findsOneWidget);
        }
      });
    }
  }
}
