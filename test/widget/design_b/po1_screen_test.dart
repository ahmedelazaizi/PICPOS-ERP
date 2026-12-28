// PO-1: «أمر الشراء» داخل «لايت» من الغلاف الحقيقيّ — إنشاءٌ من النموذج، إرسالٌ
// وتأكيدٌ من اللوحة، ثمّ «ربط أمر شراء» من فاتورة المشتريات. ولقطاتٌ عند
// 1366×768 و1100×700 فاتحةً وداكنة، وأيُّ فيضانٍ يُسقط الاختبار.
import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/data/providers/providers.dart';

import 'design_b_rig.dart';

/// عملٌ على القاعدة والغلافُ مركّب: قراءةُ شاشةٍ تنتظر ساعةَ الاختبار وهي تمسك
/// قفلَ القاعدة، فانتظارُه داخل `runAsync` وحدَه لا ينتهي. يُطلَق والنبضُ مستمرّ.
Future<T> _live<T>(WidgetTester tester, DesignBRig rig, Future<T> Function() work) async {
  T? value;
  (Object, StackTrace)? failure;
  var done = false;
  await tester.runAsync(() async {
    unawaited(work().then<void>(
      (v) => value = v,
      onError: (Object e, StackTrace s) => failure = (e, s),
    ).whenComplete(() => done = true));
  });
  for (var i = 0; !done; i++) {
    if (i == 1500) fail('عملُ القاعدة لم ينتهِ');
    await rig.beat(1);
  }
  if (failure case (final e, final s)) Error.throwWithStackTrace(e, s);
  return value as T;
}

