// DEFECT-010/011/012/013a — اختبارات انحدار إضافية (مداخل متعددة، تسابق، حذف).
@Tags(['qa', 'p0'])
library;

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/document_number_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sale_credit_party_guard.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';

import 'qa_world.dart';

typedef _F = ({QaWorld q, QaCatalog cat, QaUser cashier, int shift});

Future<_F> _fresh() async {
  final q = await QaWorld.create();
  await q.db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
  addTearDown(q.dispose);
  final cat = await q.seedCatalog(stockA: 50, stockB: 30);
  final cashier = await q.user(QaRole.cashier);
  await q.grantReturns(cashier);
  await q.grant(cashier, PermissionCodes.posPaymentCredit); // Business-rule cases, not role-default coverage.
  final shift = await q.openShift(cashier);
  return (q: q, cat: cat, cashier: cashier, shift: shift);
}

Future<Map<String, double>> _safeVsLedger(QaWorld q) async {
  final rows = await q.db.customSelect(
      'select s.name, s.balance b, '
      '(select coalesce(sum(l.debit - l.credit),0) from journal_entry_lines l '
      ' join journal_entries e on e.id = l.entry_id '
      ' where l.account_id = s.linked_account_id and e.is_deleted = 0) led '
      'from safes s where s.linked_account_id is not null').get();
  return {
    for (final r in rows)
      '${r.data['name']}':
          (r.data['b'] as num).toDouble() - (r.data['led'] as num).toDouble()
  };
}

