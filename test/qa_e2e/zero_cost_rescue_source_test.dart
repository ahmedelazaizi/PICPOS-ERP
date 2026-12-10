// DEFECT-028 — مصدر «إنقاذ» متوسط المستودع تحت zero_cost_policy=block.
// القرار المحاسبي: لا بيع/صرف لصنف تكلفته صفرية إلا بعد فاتورة شراء أو تسوية
// جردية بتكلفة. متوسط المستودع (`inventory_balances.average_cost`) لا يُنقذ
// البيع إلا إن كان مصدره تسوية جردية بتكلفة؛ أي حركة أخرى (مرتجع، تحويل وارد…)
// لا تُعدّ مصدر تكلفة.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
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
  var seq = 0;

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
    sup = await q.addSupplier('مورد المصدر');
    await q.openShift(cashier);
    await q.db.setSetting('zero_cost_policy', 'block');
  });
  tearDown(() => q.dispose());

  /// صنف تكلفته صفر + رصيد 5 بتسوية بلا تكلفة (لا تكلفة معروفة أبداً).
  Future<int> zeroCostProduct(String code) async {
    final pid = await q.db.insertProduct(ProductsCompanion.insert(
        code: code,
        name: 'صنف $code',
        salePrice: const Value(100),
        trackInventory: const Value(true)));
    await q.db.adjustStock(
        productId: pid, warehouseId: q.warehouseId, quantity: 5, type: 'adjustment');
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

  Future<Response> serverSale(int pid) {
    final n = ++seq;
    return ApiSalesHandler(q.db, {}).postSale(Request(
      'POST',
      Uri.parse('http://localhost/api/sales'),
      body: jsonEncode({
        'invoiceNumber': 'ZR-$n',
        'globalId': 'zr-gid-$n',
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
  }

  Future<void> expectBlockedEverywhere(int pid) async {
    final before = await q.snapshot();
    final ui = await q.sellRaw(cashier, [q.line(pid, 1, 100)]);
    expect(ui.isSuccess, isFalse, reason: 'الواجهة (البيع السريع) يجب أن تمنع');
    expect((ui as SaleFailure).costRequiredProductId, pid);
    await expectLater(a4Sale(pid), throwsA(isA<CostRequiredException>()));
    final r = await serverSale(pid);
    final body = await r.readAsString();
    expect(r.statusCode, 422, reason: body);
    expect((jsonDecode(body) as Map)['code'], 'ZERO_COST_BLOCKED');
    expect(await count('sales_invoices'), 0);
    await q.expectNoEffect(before, why: 'بيع مرفوض بالتكلفة الصفرية');
  }

  Future<void> expectPassesEverywhere(int pid) async {
    final inv = await q.sell(cashier, [q.line(pid, 1, 100)]);
    expect((await q.db.getSalesInvoiceItems(inv)).single.costPrice, greaterThan(0));
    expect(await a4Sale(pid), greaterThan(0));
    final r = await serverSale(pid);
    expect(r.statusCode, 200, reason: await r.readAsString());
  }

  test('(أ) تكلفة صفر بلا شراء ولا تسوية بتكلفة ⇒ ممنوع في الواجهة وA4 وAPI', () async {
    final pid = await zeroCostProduct('A');
    expect(await q.productCost(pid), 0);
    await expectBlockedEverywhere(pid);
  });

  test('(ب) الصنف نفسه بعد تسوية جردية بتكلفة ⇒ يمرّ بمتوسط المستودع', () async {
    final pid = await zeroCostProduct('B');
    await expectBlockedEverywhere(pid);
    await q.db.adjustStock(
        productId: pid, warehouseId: q.warehouseId, quantity: 5, type: 'adjustment', unitCost: 4);
    expect(await q.productCost(pid), 0, reason: 'التسوية لا تحدّث cost_price');
    await expectPassesEverywhere(pid);
  });

  test('(ب2) رصيد افتتاحي بتكلفة وحدة (opening_stock) يُعدّ تسوية بتكلفة', () async {
    final pid = await q.db.insertProduct(ProductsCompanion.insert(
        code: 'B2', name: 'صنف B2', salePrice: const Value(100), trackInventory: const Value(true)));
    await q.db.adjustStock(
        productId: pid, warehouseId: q.warehouseId, quantity: 5, type: 'opening_stock', unitCost: 4);
    expect(await q.productCost(pid), 0);
    await expectPassesEverywhere(pid);
  });

  test('(ج) الصنف نفسه بعد فاتورة شراء ⇒ يمرّ', () async {
    final pid = await zeroCostProduct('C');
    await expectBlockedEverywhere(pid);
    await q.purchase(acct, sup, {pid: (qty: 4, cost: 3)});
    expect(await q.productCost(pid), greaterThan(0));
    await expectPassesEverywhere(pid);
  });

  for (final type in ['return', 'transfer_in', 'void_reversal', 'edit_reversal']) {
    test('(د) متوسط مستودع ناتج عن حركة غير جردية ($type) لا يُنقذ البيع', () async {
      final pid = await q.db.insertProduct(ProductsCompanion.insert(
          code: 'D$type', name: 'صنف D$type', salePrice: const Value(100), trackInventory: const Value(true)));
      await q.db.adjustStock(
          productId: pid, warehouseId: q.warehouseId, quantity: 5, type: type, unitCost: 4);
      final bal = await (q.db.select(q.db.inventoryBalances)
            ..where((b) => b.productId.equals(pid)))
          .getSingle();
      // ignore: avoid_print
      print('[ZR-DIAG] type=$type cost_price=${await q.productCost(pid)} wh_avg=${bal.averageCost}');
      await expectBlockedEverywhere(pid);
    });
  }
}