void main() {
  testWidgets('أمرُ الشراء في «لايت»: من النموذج إلى الفاتورة بأرقامه',
      timeout: const Timeout(Duration(minutes: 5)), (tester) async {
    final rig = await DesignBRig.boot(tester);
    final db = rig.container.read(databaseProvider);
    late int supplierId, warehouseId, taxedId, exemptId;
    late String supplierName;
    await _live(tester, rig, () async {
      final supplier = (await (db.select(db.parties)..where((p) => p.isSupplier.equals(true))).get()).first;
      supplierId = supplier.id;
      supplierName = supplier.name;
      warehouseId = await db.into(db.warehouses).insert(WarehousesCompanion.insert(name: 'مخزن الاستلام'));
      taxedId = await db.insertProduct(ProductsCompanion.insert(
          code: 'PO-T', name: 'أرز أمر الشراء', salePrice: const Value(60), costPrice: const Value(40), taxRate: const Value(16)));
      exemptId = await db.insertProduct(ProductsCompanion.insert(
          code: 'PO-X', name: 'حليب معفى', salePrice: const Value(9), costPrice: const Value(5),
          taxRate: const Value(16)));
      await db.setProductTaxExempt(exemptId, true);
    });
    final report = <String>[];
    rig.takeOverflows();

    Future<void> shoot(String name) async {
      for (final dark in [false, true]) {
        for (final size in designBSizes) {
          await rig.show(size: size, dark: dark);
          final view = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
          await rig.savePng('build/design_b_shots/po1/${name}_$view.png');
          report.addAll([for (final o in rig.takeOverflows()) '$name $view: $o']);
        }
      }
      report.addAll([for (final e in rig.takeErrors()) '$name خطأ: $e']);
      await rig.show(size: designBSizes.first, dark: false);
    }

    /// ينتظر ظهورَ [f]، وإخفاقُه يقول ما على الشاشة.
    Future<void> appear(Finder f) async {
      for (var i = 0; i < 100 && f.evaluate().isEmpty; i++) {
        await rig.beat(1);
      }
      expect(f, findsWidgets,
          reason: 'على الشاشة: ${[for (final t in tester.widgetList<Text>(find.byType(Text))) t.data].join(' | ')}\n'
              'أخطاء: ${rig.takeErrors()}');
    }

    Future<void> tap(Finder f, {int beats = 12, bool last = false}) async {
      await appear(f);
      await tester.tap(last ? f.last : f);
      await rig.beat(beats);
    }

    Future<void> pick(Key field, String text, String option) async {
      await tester.enterText(find.descendant(of: find.byKey(field), matching: find.byType(TextField)), text);
      await rig.beat(6);
      await tap(find.text(option), beats: 6, last: true);
    }

    Future<T> read<T>(Future<T> Function() query) => _live(tester, rig, query);

    await rig.open(ScreenId.purchaseOrders.navigationIndex);
    await appear(find.byKey(const Key('po.new')));
    await shoot('empty');

    await tap(find.byKey(const Key('po.new')), beats: 20);
    await appear(find.byKey(const Key('po.supplier')));
    await pick(const Key('po.supplier'), supplierName, supplierName);
    await tap(find.byKey(const Key('po.warehouse')), beats: 8);
    await tap(find.text('مخزن الاستلام'), beats: 8, last: true);
    await pick(const Key('po.product'), 'أرز أمر', 'أرز أمر الشراء (PO-T)');
    await pick(const Key('po.product'), 'حليب معفى', 'حليب معفى (PO-X)');
    // 10 × 40 خاضعٌ (ضريبة 64) + 1 × 5 معفى.
    await tester.enterText(find.byType(TextFormField).first, '10');
    await rig.beat(6);
    await shoot('form');
    await tap(find.byKey(const Key('po.save')), beats: 24);
    await appear(find.byKey(const Key('po.send')));

    final order = await read(() async => (await db.select(db.purchaseOrders).get()).single);
    final lines = await read(() => db.getPurchaseOrderItems(order.id));
    expect(order.supplierId, supplierId);
    expect(order.warehouseId, warehouseId);
    expect(order.total, closeTo(469, 0.001));
    expect(lines.firstWhere((l) => l.productId == taxedId).taxAmount, closeTo(64, 0.001));
    expect(lines.firstWhere((l) => l.productId == exemptId).taxAmount, 0, reason: 'المعفى بلا ضريبة');

    await shoot('draft');
    await tap(find.byKey(const Key('po.send')));
    await tap(find.byKey(const Key('po.confirm')));
    await appear(find.byKey(const Key('po.convert')));

    // أمرٌ ثانٍ استلمت المخازنُ بعضَه: لا تحويلَ كاملاً ولا ربطَ.
    final partial = await read(() async {
      final id = await db.createPurchaseOrder(
        supplierId: supplierId,
        warehouseId: warehouseId,
        orderDate: DateTime(2026, 12, 1),
        items: [PurchaseOrderItemsCompanion.insert(orderId: 0, productId: taxedId, quantity: 8, unitCost: 40, total: 320)],
      );
      await db.updatePurchaseOrderStatus(id, 'confirmed');
      final item = (await db.getPurchaseOrderItems(id)).single;
      await (db.update(db.purchaseOrderItems)..where((i) => i.id.equals(item.id)))
          .write(const PurchaseOrderItemsCompanion(receivedQuantity: Value(3)));
      return (await db.getPurchaseOrderById(id))!;
    });
    await tap(find.byKey(Key('po.row.${partial.id}')));
    await appear(find.text('استلام من المخازن'));
    expect(find.byKey(const Key('po.convert')), findsNothing);
    await shoot('partial');

    await rig.open(ScreenId.purchaseInvoiceCreate.navigationIndex);
    await tap(find.text('ربط أمر شراء'));
    await appear(find.text(order.orderNumber));
    expect(find.text(partial.orderNumber), findsNothing, reason: 'ما فيه استلامٌ لا يُعرَض للربط');
    await tap(find.text(order.orderNumber), beats: 20, last: true);
    await shoot('linked_invoice');
    // «مراجعة واعتماد» هو الحفظ، والنموذجُ يُغلَق بعده.
    final approve = find.byKey(const Key('picpos_invoice_approve'));
    await tap(approve);
    for (var i = 0; i < 100 && approve.evaluate().isNotEmpty; i++) {
      await rig.beat(1);
    }
    expect(approve, findsNothing, reason: 'النموذجُ لم يُغلَق: ${rig.takeErrors()}');

    final invoice = await read(() async => (await db.select(db.purchaseInvoices).get()).single);
    expect(invoice.supplierId, supplierId);
    expect(invoice.warehouseId, warehouseId, reason: 'الفاتورةُ تتبع مخزنَ الأمر');
    expect(invoice.tax, closeTo(64, 0.001));
    expect(invoice.total, closeTo(469, 0.001));
    final consumed = await read(() => db.getPurchaseOrderById(order.id));
    expect(consumed!.convertedToInvoiceId, invoice.id);
    expect(consumed.status, 'received');

    await rig.open(ScreenId.purchaseOrders.navigationIndex);
    await rig.beat(12);
    await shoot('list');

    File('build/design_b_shots/po1/report.txt').writeAsStringSync(report.join('\n'));
    await rig.close();
    expect(report, isEmpty, reason: report.join('\n'));
  });
}
