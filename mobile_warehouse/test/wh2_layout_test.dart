// WH-2: lookup, count and receive on the new design system. Touch targets
// >= 48, text >= 12, text scale 0.85 / 1.0 / 1.3 (AR + EN), soft keyboard, the
// save button in #15803D, and a first TextField that survives the keyboard.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/printing/label_printer.dart';
import 'package:picpos_warehouse/screens/count_pages.dart';
import 'package:picpos_warehouse/screens/lookup_page.dart';
import 'package:picpos_warehouse/screens/receive_pages.dart';
import 'package:picpos_warehouse/store/wh_local_store.dart';
import 'package:picpos_warehouse/sync/wh_ops.dart';
import 'package:picpos_warehouse/widgets/lookup_card.dart';
import 'package:picpos_warehouse/widgets/wh_page.dart';

import 'docs_flow_test.dart' show kSupervisor, signedIn, scan, typeQty;
import 'fake_office.dart';
import 'layout_checks.dart';
import 'support.dart';

Color? _bg(WidgetTester tester, String key) =>
    tester.widget<FilledButton>(find.byKey(Key(key))).style?.backgroundColor?.resolve({});

void main() {
  setUpAll(loadTestFonts);

  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      for (final page in ['lookup', 'poList', 'receive', 'countTasks', 'count']) {
        testWidgets('WH-2 $page $locale x$scale: targets >= 48, fonts >= 12, keyboard, field identity', (tester) async {
          setSurface(tester, const Size(360, 640));
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final office = FakeOffice()..permissions = [...kSupervisor];
          final session = await signedIn(office);
          final ops = WhOps(session: session, store: WhLocalStore.memory(), printer: const NoPrinter());
          final Widget home = switch (page) {
            'lookup' => Scaffold(body: LookupPage(session: session, sync: ops.sync)),
            'poList' => PoListPage(ops: ops),
            'receive' => PoReceivePage(ops: ops, order: WhPurchaseOrder.fromJson(office.orders.first)),
            'countTasks' => CountTasksPage(ops: ops),
            _ => CountPage(ops: ops, task: WhCountTask.fromJson(office.countTasks.first)),
          };
          await tester.pumpWidget(PicPosMaterialApp(settings: PicPosAppSettings(locale: Locale(locale)), title: (_) => 'Test', home: home));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (page == 'lookup') {
            expect(find.byType(PicPosHeroBar), findsOneWidget, reason: 'root page: hero bar');
          } else {
            expect(find.byType(WhPageScaffold), findsOneWidget, reason: 'pushed page: hero look');
          }
          expectTargets(tester, where: '$page $locale x$scale');
          expectMinFont(tester, where: '$page $locale x$scale');
          if (page == 'receive' || page == 'count') {
            final key = page == 'receive' ? 'receive.send' : 'count.send';
            expect(_bg(tester, key), PicPosTokens.successStrong, reason: 'save colour #15803D');
            expect(tester.getSize(find.byKey(Key(key))).height, greaterThanOrEqualTo(PicPosTargets.primary));
          }
          await expectFirstFieldSurvivesKeyboard(tester);
          tester.view.viewInsets = const FakeViewPadding(bottom: 260);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (page == 'receive' || page == 'count') {
            final action = find.byKey(Key(page == 'receive' ? 'receive.send' : 'count.send'));
            await tester.ensureVisible(action);
            expect(action.hitTestable(), findsOneWidget, reason: 'send stays reachable with the keyboard');
          }
        });
      }
    }
  }

  testWidgets('WH-2 lookup result card: stock rows, no overflow at 1.3 in Arabic', (tester) async {
    setSurface(tester, const Size(360, 640));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final office = FakeOffice()..permissions = [...kSupervisor];
    final session = await signedIn(office);
    await tester.pumpWidget(PicPosMaterialApp(
        settings: PicPosAppSettings(locale: Locale('ar')), title: (_) => 'Test', home: Scaffold(body: LookupPage(session: session))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lookup.field')), '6221234567890');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lookup.error')), findsNothing);
    expect(find.byType(LookupItemCard), findsWidgets);
    expect(tester.takeException(), isNull);
    expectMinFont(tester);
    expectTargets(tester);
  });

  testWidgets('WH-2 receive: green save button works and draft rows are line cards', (tester) async {
    setSurface(tester, const Size(360, 640));
    final office = FakeOffice()..permissions = [...kSupervisor];
    final ops = WhOps(session: await signedIn(office), store: WhLocalStore.memory(), printer: const NoPrinter());
    await tester.pumpWidget(PicPosMaterialApp(
        settings: PicPosAppSettings(locale: Locale('en')),
        title: (_) => 'Test',
        home: PoReceivePage(ops: ops, order: WhPurchaseOrder.fromJson(office.orders.first))));
    await tester.pumpAndSettle();
    await scan(tester, '6221234567890');
    await typeQty(tester, '6');
    await tester.tap(find.byKey(const Key('line.add')));
    await tester.pumpAndSettle();
    expect(find.byType(PicPosLineCard), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('receive.send'))).onPressed, isNotNull);
  });
}
