// ت0-16 (PG): بيع متزامن مع تعديلين لفاتورتَي شراء على صنف واحد.
//
// المرجع: .agents/qa/w1_gate_analysis.md د-4 ت0-16 («لا تحديث مفقود (FOR UPDATE،
// inventory_dao.dart:167-179,684-689)؛ والنتيجة النهائية حتمية»). تجميد سلوك: نثبّت
// ما يحدث فعلاً، لا ما تقوله الوثيقة. لا تغيير في lib/.
//
// يُتخطّى بلا PG_TEST_DSN (127.0.0.1:55432/picpos_qa_<suite> فقط). يشغّله:
//   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\run_pg_order_number.ps1 -TestFile test/integration_pg/cost_t0_concurrency_pg_test.dart
@Tags(['qa'])
library;

import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import '../pg_e2e/pg_world.dart';

void main() {
  final skip = (Platform.environment['PG_TEST_DSN'] ?? '').isEmpty
      ? 'يتطلب PG_TEST_DSN (tool/qa/run_pg_order_number.ps1 -TestFile ...).'
      : false;

  test('ت0-16: بيع 30 + تعديل P1 (100→110@10) + تعديل P2 (100→100@16) بالتوازي: '
      'لا تحديث مفقود للمخزون ولا للدفتر', skip: skip,
      timeout: const Timeout(Duration(minutes: 5)), () async {
    final a = await freshPg();
    final b = extraPg();
    final c = extraPg();
    addTearDown(b.close);
    addTearDown(c.close);
    await b.customSelect('SELECT 1').get();
    await c.customSelect('SELECT 1').get();

    await a.syncDefaultAccounts();
    await a.setSetting('enable_negative_sales', 'false');
    final wh = (await a.getDefaultWarehouse())!.id;
    final branch = (await a.getDefaultWarehouse())!.branchId ?? 1;
    final supplier = await a.insertParty(PartiesCompanion.insert(
        name: 'مورّد PG ت0-16',
        isCustomer: const Value(false),
        isSupplier: const Value(true)));
    final product = await a.insertProduct(ProductsCompanion.insert(
      code: 'T0-PG',
      name: 'صنف PG ت-0',
      salePrice: const Value(20),
      costPrice: const Value(0),
      trackInventory: const Value(true),
    ));
    final admin = (await a
            .customSelect("SELECT id FROM users WHERE username = 'admin' LIMIT 1")
            .getSingle())
        .read<int>('id');

    Future<int> buy(double qty, double cost) => a.createPurchaseInvoice(
          supplierId: supplier,
          warehouseId: wh,
          paid: 0,
          paymentMethod: 'credit',
          items: [
            PurchaseInvoiceItemsCompanion.insert(
                invoiceId: 0,
                productId: product,
                quantity: qty,
                unitCost: cost,
                total: qty * cost),
          ],
        );
    final p1 = await buy(100, 10);
    final p2 = await buy(100, 14);

    Future<void> edit(AppDatabase d, int id, double qty, double cost) =>
        d.updatePurchaseInvoice(
          invoiceId: id,
          supplierId: supplier,
          warehouseId: wh,
          paid: 0,
          paymentMethod: 'credit',
          userId: admin,
          items: [
            PurchaseInvoiceItemsCompanion.insert(
                invoiceId: id,
                productId: product,
                quantity: qty,
                unitCost: cost,
                total: qty * cost),
          ],
        );
    Future<void> sell(AppDatabase d, double qty) => d.createSalesInvoice(
          invoiceNumber: 'T0-PG-S-${DateTime.now().microsecondsSinceEpoch}',
          warehouseId: wh,
          userId: admin,
          subtotal: qty * 20,
          discount: 0,
          tax: 0,
          total: qty * 20,
          paid: qty * 20,
          paymentMethod: 'نقدي',
          branchId: branch,
          items: [
            SalesInvoiceItemsCompanion.insert(
                invoiceId: 0,
                productId: product,
                quantity: qty,
                unitPrice: 20,
                total: qty * 20,
                sortOrder: const Value(1)),
          ],
        ).then((_) {});

    final errors = <String>[];
    Future<void> guarded(String tag, Future<void> Function() f) async {
      try {
        await f();
      } catch (e) {
        errors.add('$tag: $e');
      }
    }

    await Future.wait([
      guarded('sale', () => sell(a, 30)),
      guarded('edit-P1', () => edit(b, p1, 110, 10)),
      guarded('edit-P2', () => edit(c, p2, 100, 16)),
    ]);

    final pr = (await a.getProductById(product))!;
    final sumQty = ((await a.customSelect(
                'SELECT COALESCE(SUM(quantity),0) q FROM stock_movements '
                'WHERE product_id = ?',
                variables: [Variable<int>(product)]).getSingle())
            .data['q'] as num)
        .toDouble();
    final balQty = ((await a.customSelect(
                'SELECT COALESCE(SUM(quantity),0) q FROM inventory_balances '
                'WHERE product_id = ?',
                variables: [Variable<int>(product)]).getSingle())
            .data['q'] as num)
        .toDouble();
    final book = ((await a.customSelect(
                'SELECT COALESCE(SUM(quantity*unit_cost),0) b FROM stock_movements '
                'WHERE product_id = ?',
                variables: [Variable<int>(product)]).getSingle())
            .data['b'] as num)
        .toDouble();
    final gl = (await a.getInventoryGlReconciliation())!;
    // ignore: avoid_print
    print('[T0] ت0-16 PG errors=$errors stock=${pr.currentStock} '
        'Σmovements=$sumQty Σbalances=$balQty cost=${pr.costPrice} book=$book '
        'glBalance=${gl.glBalance} delta=${gl.delta}');

    expect(errors, isEmpty, reason: 'لا اختناق ولا رفض في التوازي: $errors');
    // 200 − 100 + 110 (P1) − 100 + 100 (P2) − 30 (بيع) = 180 مهما كان الترتيب.
    expect(pr.currentStock, closeTo(180, 0.001),
        reason: 'لا تحديث مفقود: FOR UPDATE في adjustStock');
    expect(sumQty, closeTo(180, 0.001), reason: 'Σ حركات = الرصيد');
    expect(balQty, closeTo(180, 0.001), reason: 'Σ inventory_balances = الرصيد');
    // مثبَّت بعد تشغيل ثلاث مرات متتالية: التكلفة ثابتة 12.857142… (= 90/7) في الثلاث.
    expect(pr.costPrice, closeTo(90 / 7, 0.001),
        reason: 'متوسط التكلفة النهائي ثابت عبر ثلاثة تشغيلات');
    expect(gl.glBalance, closeTo(2340, 0.01),
        reason: 'حساب المخزون في الأستاذ ثابت عبر ثلاثة تشغيلات');
    // ⚠️ خلاف الوثيقة («النتيجة النهائية حتمية»): قيمة دفتر الحركات **ليست**
    // حتمية — 2,114.2857 في التشغيل الأول و2,314.2857 في الثاني والثالث؛ فرق 200
    // سببه ترتيب تسعير حركات العكس بالمتوسط اللحظي (inventory_dao.dart:276).
    // نثبّت المجموعة المرصودة لا قيمة واحدة.
    expect(
        [2114.285714285714, 2314.285714285714]
            .any((v) => (book - v).abs() < 0.001),
        isTrue,
        reason: 'book=$book خارج القيمتين المرصودتين');
  });
}
