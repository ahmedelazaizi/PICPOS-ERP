import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_admin/screens/dashboard_page.dart';
import 'package:picpos_admin/screens/notifications_page.dart';
import 'package:picpos_admin/screens/reports_page.dart';
import 'package:picpos_admin/shell/admin_shell.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

/// CON-N 342 + CON-P: «التقارير» and «الإشعارات» are real tabs now;
/// «العمليات» still shows «قيد الإنشاء», so it stays hidden by `kHiddenTabs`
/// (one id per tab). Its old index (3) falls back to the dashboard.
void main() {
  setUpAll(loadTestFonts);

  test('the owner decision is the default: only Operations is hidden', () {
    expect(kHiddenTabs, {'operations'});
    expect(AdminShell.destinationCount, 6);
  });

  for (final language in ['ar', 'en']) {
    final soon = language == 'ar' ? 'قيد الإنشاء' : 'Coming soon';
    final hidden = language == 'ar' ? ['العمليات'] : ['Operations'];
    final kept = language == 'ar'
        ? ['الرئيسية', 'الموافقات', 'التقارير', 'الإشعارات', 'الإعدادات']
        : ['Dashboard', 'Approvals', 'Reports', 'Notifications', 'Settings'];

    for (final size in [kPhone, kTablet]) {
      testWidgets('$language ${size == kPhone ? 'phone' : 'tablet'}: live tabs only', (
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
          // On a phone Settings sits under the last tab, «المزيد» / More: the
          // bar holds five tabs.
          final expectedKept = size == kPhone
              ? [...kept.take(4), language == 'ar' ? 'المزيد' : 'More']
              : kept;
          for (final label in expectedKept) {
            expect(
              find.descendant(of: nav, matching: find.text(label)),
              findsOneWidget,
              reason: '$label stays in the navigation',
            );
          }
          if (size == kPhone) {
            expect(
              tester.widget<NavigationBar>(nav).destinations,
              hasLength(5),
            );
          }
          // The page in front: live indexes keep theirs; the hidden one
          // (Operations, 3) lands on the dashboard.
          final expectedPage = switch (destination) {
            2 => find.byType(ReportsPage),
            4 => find.byType(NotificationsPage),
            3 => find.byType(DashboardPage),
            _ => null,
          };
          if (expectedPage != null) expect(expectedPage, findsOneWidget);
        }
      });
    }
  }
}