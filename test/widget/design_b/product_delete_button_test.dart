@Timeout(Duration(minutes: 10))
library;

// DEL-1: the delete command on the items screen (design B), from the real shell:
// visible, reachable by a tap (the floating assistant button does not cover it)
// at both supported sizes, for one item and for a selection.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/screens/products/widgets/product_delete_dialog.dart';
import 'package:picpos_erp/presentation/screens/products/widgets/products_bulk_action_bar.dart';

import 'design_b_rig.dart';

void main() {
  testWidgets('حذف صنف وحذف جماعي عند 1366×768 و1100×700',
      skip: !Platform.isWindows, (tester) async {
    final onError = FlutterError.onError;
    final rig = await DesignBRig.boot(tester);
    // An overflow or an error fails the test at once.
    FlutterError.onError = onError;
    final db = rig.container.read(databaseProvider);

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await rig.beat(12);
    }

    /// Reachable means the tap lands on the button itself along its width.
    void expectReachable(Finder button) {
      expect(button, findsOneWidget);
      expect(button.hitTestable(at: const Alignment(-0.9, 0)), findsOneWidget);
      expect(button.hitTestable(), findsOneWidget);
      expect(button.hitTestable(at: const Alignment(0.9, 0)), findsOneWidget);
    }

    Finder checkbox(String name) => find.descendant(
          of: find.ancestor(of: find.text(name), matching: find.byType(InkWell)),
          matching: find.byType(Checkbox),
        );

    await rig.open(ScreenId.products.navigationIndex);
    for (final size in designBSizes) {
      await rig.show(size: size);
      expectReachable(find.byKey(const Key('product-delete')));
      await tap(find.byKey(const Key('product-delete')));
      expect(find.byType(ProductDeleteDialog), findsOneWidget);
      Navigator.of(tester.element(find.byType(ProductDeleteDialog))).pop();
      await rig.beat(12);

      await tap(checkbox('شاي أخضر بالنعناع'));
      expectReachable(find.byKey(const Key('products-bulk-delete')));
      final clear = find.descendant(
          of: find.byType(ProductsBulkActionBar),
          matching: find.byType(IconButton));
      expectReachable(clear);
      await tap(clear);
    }

    // One item with stock: refused, with the reason in the dialog.
    const stocked = 'شاي أخضر بالنعناع';
    await tap(find.text(stocked));
    await tap(find.byKey(const Key('product-delete')));
    await tester.enterText(
        find.descendant(
            of: find.byType(ProductDeleteDialog),
            matching: find.byType(TextField)),
        stocked);
    await rig.beat(4);
    await tap(find.byKey(const Key('product-delete-confirm')));
    expect(
        tester
            .widget<Text>(find.byKey(const Key('product-delete-refusal')))
            .data,
        contains('رصيد مخزون'));
    Navigator.of(tester.element(find.byType(ProductDeleteDialog))).pop();
    await rig.beat(12);

    // A mixed selection: one goes, one stays and the report says why.
    const unused = 'قهوة تركية وسط';
    await tap(checkbox(unused));
    await tap(checkbox(stocked));
    await tap(find.byKey(const Key('products-bulk-delete')));
    await tap(find.text('حذف الكل'));
    await rig.beat(20);
    final report = find.byType(ProductsBulkDeleteResultDialog);
    expect(report, findsOneWidget);
    Finder inReport(String text) =>
        find.descendant(of: report, matching: find.textContaining(text));
    expect(inReport('حُذف 1، وتعذّر حذف 1'), findsOneWidget);
    expect(inReport('رصيد مخزون'), findsOneWidget);
    await tap(inReport('إغلاق'));
    expect(find.text(unused), findsNothing);
    expect(find.text(stocked), findsWidgets);
    final rows = await tester.runAsync(() => db.select(db.products).get());
    expect([for (final p in rows!) if (p.deletedAt != null) p.name], [unused]);

    await rig.close();
  });
}
