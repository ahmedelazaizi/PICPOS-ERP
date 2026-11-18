// WH-3: purchase invoice on the new design system. Display parity: the totals,
// the posted body and the validation are exactly what they were; only the
// layout changed (and the page file got smaller, new code lives in new files).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/printing/label_printer.dart';
import 'package:picpos_warehouse/screens/purchase_invoice_page.dart';
import 'package:picpos_warehouse/store/wh_local_store.dart';
import 'package:picpos_warehouse/sync/wh_ops.dart';
import 'package:picpos_warehouse/widgets/wh_page.dart';

import 'docs_flow_test.dart' show kSupervisor, signedIn, scan, typeQty;
import 'fake_office.dart';
import 'layout_checks.dart';
import 'purchase_invoice_test.dart' show ltrWrap, pickSupplier;
import 'support.dart';

const _perms = [...kSupervisor, 'purchases_create', 'purchases_cost_edit'];

Future<(WhOps, FakeOffice)> _ops({double? tax}) async {
  final office = FakeOffice()..permissions = _perms;
  if (tax != null) {
    office.purchaseItems = [
      {'id': 5, 'code': 'P-1', 'barcode': '6221234567890', 'name': 'Milk 1L', 'trackExpiry': false, 'taxRate': tax, 'lastCost': '33'},
      {'id': 6, 'code': 'P-2', 'barcode': '6229999999999', 'name': 'Yogurt', 'trackExpiry': true, 'taxRate': 0},
    ];
  }
  return (WhOps(session: await signedIn(office), store: WhLocalStore.memory(), printer: const NoPrinter()), office);
}

Future<void> _open(WidgetTester tester, WhOps ops, {String locale = 'en', double scale = 1.0, Size size = const Size(360, 640)}) async {
  setSurface(tester, size);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(PicPosMaterialApp(
      settings: PicPosAppSettings(locale: Locale(locale)), title: (_) => 'Test', home: PurchaseInvoicePage(ops: ops)));
  await tester.pumpAndSettle();
}

Future<void> _addLine(WidgetTester tester, String barcode, String qty, {String? cost, String? discount}) async {
  await scan(tester, barcode);
  await typeQty(tester, qty);
  if (cost != null) await tester.enterText(find.byKey(const Key('pil.cost')), cost);
  if (discount != null) await tester.enterText(find.byKey(const Key('pil.discount')), discount);
  await tester.pump();
  await tester.tap(find.byKey(const Key('pil.add')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);

  test('the purchase page file got smaller (the line dialog and the done page moved out)', () {
    expect(File('lib/screens/purchase_invoice_page.dart').lengthSync(), lessThan(21955));
    expect(File('lib/screens/purchase_line_dialog.dart').existsSync(), isTrue);
    expect(File('lib/screens/purchase_done_page.dart').existsSync(), isTrue);
  });

  testWidgets('display parity: estimate = qty x cost + tax - line discount - document discount, unchanged', (tester) async {
    final (ops, office) = await _ops(tax: 14);
    await _open(tester, ops);
    await pickSupplier(tester);
    await _addLine(tester, '6221234567890', '3', cost: '10', discount: '2');
    await tester.scrollUntilVisible(find.byKey(const Key('pi.docDiscount')), 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.byKey(const Key('pi.docDiscount')), '1.5');
    await tester.pumpAndSettle();
    // 3 x 10 = 30; tax 14% = 4.2; line discount 2; document discount 1.5 -> 30.70
    expect(find.text('Estimated total: ${ltrWrap('30.70')}'), findsOneWidget);
    expect(find.textContaining('× ${ltrWrap('3')}'), findsOneWidget);
    final submit = find.byKey(const Key('pi.submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    final body = office.posts.single.body;
    expect(body['discount'], '1.5');
    final line = (body['lines'] as List).single as Map;
    expect(line['quantity'], '3');
    expect(line['unitCost'], '10');
    expect(line['discount'], '2');
    expect(find.byKey(const Key('pi.done.title')), findsOneWidget);
  });

  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      testWidgets('WH-3 purchase $locale x$scale: hero look, targets >= 48, fonts >= 12, green send, keyboard', (tester) async {
        final (ops, _) = await _ops(tax: 14);
        await _open(tester, ops, locale: locale, scale: scale);
        expect(tester.takeException(), isNull);
        expect(find.byType(WhPageScaffold), findsOneWidget);
        await pickSupplier(tester);
        await _addLine(tester, '6221234567890', '3', cost: '10');
        expect(find.byType(PicPosLineCard), findsOneWidget, reason: 'a line is a PicPosLineCard');
        expectTargets(tester, where: 'purchase $locale x$scale');
        expectMinFont(tester, where: 'purchase $locale x$scale');
        final submit = find.byKey(const Key('pi.submit'));
        expect(tester.widget<FilledButton>(submit).style?.backgroundColor?.resolve({}), PicPosTokens.successStrong);
        expect(tester.getSize(submit).height, greaterThanOrEqualTo(PicPosTargets.primary));
        await expectFirstFieldSurvivesKeyboard(tester);
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(submit);
        expect(submit.hitTestable(), findsOneWidget);
      });
    }
  }

  testWidgets('WH-3 purchase: line dialog is usable at 1.3 with the keyboard (cost field first)', (tester) async {
    final (ops, _) = await _ops();
    await _open(tester, ops, locale: 'ar', scale: 1.3);
    await scan(tester, '6229999999999');
    await typeQty(tester, '2');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final add = find.byKey(const Key('pil.add'));
    await tester.ensureVisible(add);
    expect(add.hitTestable(), findsOneWidget);
    expect(tester.widget<FilledButton>(add).style?.backgroundColor?.resolve({}), PicPosTokens.successStrong);
    expect(tester.getSize(add).height, greaterThanOrEqualTo(PicPosTargets.min));
  });

  testWidgets('WH-3 purchase on a tablet and a handheld: no overflow', (tester) async {
    for (final size in [kTablet, kHandheld]) {
      final (ops, _) = await _ops();
      await _open(tester, ops, size: size);
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });
}
