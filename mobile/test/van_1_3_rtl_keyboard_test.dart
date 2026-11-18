import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_ui/picpos_ui.dart' show buildPicPosTheme;
import 'package:picpos_van/app.dart';
import 'package:picpos_van/l10n/strings.dart';
import 'package:picpos_van/screens/common.dart';
import 'package:picpos_van/screens/customer_screen.dart';
import 'package:picpos_van/screens/route_screen.dart';

import 'support/fakes.dart';

void main() {
  for (final scenario in <({String locale, double scale, double keyboard})>[
    (locale: 'ar', scale: 1.3, keyboard: 0),
    (locale: 'ar', scale: 1.3, keyboard: 280),
    (locale: 'en', scale: 1.3, keyboard: 280),
  ]) {
    testWidgets('route/customer/visit remain usable: ${scenario.locale}, ${scenario.scale}, IME ${scenario.keyboard}',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = FakeViewPadding(bottom: scenario.keyboard);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      final (controller, _) = await readyController();
      await tester.pumpWidget(AppScope(
        controller: controller,
        child: MaterialApp(
          locale: Locale(scenario.locale),
          supportedLocales: S.supported,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: buildPicPosTheme(Brightness.light),
          home: Builder(builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scenario.scale),
              viewInsets: EdgeInsets.only(bottom: scenario.keyboard),
            ),
            child: HomeShell(onToggleLocale: () {}),
          )),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(RouteScreen), findsOneWidget);
      expect(find.byType(NavigationBar), scenario.keyboard == 0 ? findsOneWidget : findsNothing);
      expect(Directionality.of(tester.element(find.byType(Scaffold).first)),
          scenario.locale == 'ar' ? TextDirection.rtl : TextDirection.ltr);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text(scenario.locale == 'ar' ? 'بقالة الأمل' : 'بقالة الأمل'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomerScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      final visitAction = find.byKey(const Key('markVisited'));
      await tester.ensureVisible(visitAction);
      expect(visitAction, findsOneWidget);
      expect(tester.getSize(visitAction).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    });
  }
}
