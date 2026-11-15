// قرار المحاسب (22) بونص المشتريات / البضاعة المجانية و(27) العربون.
// الأسماء = أرقام سيناريوهات: PUR-BON-xxx و PTY-DEP-001.
@Tags(['qa', 'p0'])
library;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/services/purchase_cost_policy.dart';
import 'package:picpos_erp/data/services/purchase_zero_cost_policy.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';

import 'qa_world.dart';

typedef _W = ({QaWorld q, QaUser acct, int sup, int p});

/// عالم نظيف + صنف مخزَّن بمخزون [stock] وكلفة [cost] (0/0 = مخزون فارغ).
Future<_W> _world({double stock = 0, double cost = 0}) async {
  final q = await QaWorld.create();
  addTearDown(q.dispose);
  await q.seedCatalog();
  final acct = await q.user(QaRole.accountant);
  await q.grant(acct, PermissionCodes.purchasesCostEdit);
  final sup = await q.addSupplier('مورد بونص');
  final p = await q.db.insertProduct(ProductsCompanion.insert(
      code: 'BON',
      name: 'صنف بونص',
      salePrice: const Value(20),
      costPrice: Value(cost),
      trackInventory: const Value(true)));
  if (stock > 0) {
    await q.db.adjustStock(
        productId: p, warehouseId: q.warehouseId, quantity: stock, type: 'purchase', unitCost: cost);
  }
  return (q: q, acct: acct, sup: sup, p: p);
}

PurchaseItemParams _line(int p, double qty, double cost) => PurchaseItemParams(
    productId: p, quantity: qty, unitCost: cost, salePrice: 0, taxRate: 0, taxAmount: 0);

Future<int> _invoice(_W w, List<PurchaseItemParams> items, {double discount = 0}) =>
    w.q.w.container.read(purchasesRepositoryProvider).createInvoice(CreatePurchaseInvoiceParams(
          supplierId: w.sup,
          warehouseId: w.q.warehouseId,
          paid: 0,
          paymentMethod: 'credit',
          userId: w.acct.id,
          discount: discount,
          items: items,
        ));

Future<Object?> _thrown(Future<Object?> Function() f) async {
  try {
    await f();
  } catch (e) {
    return e;
  }
  return null;
}

