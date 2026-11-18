import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_van/l10n/strings.dart';
import 'package:picpos_van/screens/collection_screen.dart';
import 'package:picpos_van/screens/common.dart';
import 'package:picpos_van/screens/expense_screen.dart';
import 'package:picpos_van/screens/return_screen.dart';
import 'package:picpos_van/state/app_controller.dart';

import 'support/fakes.dart';

Future<void> _checkKeyboardLayout(
  WidgetTester tester, {
  required String locale,
  required double scale,
  required double inset,
  required AppController controller,
  required Widget screen,
  required Finder trackedField,
  required Key saveButtonKey,
}) async {
  tester.view.physicalSize = const Size(411, 891);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    AppScope(
      controller: controller,
      child: MaterialApp(
        locale: Locale(locale),
        supportedLocales: S.supported,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: screen,
      ),
    ),
  );
  await tester.pumpAndSettle();
  final firstField = trackedField;
  expect(firstField, findsOneWidget);
  final element = tester.element(firstField);
  expect(
    tester.getSize(find.byKey(saveButtonKey)).height,
    greaterThanOrEqualTo(48),
  );
  tester.view.viewInsets = FakeViewPadding(bottom: inset);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  expect(tester.takeException(), isNull, reason: 'inset=$inset');
  expect(tester.element(firstField), same(element));
}

void main() {
  for (final locale in ['ar', 'en']) {
    for (final scale in [1.0, 1.3]) {
      for (final inset in [0.0, 260.0, 330.0]) {
        testWidgets(
          'collection retains amount field $locale $scale inset=$inset',
          (tester) async {
            final (controller, _) = await readyController();
            await _checkKeyboardLayout(
              tester,
              locale: locale,
              scale: scale,
              inset: inset,
              controller: controller,
              screen: const CollectionScreen(customerGlobalId: 'c2'),
              trackedField: find.byKey(const Key('amount')),
              saveButtonKey: const Key('saveCollection'),
            );
          },
        );

        testWidgets(
          'expense retains amount field $locale $scale inset=$inset',
          (tester) async {
            final (controller, _) = await readyController();
            await controller.applyServerPayload({
              'expenseCategories': [
                {
                  'globalId': 'ec1',
                  'name': 'وقود',
                  'nameEn': 'Fuel',
                  'sortOrder': 0,
                  'active': true,
                },
              ],
              'expenseCategoryScope': ['ec1'],
              'paymentBooks': [
                {
                  'globalId': 'pb1',
                  'bookType': 'payment',
                  'prefix': 'P-',
                  'label': 'دفتر صرف',
                  'rangeFrom': 5001,
                  'rangeTo': 5010,
                  'nextNumber': 5001,
                  'status': 'active',
                  'usedNumbers': [],
                  'cancelledNumbers': [],
                },
              ],
              'paymentBookScope': ['pb1'],
              'custodyBalance': 50.0,
              'expenseOverCustody': 'flag',
            });
            await _checkKeyboardLayout(
              tester,
              locale: locale,
              scale: scale,
              inset: inset,
              controller: controller,
              screen: const ExpenseScreen(),
              trackedField: find.byKey(const Key('expenseAmount')),
              saveButtonKey: const Key('saveExpense'),
            );
          },
        );

        testWidgets(
          'return retains reason control $locale $scale inset=$inset',
          (tester) async {
            final (controller, _) = await readyController();
            tester.view.physicalSize = const Size(411, 891);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            await tester.pumpWidget(
              AppScope(
                controller: controller,
                child: MaterialApp(
                  locale: Locale(locale),
                  supportedLocales: S.supported,
                  localizationsDelegates: GlobalMaterialLocalizations.delegates,
                  home: const ReturnScreen(customerGlobalId: 'c2'),
                ),
              ),
            );
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('invoice-VS-99')));
            await tester.pumpAndSettle();
            expect(find.byKey(const Key('returnReason')), findsOneWidget);
            // The return screen has no TextField; track its first line row,
            // which stays mounted at the top of the lazy list under the IME.
            final control = find.byType(ListTile).first;
            expect(control, findsOneWidget);
            final element = tester.element(control);
            expect(
              tester.getSize(find.byKey(const Key('saveReturn'))).height,
              greaterThanOrEqualTo(48),
            );
            tester.view.viewInsets = FakeViewPadding(bottom: inset);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));
            expect(tester.takeException(), isNull, reason: 'inset=$inset');
            expect(tester.element(control), same(element));
          },
        );
      }
    }
  }
}
