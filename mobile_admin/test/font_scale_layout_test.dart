import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_admin/app_lock.dart';
import 'package:picpos_admin/shell/admin_shell.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'support.dart';

const _small = Size(360, 640);
const _phones = {'360x640': _small, '411x891': kPhone};
const _scales = [.85, 1.0, 1.3];

/// A signed-in dashboard that carries data: four KPIs with long figures and
/// three cash accounts, one with a name that must wrap rather than overflow.
AdminSession _dataSession({DateTime? asOf}) {
  final at = (asOf ?? DateTime.now()).toUtc();
  return AdminSession(MemorySecretStore())
    ..snapshots = VerifiedSnapshots(
      items: [
        SignedPayload(
          kind: SnapshotKinds.kpiToday,
          scope: 'all',
          asOf: at,
          payload: {
            'netSales': '12,345,678.901',
            'invoiceCount': 1234,
            'returns': '987,654.321',
          },
          signature: 'fixture',
        ),
        SignedPayload(
          kind: SnapshotKinds.profitToday,
          scope: 'all',
          asOf: at,
          payload: {'netProfit': '-1.000', 'grossProfit': '-2,345,678.500'},
          signature: 'fixture',
        ),
        SignedPayload(
          kind: SnapshotKinds.cash,
          scope: 'all',
          asOf: at,
          payload: {
            'accounts': [
              {'name': 'الصندوق الرئيسي لفرع عمّان الشرقي والمستودع المركزي', 'balance': '4,250,000.125'},
              {'name': 'Bank Alpha current account', 'balance': '-1,250.500'},
              {'name': 'الخزينة', 'balance': '0.000'},
            ],
          },
          signature: 'fixture',
        ),
      ],
      rejected: 0,
    );
}