void main() {
  group('نقيّ: nextDocumentNumber', () {
    test('أكبر لاحقة + 1 لا العدّ', () {
      expect(nextDocumentNumber(['Q-1-2', 'Q-1-3'], 'Q-1-'), 'Q-1-4');
      expect(nextDocumentNumber(['SO-00002', 'SO-00005'], 'SO-', width: 5),
          'SO-00006');
      expect(nextDocumentNumber([], 'SO-', width: 5), 'SO-00001');
      expect(nextDocumentNumber(['Q-1-x', 'Q-1-9y'], 'Q-1-'), 'Q-1-1');
    });
  });

  group('[DEFECT-010] آجل/جزئي بلا عميل', () {
    test('آجل بلا عميل يُرفض برمز customer_required_for_credit بلا أثر', () async {
      final f = await _fresh();
      final q = f.q;
      final before = await q.snapshot();
      final r = await q.sellRaw(f.cashier, [q.line(f.cat.a, 1, 100)],
          method: 'credit', paid: 0);
      expect(r.isSuccess, isFalse);
      expect(isCustomerRequiredForCredit(r.errorMessage), isTrue,
          reason: r.errorMessage);
      await q.expectNoEffect(before, why: 'آجل بلا عميل');
    });

    test('العميل النقدي النظامي لا يُقبل للآجل', () async {
      final f = await _fresh();
      final q = f.q;
      final cashCust = (await q.db
              .customSelect("select id from parties where system_role = 'cash_customer'")
              .get())
          .map((r) => (r.data['id'] as num).toInt())
          .toList();
      if (cashCust.isEmpty) return; // لا عميل نقدي مزروع في هذا العالم
      final r = await q.sellRaw(f.cashier, [q.line(f.cat.a, 1, 100)],
          method: 'credit', paid: 0, customerId: cashCust.first);
      expect(isCustomerRequiredForCredit(r.errorMessage), isTrue);
    });

    test('مسموح: آجل/جزئي بعميل، ونقدي كامل بلا عميل', () async {
      final f = await _fresh();
      final q = f.q;
      final c = await q.addCustomer('عميل آجل');
      final credit = await q.sellRaw(f.cashier, [q.line(f.cat.a, 1, 100)],
          method: 'credit', paid: 0, customerId: c);
      expect(credit.isSuccess, isTrue, reason: credit.errorMessage);
      final partial = await q.sellRaw(f.cashier, [q.line(f.cat.a, 2, 100)],
          method: 'mixed', cash: 100, bank: 50, paid: 150, customerId: c);
      expect(partial.isSuccess, isTrue, reason: partial.errorMessage);
      expect(await q.customerBalance(c), closeTo(150, 0.01));
      final cash = await q.sellRaw(f.cashier, [q.line(f.cat.b, 1, 80)]);
      expect(cash.isSuccess, isTrue, reason: cash.errorMessage);
      expect(await q.db.getPartyBalanceMismatches(), isEmpty);
    });

    test('تحويل طلب بيع بلا عميل إلى فاتورة يُرفض', () async {
      final f = await _fresh();
      final q = f.q;
      final id = await q.db.createSalesOrder(warehouseId: q.warehouseId,
          orderDate: DateTime.now(), items: [
        SalesOrderItemsCompanion.insert(
            orderId: 0, productId: f.cat.a, quantity: 1, unitPrice: 100, total: 100)
      ]);
      // P3-ج3: التحويل الكلي يشترط الاعتماد؛ بدونه يُرفض لسببٍ آخر فلا يختبر العميل.
      await q.db.updateSalesOrderStatus(id, 'confirmed');
      Object? err;
      try {
        await q.db.convertSOToInvoice(id);
      } catch (e) {
        err = e;
      }
      expect(err.toString(), contains(kCustomerRequiredForCreditCode));
    });

    group('API POST /api/sales (ومنه كاشير الهاتف)', () {
      Future<Response> post(_F f, {int? customerId, double paid = 0, String method = 'credit'}) async {
        final api = ApiSalesHandler(f.q.db, {});
        final user = f.cashier.id;
        await f.q.grant(f.cashier, PermissionCodes.salesCreate);
        await f.q.grant(f.cashier, PermissionCodes.posPaymentCredit); // DEFECT-026
        return api.postSale(Request('POST', Uri.parse('http://localhost/api/sales'),
            body: jsonEncode({
              'invoiceNumber': 'D10-${DateTime.now().microsecondsSinceEpoch}',
              'globalId': 'd10-${DateTime.now().microsecondsSinceEpoch}',
              'subtotal': 100, 'discount': 0, 'tax': 0, 'total': 100,
              'paid': paid, 'paymentMethod': method, 'customerId': customerId,
              'warehouseId': f.q.warehouseId, 'userId': user,
              'items': [
                {'productId': f.cat.a, 'quantity': 1, 'unitPrice': 100,
                 'discount': 0, 'total': 100, 'costPrice': 60}
              ],
            }),
            headers: {'content-type': 'application/json'},
            context: {ApiUserCtx.userIdKey: user}));
      }

      test('آجل بلا عميل ⇒ 422 ولا فاتورة', () async {
        final f = await _fresh();
        final r = await post(f);
        expect(r.statusCode, 422, reason: await r.readAsString());
        expect(((await f.q.db.customSelect('select count(*) c from sales_invoices').getSingle())
                .data['c'] as num).toInt(), 0);
      });

      test('جزئي بعميل مقبول، ونقدي كامل بلا عميل مقبول', () async {
        final f = await _fresh();
        final c = await f.q.addCustomer('عميل API');
        final ok = await post(f, customerId: c, paid: 40, method: 'cash');
        expect(ok.statusCode, 200, reason: await ok.readAsString());
        final cash = await post(f, paid: 100, method: 'cash');
        expect(cash.statusCode, 200, reason: await cash.readAsString());
      });
    });
  });

  group('[DEFECT-012] مرتجع بنكي على حساب خزنة البنك', () {
    test('مرتجعان جزئيان لفاتورة مختلطة ثم بطاقة: الخزنة = الأستاذ', () async {
      final f = await _fresh();
      final q = f.q;
      final mixed = await q.sell(f.cashier, [q.line(f.cat.a, 3, 100)],
          method: 'mixed', cash: 100, bank: 200);
      expect(await q.returnInvoice(f.cashier, mixed, {f.cat.a: 1}), isTrue);
      expect(await q.returnInvoice(f.cashier, mixed, {f.cat.a: 1}), isTrue);
      final card = await q.sell(f.cashier, [q.line(f.cat.b, 2, 80)], method: 'card');
      expect(await q.returnInvoice(f.cashier, card, {f.cat.b: 1}), isTrue);
      for (final e in (await _safeVsLedger(q)).entries) {
        expect(e.value, closeTo(0, kEps), reason: 'خزنة ${e.key}');
      }
      await q.journalBalanced();
    });

    test('مرتجع شراء نقدي: الخزنة = حسابها في الأستاذ', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      final sup = await q.addSupplier('مورد مرتجع');
      final inv = await q.purchase(acct, sup, {f.cat.a: (qty: 5, cost: 60)}, paid: 300);
      await q.purchaseReturn(inv, {f.cat.a: 2});
      for (final e in (await _safeVsLedger(q)).entries) {
        expect(e.value, closeTo(0, kEps), reason: 'خزنة ${e.key}');
      }
    });
  });

  group('[DEFECT-011] ترقيم المستندات', () {
    test('عروض الأسعار: بعد حذف الأول والأخير لا تكرار', () async {
      final f = await _fresh();
      final q = f.q;
      final repo = q.w.container.read(quotationsRepositoryProvider);
      Future<int> save() {
        final a = q.line(f.cat.a, 1, 100);
        return repo.saveQuotation(items: [a], customerId: null,
            warehouseId: q.warehouseId, userId: f.cashier.id,
            subtotal: a.total, discount: 0, tax: 0, total: a.total);
      }

      final ids = [for (var i = 0; i < 3; i++) await save()];
      await q.db.deleteQuotationAndItems(ids.last);
      await q.db.deleteQuotationAndItems(ids.first);
      await save();
      await save();
      final nums = (await q.db.customSelect('select quotation_number n from quotations').get())
          .map((r) => r.data['n'] as String)
          .toList();
      expect(nums.toSet().length, nums.length, reason: '$nums');
    });

    test('عروض الأسعار: خمس عمليات حفظ متسابقة بأرقام فريدة', () async {
      final f = await _fresh();
      final q = f.q;
      final repo = q.w.container.read(quotationsRepositoryProvider);
      Future<int> save() {
        final a = q.line(f.cat.a, 1, 100);
        return repo.saveQuotation(items: [a], customerId: null,
            warehouseId: q.warehouseId, userId: f.cashier.id,
            subtotal: a.total, discount: 0, tax: 0, total: a.total);
      }

      await Future.wait([for (var i = 0; i < 5; i++) save()]);
      final nums = (await q.db.customSelect('select quotation_number n from quotations').get())
          .map((r) => r.data['n'] as String)
          .toList();
      expect(nums.length, 5);
      expect(nums.toSet().length, 5, reason: '$nums');
    });

    test('أوامر البيع وأوامر الشراء: فريدة بعد الحذف وبالتسابق', () async {
      final f = await _fresh();
      final q = f.q;
      Future<int> so() => q.db.createSalesOrder(warehouseId: q.warehouseId,
              orderDate: DateTime.now(), items: [
            SalesOrderItemsCompanion.insert(
                orderId: 0, productId: f.cat.a, quantity: 1, unitPrice: 100, total: 100)
          ]);
      final sup = await q.addSupplier('مورد PO');
      Future<int> po() => q.db.createPurchaseOrder(supplierId: sup,
              warehouseId: q.warehouseId, orderDate: DateTime.now(), items: [
            PurchaseOrderItemsCompanion.insert(
                orderId: 0, productId: f.cat.a, quantity: 1, unitCost: 60, total: 60)
          ]);
      final s = [await so(), await so(), await so()];
      await q.db.deleteSalesOrder(s.first);
      await Future.wait([so(), so()]);
      final p = [await po(), await po(), await po()];
      await q.db.deletePurchaseOrder(p.first);
      await Future.wait([po(), po()]);
      for (final t in ['sales_orders', 'purchase_orders']) {
        final n = (await q.db.customSelect('select order_number n from $t').get())
            .map((r) => r.data['n'] as String)
            .toList();
        expect(n.toSet().length, n.length, reason: '$t $n');
      }
    });
  });

  group('[DEFECT-013a] كمية الشراء ≤ 0', () {
    test('صفر وسالب يُرفضان بلا أثر', () async {
      final f = await _fresh();
      final q = f.q;
      final acct = await q.user(QaRole.accountant);
      await q.grant(acct, PermissionCodes.purchasesCostEdit);
      final sup = await q.addSupplier('مورد 013a');
      final before = await q.snapshot();
      for (final qty in [0.0, -1.0]) {
        Object? err;
        try {
          await q.purchase(acct, sup, {f.cat.a: (qty: qty, cost: 60)});
        } catch (e) {
          err = e;
        }
        expect(err, isNotNull, reason: 'qty=$qty');
      }
      await q.expectNoEffect(before, why: 'شراء كمية ≤ 0');
    });
  });
}
