// WH-1: shell + home + documents hub on the new design system. Touch targets
// >= 48 (tiles >= 88), text scale 0.85 / 1.0 / 1.3, soft keyboard, RTL order.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/app.dart';
import 'package:picpos_warehouse/store/wh_local_store.dart';

import 'fakes.dart';
import 'support.dart';

const _tileIds = ['receive', 'purchase', 'count', 'transfers', 'voucher', 'approvals', 'labels'];

Future<void> _open(WidgetTester tester, {required String lang, required double scale, required double keyboard, required int dest}) async {
  setSurface(tester, const Size(360, 640));
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final desktop = FakeDesktop()
    ..supervisor = true
    ..permissions = [
      'warehouse_mobile_access', 'inventory_view', 'inventory_edit', 'inventory_transfer',
      'goods_receipt_mobile', 'stock_count_submit', 'stock_adjust_approve', 'purchases_create',
    ];
  final session = desktop.session(MemorySecretStore());
  await session.restore();
  await session.pair(PairingPayload.parse(desktop.qr()));
  await session.login('ali', 'pw');
  await tester.pumpWidget(PicPosWarehouseApp(
    settings: PicPosAppSettings(locale: Locale(lang)),
    session: session,
    store: WhLocalStore.memory(),
    initialDestination: dest,
    lockEnabled: false,
  ));
  await tester.pumpAndSettle();
  if (keyboard > 0) {
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(loadTestFonts);

  for (final lang in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      for (final keyboard in [0.0, 260.0]) {
        testWidgets('documents hub $lang x$scale kb$keyboard: tiles >= 88 and >= 48 wide, no overflow', (tester) async {
          await _open(tester, lang: lang, scale: scale, keyboard: keyboard, dest: 2);
          expect(tester.takeException(), isNull);
          expect(find.byType(PicPosHeroBar), findsOneWidget);
          for (final id in _tileIds) {
            final tile = find.byKey(Key('doc.$id'));
            await tester.scrollUntilVisible(tile, 80, scrollable: find.byType(Scrollable).last);
            final size = tester.getSize(tile);
            expect(size.height, greaterThanOrEqualTo(88), reason: 'doc.$id height');
            expect(size.width, greaterThanOrEqualTo(PicPosTargets.min), reason: 'doc.$id width');
          }
          expect(tester.takeException(), isNull);
        });

        testWidgets('home $lang x$scale kb$keyboard: refresh >= 48, no overflow, banner/nav kept', (tester) async {
          await _open(tester, lang: lang, scale: scale, keyboard: keyboard, dest: 0);
          expect(tester.takeException(), isNull);
          expect(find.byType(PicPosHeroBar), findsOneWidget);
          final refresh = tester.getSize(find.byKey(const Key('home.refresh')));
          expect(refresh.width, greaterThanOrEqualTo(PicPosTargets.min));
          expect(refresh.height, greaterThanOrEqualTo(PicPosTargets.min));
          // The bar is hidden, not removed, while the keyboard is open.
          expect(find.byType(NavigationBar, skipOffstage: false), findsOneWidget);
        });
      }
    }
  }

  testWidgets('documents hub RTL: first tile on the right in Arabic, on the left in English', (tester) async {
    await _open(tester, lang: 'ar', scale: 1.0, keyboard: 0, dest: 2);
    expect(tester.getCenter(find.byKey(const Key('doc.receive'))).dx, greaterThan(tester.getCenter(find.byKey(const Key('doc.purchase'))).dx));
    await _open(tester, lang: 'en', scale: 1.0, keyboard: 0, dest: 2);
    expect(tester.getCenter(find.byKey(const Key('doc.receive'))).dx, lessThan(tester.getCenter(find.byKey(const Key('doc.purchase'))).dx));
  });

  testWidgets('home RTL: the hero title sits at the start, the refresh action at the end', (tester) async {
    await _open(tester, lang: 'ar', scale: 1.0, keyboard: 0, dest: 0);
    final title = tester.getCenter(find.descendant(of: find.byType(PicPosHeroBar), matching: find.text('الرئيسية'))).dx;
    expect(title, greaterThan(tester.getCenter(find.byKey(const Key('home.refresh'))).dx));
  });

  testWidgets('documents hub: two columns on a phone', (tester) async {
    await _open(tester, lang: 'en', scale: 1.0, keyboard: 0, dest: 2);
    final a = tester.getTopLeft(find.byKey(const Key('doc.receive')));
    final b = tester.getTopLeft(find.byKey(const Key('doc.purchase')));
    final c = tester.getTopLeft(find.byKey(const Key('doc.count')));
    expect(a.dy, b.dy);
    expect(c.dy, greaterThan(a.dy));
    expect(c.dx, a.dx);
  });
}