/// Every text style on screen is at least 12 (the design-system floor), and
/// every IconButton/TextButton/FilledButton/OutlinedButton is a 48 dp target.
void _expectDesignFloors(WidgetTester tester) {
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    final size = rich.text.style?.fontSize;
    expect(size == null || size >= 12, isTrue, reason: 'font ${rich.text.toPlainText()} is $size');
  }
  for (final type in [IconButton, TextButton, FilledButton, OutlinedButton]) {
    for (final element in find.byType(type).evaluate()) {
      final finder = find.byElementPredicate((e) => e == element);
      final size = tester.getSize(finder);
      expect(size.height >= 47.99, isTrue, reason: '$type is ${size.height} high');
      expect(size.width >= 47.99, isTrue, reason: '$type is ${size.width} wide');
    }
  }
}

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

  group('AD-1 dashboard with data', () {
    for (final MapEntry(key: sizeName, value: size) in _phones.entries) {
      for (final locale in ['ar', 'en']) {
        for (final scale in _scales) {
          testWidgets('fits $sizeName $locale at $scale', (tester) async {
            setSurface(tester, size);
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
            await tester.pumpWidget(PicPosAdminApp(
              settings: PicPosAppSettings(locale: Locale(locale)),
              session: _dataSession(),
              startInShell: true,
            ));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            // New header style on a phone, RTL/LTR follows the language.
            expect(find.byType(PicPosHeroBar), findsOneWidget);
            expect(find.byType(PicPosPageHeader), findsNothing);
            expect(Directionality.of(tester.element(find.byType(PicPosHeroBar))),
                locale == 'ar' ? TextDirection.rtl : TextDirection.ltr);
            // KPI figures are AmountText (LTR), never a bare Text.
            for (final figure in ['12,345,678.901', '1234', '-2,345,678.500', '987,654.321']) {
              final text = find.widgetWithText(AmountText, figure);
              expect(text, findsOneWidget, reason: figure);
              expect(tester.widget<Text>(find.descendant(of: text, matching: find.byType(Text))).textDirection,
                  TextDirection.ltr);
            }
            // The cash balances are reachable by scrolling and are AmountText too.
            for (final balance in ['4,250,000.125', '-1,250.500', '0.000']) {
              await tester.scrollUntilVisible(find.widgetWithText(AmountText, balance), 120,
                  scrollable: find.byType(Scrollable).first);
              expect(find.widgetWithText(AmountText, balance), findsOneWidget, reason: balance);
            }
            expect(tester.takeException(), isNull);
            _expectDesignFloors(tester);
          });
        }
      }
    }

    testWidgets('empty states never sit in a fixed-height box (1.3, 360x640)', (tester) async {
      setSurface(tester, _small);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final session in [AdminSession(MemorySecretStore()), AdminSession(MemorySecretStore())..snapshots = const VerifiedSnapshots(items: [], rejected: 0)]) {
        await tester.pumpWidget(PicPosAdminApp(
          key: UniqueKey(),
          settings: PicPosAppSettings(locale: const Locale('ar')),
          session: session,
          startInShell: true,
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final message = find.textContaining('لا توجد بيانات').evaluate().isNotEmpty
            ? find.textContaining('لا توجد بيانات')
            : find.text('الجهاز غير مربوط بعد');
        expect(message, findsWidgets);
        final fixed = find.ancestor(
          of: message.first,
          matching: find.byWidgetPredicate((w) => w is SizedBox && w.height != null && w.height! >= 100),
        );
        expect(fixed, findsNothing, reason: 'the empty state must size by its content');
        _expectDesignFloors(tester);
      }
    });

    testWidgets('tablet keeps the page header and the four-column grid', (tester) async {
      setSurface(tester, kTablet);
      await tester.pumpWidget(PicPosAdminApp(
        settings: PicPosAppSettings(locale: const Locale('ar')),
        session: _dataSession(),
        startInShell: true,
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(PicPosPageHeader), findsOneWidget);
      expect(find.byType(PicPosHeroBar), findsNothing);
      final tops = {
        for (final k in find.byType(KpiCard).evaluate()) tester.getTopLeft(find.byElementPredicate((e) => e == k)).dy,
      };
      expect(tops, hasLength(1), reason: 'four KPI cards on one row at 1280');
    });
  });

  group('AD-2 keyboard dimension on the input screens', () {
    const keyboards = [0.0, 260.0, 330.0];

    void keyboard(WidgetTester tester, double height) {
      tester.view.viewInsets = FakeViewPadding(bottom: height);
    }

    // The visible area is what the keyboard leaves; a control is usable when
    // it can be scrolled into that area.
    void expectAbove(WidgetTester tester, Finder finder, Size size, double kb) {
      final rect = tester.getRect(finder);
      expect(rect.bottom <= size.height - kb + .5, isTrue, reason: 'bottom ${rect.bottom} hidden by keyboard $kb');
      expect(rect.top >= -.5, isTrue, reason: 'top ${rect.top} above the screen');
    }

    for (final MapEntry(key: sizeName, value: size) in _phones.entries) {
      for (final locale in ['ar', 'en']) {
        for (final scale in _scales) {
          for (final kb in keyboards) {
            final id = '$sizeName $locale $scale kb$kb';
            testWidgets('pairing form $id', (tester) async {
              setSurface(tester, size);
              tester.platformDispatcher.textScaleFactorTestValue = scale;
              addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
              await tester.pumpWidget(PicPosAdminApp(
                settings: PicPosAppSettings(locale: Locale(locale)),
                session: AdminSession(MemorySecretStore()),
              ));
              await tester.pumpAndSettle();
              for (final key in ['admin.url', 'admin.code', 'admin.offer']) {
                // The user scrolls the field into the area the keyboard leaves.
                await tester.scrollUntilVisible(find.byKey(Key(key)), 60,
                    scrollable: find.byType(Scrollable).first);
                await tester.tap(find.byKey(Key(key)));
                keyboard(tester, kb);
                await tester.pumpAndSettle();
                await tester.ensureVisible(find.byKey(Key(key)));
                await tester.pumpAndSettle();
                expect(tester.takeException(), isNull, reason: key);
                expectAbove(tester, find.byKey(Key(key)), size, kb);
              }
              await tester.scrollUntilVisible(find.byKey(const Key('admin.pair')), 60,
                  scrollable: find.byType(Scrollable).first);
              await tester.ensureVisible(find.byKey(const Key('admin.pair')));
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
              expectAbove(tester, find.byKey(const Key('admin.pair')), size, kb);
              expect(find.byKey(const Key('admin.pair')).hitTestable(), findsOneWidget);
              expect(find.byType(PicPosHeroBar), findsOneWidget);
            });

            for (final setup in [true, false]) {
              testWidgets('app lock ${setup ? 'setup' : 'unlock'} $id', (tester) async {
                setSurface(tester, size);
                tester.platformDispatcher.textScaleFactorTestValue = scale;
                addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
                final session = AdminSession(MemorySecretStore());
                if (!setup) await tester.runAsync(() => session.setLocalPin('483921'));
                await tester.pumpWidget(PicPosMaterialApp(
                  settings: PicPosAppSettings(locale: Locale(locale)),
                  title: (_) => 'test',
                  home: AppLockGate(session: session, child: const SizedBox()),
                ));
                await tester.pump();
                await tester.pump();
                final first = find.byKey(Key(setup ? 'admin.appPinSetup' : 'admin.appPinUnlock'));
                await tester.tap(first);
                keyboard(tester, kb);
                await tester.pumpAndSettle();
                expect(tester.takeException(), isNull);
                final submit = find.byKey(Key(setup ? 'admin.appPinSave' : 'admin.appPinUnlockSubmit'));
                await tester.scrollUntilVisible(submit, 60,
                    scrollable: find.byType(Scrollable).first);
                await tester.ensureVisible(submit);
                await tester.pumpAndSettle();
                expect(tester.takeException(), isNull);
                expectAbove(tester, submit, size, kb);
                expect(submit.hitTestable(), findsOneWidget);
                _expectDesignFloors(tester);
                await tester.pumpWidget(const SizedBox());
              });
            }
          }
        }
      }
    }
  });
}