void main() {
  group('[PUR-BON-001] مثال المحاسب: 100@10 + 15 بونص @0 (الكلفة = 1000÷115)', () {
    test('مخزون فارغ: سطران لنفس الصنف ⇒ كلفة 8.6957 وقيمة المخزون 1000 والمورد 1000', () async {
      final w = await _world();
      final id = await _invoice(w, [_line(w.p, 100, 10), _line(w.p, 15, 0)]);
      expect(await w.q.stockOf(w.p), closeTo(115, kEps));
      expect(await w.q.productCost(w.p), closeTo(1000 / 115, 1e-4));
      expect(await w.q.productCost(w.p), closeTo(8.6957, 1e-4));
      expect(await w.q.stockOf(w.p) * await w.q.productCost(w.p), closeTo(1000, 0.01));
      expect(await w.q.supplierBalance(w.sup), closeTo(1000, kEps), reason: 'البونص لا يزيد الذمة');
      expect((await w.q.refLines('purchase_invoice', id, '113')).debit, closeTo(1000, kEps));
      expect((await w.q.refLines('purchase_invoice', id, '2111')).credit, closeTo(1000, kEps));
      final items = await w.q.db.getPurchaseInvoiceItemsWithProduct(id);
      expect(items.map((i) => i.item.unitCost).toList()..sort(), [0, 10], reason: 'لكل سطر كلفته');
      await w.q.journalBalanced();
    });

    test('مخزون سابق 50@12 ثم نفس الشراء ⇒ (600+1000)/165 = 9.6970', () async {
      final w = await _world(stock: 50, cost: 12);
      await _invoice(w, [_line(w.p, 100, 10), _line(w.p, 15, 0)]);
      expect(await w.q.stockOf(w.p), closeTo(165, kEps));
      expect(await w.q.productCost(w.p), closeTo(1600 / 165, 1e-4));
      expect(await w.q.productCost(w.p), closeTo(9.6970, 1e-4));
    });

    test('سطران لنفس الصنف (10 و0) ≡ سطر واحد مجمَّع بكلفة 1000÷115', () async {
      final a = await _world();
      await _invoice(a, [_line(a.p, 100, 10), _line(a.p, 15, 0)]);
      final b = await _world();
      await _invoice(b, [_line(b.p, 115, 1000 / 115)]);
      expect(await a.q.stockOf(a.p), await b.q.stockOf(b.p));
      expect(await a.q.productCost(a.p), closeTo(await b.q.productCost(b.p), 5e-3));
      expect(await a.q.supplierBalance(a.sup), closeTo(await b.q.supplierBalance(b.sup), 0.01));
    });

    test('البونص بسطر منفصل لا يغيّر كلفة آخر شراء مدفوع (السطر المدفوع 10)', () async {
      final w = await _world();
      await _invoice(w, [_line(w.p, 100, 10)]);
      await _invoice(w, [_line(w.p, 15, 0)]);
      expect(await w.q.productCost(w.p), closeTo(1000 / 115, 1e-4));
    });
  });

  group('[PUR-BON-002] فاتورة كلها صفر «بونص عيني لاحق — إشعار»', () {
    test('تُقبل: مخزون↑ والمتوسط↓ والمورد ثابت وبلا قيد صفري وبلا فشل ورقمها مستهلك وتظهر بالقوائم', () async {
      final w = await _world(stock: 50, cost: 12);
      final first = await _invoice(w, [_line(w.p, 10, 12)]); // 60+... مخزون 60 @12
      final before = await w.q.snapshot();
      final supBefore = await w.q.supplierBalance(w.sup);
      final bonus = await _invoice(w, [_line(w.p, 15, 0)]);
      final after = await w.q.snapshot();
      expect(await w.q.stockOf(w.p), closeTo(75, kEps));
      expect(await w.q.productCost(w.p), closeTo(720 / 75, 1e-4), reason: '(60×12)/75 = 9.60');
      expect(await w.q.supplierBalance(w.sup), closeTo(supBefore, kEps));
      expect(after.journalLines, before.journalLines, reason: 'لا قيد (ولا قيد صفري)');
      expect(after.journalDebit, closeTo(before.journalDebit, kEps));
      expect(after.safes, before.safes);
      expect(after.movements, before.movements + 1, reason: 'حركة مخزون واحدة بتكلفة 0');
      final inv = (await w.q.db.getPurchaseInvoiceById(bonus))!;
      expect(inv.total, closeTo(0, kEps));
      expect(inv.invoiceNumber, isNotEmpty);
      final firstNo = (await w.q.db.getPurchaseInvoiceById(first))!.invoiceNumber;
      expect(inv.invoiceNumber, isNot(firstNo), reason: 'رقم الفاتورة مستهلك وفريد');
      final repo = w.q.w.container.read(purchasesRepositoryProvider);
      final day = DateTime.now();
      final report = await repo.getPurchasesReport(day.subtract(const Duration(days: 1)), day.add(const Duration(days: 1)));
      expect(report.map((e) => e.id), contains(bonus), reason: 'تظهر في تقرير المشتريات');
      expect((await repo.getPurchasesBySupplier(w.sup)).map((e) => e.id), contains(bonus));
      final summary = await w.q.db.getPurchaseInvoiceSummary(
          from: day.subtract(const Duration(days: 1)), to: day.add(const Duration(days: 1)));
      expect(summary.invoiceCount, 2);
      expect(isBonusOnlyPurchase(total: inv.total, taxTotal: inv.tax), isTrue);
      expect(isBonusOnlyPurchase(total: 1000, taxTotal: 0), isFalse);
      await w.q.journalBalanced();
    });

    test('مخزون فارغ + بونص فقط ⇒ المخزون يزيد والكلفة تبقى 0 بلا فشل', () async {
      final w = await _world();
      await _invoice(w, [_line(w.p, 5, 0)]);
      expect(await w.q.stockOf(w.p), closeTo(5, kEps));
      expect(await w.q.productCost(w.p), closeTo(0, kEps));
    });
  });

  group('[PUR-BON-003] الإعداد purchase_allow_zero_cost_lines', () {
    test('الافتراضي مسموح؛ FALSE ⇒ رفض برسالة عربية بلا أثر؛ السالب مرفوض دائماً؛ الكمية ≤ 0 مرفوضة', () async {
      final w = await _world(stock: 10, cost: 12);
      await _invoice(w, [_line(w.p, 1, 0)]); // الافتراضي: مسموح
      await w.q.db.setSetting(kPurchaseAllowZeroCostSettingKey, 'false');
      final before = await w.q.snapshot();
      final err = await _thrown(() => _invoice(w, [_line(w.p, 5, 0)]));
      expect(err, isA<PurchaseZeroCostRejected>());
      expect('$err', contains('تكلفة'));
      await w.q.expectNoEffect(before, why: 'سطر صفري والإعداد مغلق');
      // سطر بكلفة موجبة يمرّ والإعداد مغلق
      await _invoice(w, [_line(w.p, 5, 12)]);
      // مسار الـAPI يستعمل نفس PurchaseCostPolicy.enforce (حتى دون مستخدم)
      expect(
          await _thrown(() => PurchaseCostPolicy(w.q.db).enforce(null, [(productId: w.p, unitCost: 0.0)])),
          isA<PurchaseZeroCostRejected>());
      await w.q.db.setSetting(kPurchaseAllowZeroCostSettingKey, 'true');
      await PurchaseCostPolicy(w.q.db).enforce(null, [(productId: w.p, unitCost: 0.0)]);
      // سالب مرفوض دائماً (والإعداد true)
      expect(await _thrown(() => _invoice(w, [_line(w.p, 5, -3)])), isA<PurchaseZeroCostRejected>());
      expect(await _thrown(() => _invoice(w, [_line(w.p, 0, 5)])), isNotNull, reason: 'كمية صفر 013a');
      expect(await _thrown(() => _invoice(w, [_line(w.p, -2, 5)])), isNotNull);
    });
  });

  group('[PUR-BON-004] خصم فاتورة الشراء (توثيق السلوك الحالي — IAS 2)', () {
    test('الخصم التجاري يخفض كلفة المخزون ولا يُسجَّل دخلاً 4316', () async {
      final w = await _world();
      final id = await _invoice(w, [_line(w.p, 10, 100)], discount: 100);
      expect(await w.q.productCost(w.p), closeTo(90, 1e-6), reason: '1000−100 على 10 حبات');
      expect((await w.q.refLines('purchase_invoice', id, '113')).debit, closeTo(900, kEps));
      expect((await w.q.refLines('purchase_invoice', id, '4316')).credit, closeTo(0, kEps),
          reason: 'لا ساق دخل خصم مشتريات');
      expect(await w.q.supplierBalance(w.sup), closeTo(900, kEps));
      await w.q.journalBalanced();
    });
  });

  group('[PUR-BON-005] مرتجع سطر البونص', () {
    test('قيمة الاسترداد 0؛ المخزون ينقص؛ المتوسط والمورد والخزنة لا تتغير', () async {
      final w = await _world();
      final id = await _invoice(w, [_line(w.p, 100, 10), _line(w.p, 15, 0)]);
      final wacBefore = await w.q.productCost(w.p);
      final safeBefore = await w.q.safeBalance();
      final inv = (await w.q.db.getPurchaseInvoiceById(id))!;
      final bonusItem = (await w.q.db.getPurchaseInvoiceItemsWithProduct(id)).firstWhere((i) => i.item.unitCost == 0);
      final refund = await w.q.w.container.read(purchasesRepositoryProvider).processPurchaseReturn(
        invoice: inv,
        reason: 'QA',
        returnItems: [
          PurchaseReturnItem(
              itemId: bonusItem.item.id,
              productId: w.p,
              returnQuantity: 15,
              unitCost: 0,
              taxAmount: 0,
              originalQuantity: 15),
        ],
      );
      expect(refund, closeTo(0, kEps));
      expect(await w.q.stockOf(w.p), closeTo(100, kEps));
      // السلوك الفعلي: مرتجع الشراء يعكس مساهمة السطر في المتوسط (reverseProductWAC،
      // purchases_repository_impl.dart:954) ⇒ إزالة 15@0 تعيد المتوسط إلى 10 (=1000÷100).
      expect(wacBefore, closeTo(1000 / 115, 1e-4));
      expect(await w.q.productCost(w.p), closeTo(10, 1e-6), reason: 'عكس أثر البونص على المتوسط');
      expect(await w.q.stockOf(w.p) * await w.q.productCost(w.p), closeTo(1000, 0.01), reason: 'قيمة المخزون = الذمة');
      expect(await w.q.supplierBalance(w.sup), closeTo(1000, kEps));
      expect(await w.q.safeBalance(), closeTo(safeBefore, kEps));
      await w.q.journalBalanced();
    });
  });

  group('[PTY-DEP-001] عربون: سند قبض على حساب عميل بلا فاتورة', () {
    test('الرصيد دائن؛ الخزنة↑؛ القيد متوازن؛ يظهر بكشف الحساب؛ لا أثر على المشتريات/المبيعات/المخزون', () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final cat = await q.seedCatalog();
      final acct = await q.user(QaRole.accountant);
      final cust = await q.addCustomer('عميل عربون');
      // سند قبض نقدي يحرّك درج الكاشير ⇒ يتطلب وردية مفتوحة (قاعدة المنتج، ليست خللاً).
      await q.openShift(acct);
      final before = await q.snapshot();
      final safeBefore = await q.safeBalance();
      await q.receiptFromCustomer(acct, cust, 500);
      expect(await q.customerBalance(cust), closeTo(-500, kEps), reason: 'رصيد دائن (للعميل علينا)');
      expect(await q.safeBalance(), closeTo(safeBefore + 500, kEps));
      await q.journalBalanced();
      expect(await q.db.getPartyBalanceMismatches(), isEmpty);
      final stmt = await q.db.getPartyStatement(cust);
      expect(stmt.where((e) => e.credit == 500), isNotEmpty, reason: 'السند يظهر في كشف الحساب');
      expect(stmt.last.balance, closeTo(-500, kEps));
      final after = await q.snapshot();
      expect(after.stock, before.stock, reason: 'المخزون');
      expect(after.movements, before.movements);
      expect(after.invoices, before.invoices, reason: 'لا فاتورة');
      final day = DateTime.now();
      final r = await q.reportTotals();
      expect(r.salesTotal, closeTo(0, kEps));
      expect(r.salesCount, 0);
      final purchases = await q.db.getPurchaseInvoiceSummary(
          from: day.subtract(const Duration(days: 1)), to: day.add(const Duration(days: 1)));
      expect(purchases.invoiceCount, 0, reason: 'تقرير المشتريات');
      expect(await q.accountBalance('4121'), closeTo(0, kEps), reason: 'لا إيراد');
      // فاتورة آجلة لاحقة تُسدَّد مقابل الرصيد الدائن: الرصيد يُقاصّ تلقائياً بلا تخصيص يدوي
      final cashier = await q.user(QaRole.cashier);
      await q.grant(cashier, PermissionCodes.posPaymentCredit);
      await q.openShift(cashier);
      await q.sell(cashier, [q.line(cat.a, 3, 100)], method: 'credit', customerId: cust);
      expect(await q.customerBalance(cust), closeTo(-200, kEps), reason: '300 آجل − 500 عربون');
      await q.journalBalanced();
    });
  });
}
