// DEFECT-028 المرحلة A — قرار الافتراضي (المالك والمحاسب 2026-11-20):
// `zero_cost_policy` الافتراضي = block. لا بيع ولا صرف لصنف تكلفته صفر إلا بعد
// فاتورة شراء أو تسوية جردية، ما لم يضبط المستخدم warn/allow صراحةً.
// كل اختبار هنا يمحو مفتاح الإعداد في التجهيز ليمثّل «منشأة لم تضبطه».
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/cost_basis_resolver.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sale_cost_resolver.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart' show SaleFailure;
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';
import 'package:shelf/shelf.dart';

import 'qa_world.dart';

void main() {
  late QaWorld q;
  late QaUser acct;
  late QaUser cashier;
  late int sup;

  setUp(() async {
    DiagnosticLogger.enableTestMode();
    StockShortagePolicyService.resetCacheForTest();
    q = await QaWorld.create();
    await q.db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
    AuditLog.configure(ActivityLogger(q.db));
    acct = await q.user(QaRole.accountant);
    cashier = await q.user(QaRole.cashier);
    await q.grant(acct, PermissionCodes.purchasesCostEdit);
    await q.grant(cashier, PermissionCodes.posPaymentCredit);
    sup = await q.addSupplier('مورد الافتراضي');
    await q.openShift(cashier);
    // «منشأة لم تضبط الإعداد»: لا صف في settings.
    await q.db.customStatement("DELETE FROM settings WHERE key = 'zero_cost_policy'");
  });
  tearDown(() => q.dispose());

  Future<int> zeroCostProduct(String code, {double stock = 5}) async {
    final pid = await q.db.insertProduct(ProductsCompanion.insert(
        code: code,
        name: 'صنف صفري $code',
        salePrice: const Value(100),
        trackInventory: const Value(true)));
    await q.db.adjustStock(
        productId: pid, warehouseId: q.warehouseId, quantity: stock, type: 'adjustment');
    return pid;
  }

  Future<int> count(String table) async =>
      (await q.db.customSelect('select count(*) c from $table').getSingle()).data['c'] as int;

  Future<int> a4Sale(int pid) => q.w.container.read(salesRepositoryProvider).createSalesInvoice(
        customerId: null,
        warehouseId: q.warehouseId,
        userId: cashier.id,
        subtotal: 100,
        discount: 0,
        tax: 0,
        total: 100,
        paid: 100,
        paymentMethod: 'cash',
        cashSafeId: q.cashSafeId,
        items: [q.line(pid, 1, 100)],
      );

  Future<int> issue(int pid, double qty) =>
      q.w.container.read(inventoryServiceProvider).createIssueBond(
          items: [InventoryBondItemsCompanion.insert(bondId: 0, productId: pid, quantity: qty)],
          warehouseId: q.warehouseId,
          userId: cashier.id);

  Future<Response> serverSale(int pid, String gid) =>
      ApiSalesHandler(q.db, {}).postSale(Request(
        'POST',
        Uri.parse('http://localhost/api/sales'),
        body: jsonEncode({
          'invoiceNumber': 'ZC-$gid',
          'globalId': gid,
          'subtotal': 100,
          'discount': 0,
          'tax': 0,
          'total': 100,
          'paid': 100,
          'paymentMethod': 'cash',
          'warehouseId': q.warehouseId,
          'userId': cashier.id,
          'items': [
            {'productId': pid, 'quantity': 1, 'unitPrice': 100, 'discount': 0, 'total': 100, 'costPrice': 0}
          ],
        }),
        headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: cashier.id},
      ));

  Matcher resolvesBy(String name) => allOf(
      contains(name), contains('فاتورة شراء'), contains('تسوية جردية'));

  group('الافتراضي', () {
    test('بلا مفتاح: المحلِّل يقرأ block', () async {
      expect(kDefaultZeroCostPolicy, 'block');
      expect(await SaleCostResolver(q.db).policy(), 'block');
    });

    test('منشأة جديدة: قاعدة بذرتها التهيئة تحمل block', () async {
      final fresh = AppDatabase.forTesting(); // يبذر عند الفتح
      addTearDown(fresh.close);
      expect(await fresh.getSettingValue('zero_cost_policy'), 'block');
    });

    test('قيمة ضبطها المستخدم تُقرأ كما هي ولا يغيّرها الافتراضي', () async {
      for (final v in ['warn', 'allow']) {
        await q.db.setSetting('zero_cost_policy', v);
        expect(await SaleCostResolver(q.db).policy(), v);
      }
    });
  });

  group('الافتراضي block يمنع كل المسارات برسالة عربية', () {
    test('البيع السريع (completeSalesTransaction)', () async {
      final pid = await zeroCostProduct('QS');
      final before = await q.snapshot();
      final r = await q.sellRaw(cashier, [q.line(pid, 1, 100)]);
      expect(r.isSuccess, isFalse);
      expect(r.errorMessage, resolvesBy('صنف صفري QS'));
      expect((r as SaleFailure).costRequiredProductId, pid);
      await q.expectNoEffect(before, why: 'بيع مرفوض بالتكلفة الصفرية');
      expect(await q.stockOf(pid), 5);
    });

    test('فاتورة A4 (SalesRepository.createSalesInvoice)', () async {
      final pid = await zeroCostProduct('A4');
      final before = await q.snapshot();
      await expectLater(
          a4Sale(pid),
          throwsA(isA<CostRequiredException>().having(
              (e) => e.toString(), 'message', resolvesBy('صنف صفري A4'))));
      await q.expectNoEffect(before, why: 'فاتورة A4 مرفوضة');
    });

    test('الخادم/الهاتف M1 (postSale): 422 ZERO_COST_BLOCKED برسالة واضحة', () async {
      final pid = await zeroCostProduct('SV');
      final r = await serverSale(pid, 'zc-srv-1');
      final body = await r.readAsString();
      expect(r.statusCode, 422, reason: body);
      final j = jsonDecode(body) as Map;
      expect(j['code'], 'ZERO_COST_BLOCKED');
      expect(j['error'], resolvesBy('صنف صفري SV'));
      expect(await count('sales_invoices'), 0);
      expect(await q.stockOf(pid), 5);
    });

    test('سند الإخراج: يُرفض ولا يبقى سند ولا حركة ولا قيد', () async {
      final pid = await zeroCostProduct('BO');
      final before = [await count('inventory_bonds'), await count('stock_movements'), await count('journal_entries')];
      await expectLater(
          issue(pid, 1),
          throwsA(isA<OutboundCostRequiredException>().having(
              (e) => e.toString(), 'message', resolvesBy('صنف صفري BO'))));
      expect([await count('inventory_bonds'), await count('stock_movements'), await count('journal_entries')], before);
      expect(await q.stockOf(pid), 5);
    });
  });

  group('إعداد مضبوط صراحةً يُحترم', () {
    for (final policy in ['warn', 'allow']) {
      test('$policy: البيع السريع وA4 والخادم وسند الإخراج تمرّ بتكلفة صفر', () async {
        await q.db.setSetting('zero_cost_policy', policy);
        final p1 = await zeroCostProduct('P1$policy');
        expect((await q.sellRaw(cashier, [q.line(p1, 1, 100)])).isSuccess, isTrue);
        final p2 = await zeroCostProduct('P2$policy');
        expect(await a4Sale(p2), greaterThan(0));
        final p3 = await zeroCostProduct('P3$policy');
        final r = await serverSale(p3, 'zc-$policy-1');
        expect(r.statusCode, 200, reason: await r.readAsString());
        final p4 = await zeroCostProduct('P4$policy');
        await issue(p4, 1);
        expect(await q.stockOf(p4), 4);
      });
    }

    test('block صريحة ما زالت تمنع', () async {
      await q.db.setSetting('zero_cost_policy', 'block');
      final pid = await zeroCostProduct('EB');
      final r = await q.sellRaw(cashier, [q.line(pid, 1, 100)]);
      expect(r.isSuccess, isFalse);
    });
  });

  group('الحل: فاتورة شراء أو تسوية جردية أو تكلفة غير صفرية', () {
    test('بعد فاتورة شراء بتكلفة: البيع السريع وA4 وسند الإخراج تمرّ بتكلفة الصنف', () async {
      final pid = await zeroCostProduct('PU');
      await q.purchase(acct, sup, {pid: (qty: 4, cost: 3)}); // (5×0 + 4×3)/9 = 1.333
      final cost = await q.productCost(pid);
      expect(cost, greaterThan(0));
      final inv = await q.sell(cashier, [q.line(pid, 1, 100)]);
      expect((await q.db.getSalesInvoiceItems(inv)).single.costPrice, closeTo(cost, 1e-9));
      expect(await a4Sale(pid), greaterThan(0));
      await issue(pid, 1);
      expect(await q.stockOf(pid), 6);
    });

    test('بعد تسوية جردية بتكلفة: البيع وسند الإخراج يمرّان بمتوسط المستودع', () async {
      final pid = await zeroCostProduct('ST');
      await q.db.adjustStock(
          productId: pid, warehouseId: q.warehouseId, quantity: 5, type: 'adjustment', unitCost: 4);
      expect(await q.productCost(pid), 0, reason: 'التسوية لا تحدّث cost_price');
      final inv = await q.sell(cashier, [q.line(pid, 1, 100)]);
      expect((await q.db.getSalesInvoiceItems(inv)).single.costPrice, closeTo(2, 1e-9),
          reason: '(5×0 + 5×4)/10 متوسط المستودع');
      await issue(pid, 1);
      expect(await q.stockOf(pid), 8);
    });

    test('صنف تكلفته غير صفرية يمرّ بلا إعداد', () async {
      final pid = await q.db.insertProduct(ProductsCompanion.insert(
          code: 'NZ',
          name: 'صنف بتكلفة',
          salePrice: const Value(100),
          costPrice: const Value(7),
          trackInventory: const Value(true)));
      await q.db.adjustStock(
          productId: pid, warehouseId: q.warehouseId, quantity: 5, type: 'purchase', unitCost: 7);
      final inv = await q.sell(cashier, [q.line(pid, 1, 100)]);
      expect((await q.db.getSalesInvoiceItems(inv)).single.costPrice, 7);
      await issue(pid, 1);
      final r = await serverSale(pid, 'zc-nz-1');
      expect(r.statusCode, 200, reason: await r.readAsString());
    });

    test('صنف غير متعقَّب (خدمة) لا يُمنع بلا تكلفة', () async {
      final svc = await q.db.insertProduct(ProductsCompanion.insert(
          code: 'SVC', name: 'خدمة', salePrice: const Value(50), trackInventory: const Value(false)));
      expect((await q.sellRaw(cashier, [q.line(svc, 1, 50)])).isSuccess, isTrue);
    });
  });
}
