import 'dart:convert';

import 'package:drift/drift.dart' show BooleanExpressionOperators, OrderingTerm, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';

/// DEFECT-118 — كلُّ الحالات عبر `POST /api/m1/pos/returns` الحقيقي على قاعدة
/// اختبارٍ في الذاكرة. المرجعُ: `calculateReturnRefundTotal` (نفسُ صيغة سطح
/// المكتب) — إجماليُّ المرتجع الكامل = إجماليُّ الأصل بالضبط.
class _Env {
  _Env(this.db, this.user, this.branch, this.warehouse, this.product);
  final AppDatabase db;
  final int user, branch, warehouse, product;
  int _seq = 0;

  Future<int> sale({
    required double subtotal,
    required double discount,
    required double tax,
    required double total,
    required double lineTotal,
    double lineDiscount = 0,
    double lineTax = 0,
    String method = 'cash',
    int? customerId,
    double? paid,
  }) =>
      db.createSalesInvoice(
        invoiceNumber: 'RC-ORIG-${++_seq}', warehouseId: warehouse,
        branchId: branch, userId: user, customerId: customerId,
        subtotal: subtotal, discount: discount, tax: tax, total: total,
        paid: paid ?? total, paymentMethod: method, globalId: 'rc-orig-$_seq',
        items: [
          SalesInvoiceItemsCompanion(
            productId: Value(product), quantity: const Value(10),
            unitPrice: const Value(100), discount: Value(lineDiscount),
            total: Value(lineTotal), costPrice: const Value(60),
            taxRate: Value(lineTax > 0 ? 14 : 0), taxAmount: Value(lineTax),
          )
        ],
      );

  Future<int> lineId(int invoice) async =>
      (await db.getSalesInvoiceItems(invoice)).single.id;

  Future<(int, Map<String, dynamic>)> ret(
      int invoice, double qty, {String method = 'cash'}) async {
    final line = await lineId(invoice);
    final response = await ApiHandler(db).buildRouter().call(Request('POST',
      Uri.parse('http://localhost/api/m1/pos/returns'),
      headers: {'Content-Type': 'application/json'},
      context: {ApiUserCtx.userIdKey: user, 'lanDeviceKind': 'pos',
        'lanDeviceBranchId': branch},
      body: jsonEncode({'globalId': 'rc-ret-${++_seq}',
        'originalInvoiceId': invoice, 'reason': 'return',
        'paymentMethod': method,
        'items': [{'id': line, 'quantity': qty}]}),
    ));
    final text = await response.readAsString();
    Map<String, dynamic> json;
    try {
      final d = jsonDecode(text);
      json = d is Map<String, dynamic> ? d : {'raw': text};
    } catch (_) {
      json = {'raw': text};
    }
    return (response.statusCode, json);
  }

  Future<List<SalesInvoiceData>> returns() => (db.select(db.salesInvoices)
        ..where((s) => s.saleType.equals('return'))
        ..orderBy([(s) => OrderingTerm.asc(s.id)]))
      .get();

  Future<double> returnsTotal() async =>
      (await returns()).fold<double>(0, (s, r) => s + r.total);

  Future<double> stock() async => (await db.getProductById(product))!.currentStock;
}

Future<_Env> _env() async {
  final db = AppDatabase.forTesting();
  addTearDown(db.close);
  AuditLog.configure(ActivityLogger(db));
  final role = await db.into(db.roles).insert(
      RolesCompanion.insert(name: 'return-cap', isSystemRole: const Value(false)));
  final user = await db.createUser(username: 'return_cap', password: 'pw123456',
      displayName: 'Return cap', roleId: role);
  for (final code in [PermissionCodes.posAccess, PermissionCodes.salesReturnCreate]) {
    final permission = await (db.select(db.permissions)..where((p) => p.code.equals(code))).getSingle();
    await db.into(db.rolePermissions).insert(RolePermissionsCompanion.insert(
        roleId: role, permissionId: permission.id));
  }
  final branch = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'Return cap branch'));
  final warehouse = await db.into(db.warehouses).insert(
      WarehousesCompanion.insert(name: 'Return cap warehouse', branchId: Value(branch)));
  final product = await db.insertProduct(ProductsCompanion.insert(
      code: 'RETURN-CAP', name: 'Return cap', salePrice: const Value(100),
      costPrice: const Value(60), currentStock: const Value(1000)));
  await db.adjustStock(productId: product, warehouseId: warehouse,
      quantity: 1000, type: 'purchase', unitCost: 60);
  return _Env(db, user, branch, warehouse, product);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('أ: خصم سطر 100 (الإجمالي 900): الكامل يُقبل 200 بإجمالي 900', () async {
    final e = await _env();
    final inv = await e.sale(subtotal: 1000, discount: 0, tax: 0, total: 900,
        lineTotal: 900, lineDiscount: 100);
    final (status, body) = await e.ret(inv, 10);
    expect(status, 200, reason: '$body');
    expect((await e.returns()).single.total, 900.000);
  });

  test('ب: جزئي 4 ثم الباقي 6: المجموع 900.000 بالضبط', () async {
    final e = await _env();
    final inv = await e.sale(subtotal: 1000, discount: 0, tax: 0, total: 900,
        lineTotal: 900, lineDiscount: 100);
    expect((await e.ret(inv, 4)).$1, 200);
    expect((await e.ret(inv, 6)).$1, 200);
    final rows = await e.returns();
    expect(rows.map((r) => r.total), [360.0, 540.0]);
    expect(await e.returnsTotal(), 900.000);
  });

  group('ج: خصم رأس مبلغاً 100', () {
    Future<(_Env, int)> make() async {
      final e = await _env();
      return (e, await e.sale(subtotal: 1000, discount: 100, tax: 0,
          total: 900, lineTotal: 1000));
    }

    test('الكامل = 900', () async {
      final (e, inv) = await make();
      final (status, body) = await e.ret(inv, 10);
      expect(status, 200, reason: '$body');
      final r = (await e.returns()).single;
      expect(r.total, 900.000);
      expect(r.paid, 900.000);
      expect(r.discount, 100.000);
    });

    test('النصف = 450', () async {
      final (e, inv) = await make();
      expect((await e.ret(inv, 5)).$1, 200);
      expect((await e.returns()).single.total, 450.000);
    });

    test('جزئي ثم الباقي = 900', () async {
      final (e, inv) = await make();
      expect((await e.ret(inv, 3)).$1, 200);
      expect((await e.ret(inv, 7)).$1, 200);
      expect(await e.returnsTotal(), 900.000);
    });
  });

  test('د: ضريبة غير شاملة (1140): الكامل يطابق إجمالي الأصل', () async {
    final e = await _env();
    final inv = await e.sale(subtotal: 1000, discount: 0, tax: 140, total: 1140,
        lineTotal: 1140, lineTax: 140);
    final (status, body) = await e.ret(inv, 10);
    expect(status, 200, reason: '$body');
    expect((await e.returns()).single.total, 1140.000);
  });

  test('د: ضريبة شاملة (الإجمالي 1000): الكامل يطابق إجمالي الأصل', () async {
    final e = await _env();
    final inv = await e.sale(subtotal: 1000, discount: 0, tax: 122.807,
        total: 1000, lineTotal: 1000, lineTax: 122.807);
    final (status, body) = await e.ret(inv, 10);
    expect(status, 200, reason: '$body');
    expect((await e.returns()).single.total, 1000.000);
  });

  test('هـ: خصم رأس نسبة 10%: الكامل 900 والجزئي ثم الباقي 900', () async {
    final e = await _env();
    // 10% من 1000 = 100، يُحفظ مبلغاً في رأس الفاتورة.
    final inv = await e.sale(subtotal: 1000, discount: 1000 * 0.10, tax: 0,
        total: 1000 - 1000 * 0.10, lineTotal: 1000);
    expect((await e.ret(inv, 2.5)).$1, 200);
    expect((await e.ret(inv, 7.5)).$1, 200);
    expect(await e.returnsTotal(), 900.000);
  });

  test('و: تجاوز حقيقي: كامل ثم مرتجع آخر لنفس الأصل يُرفض 403', () async {
    final e = await _env();
    final inv = await e.sale(subtotal: 1000, discount: 100, tax: 0, total: 900,
        lineTotal: 1000);
    expect((await e.ret(inv, 10)).$1, 200);
    final (status, body) = await e.ret(inv, 1);
    expect(status, 403, reason: '$body');
    expect(jsonEncode(body), contains('returnValueOverRemaining'));
    expect((await e.returns()).length, 1);
  });

  test('ز/ح: مرتجع آجل: القيد 900 لا 1000، رصيد العميل يتناقص 900، المخزون يعود',
      () async {
    final e = await _env();
    final customer = await e.db.insertParty(PartiesCompanion.insert(
        name: 'Return cap customer'));
    Future<double> balanceOf() async => (await (e.db.select(e.db.parties)
          ..where((p) => p.id.equals(customer))).getSingle()).balance;
    final inv = await e.sale(subtotal: 1000, discount: 100, tax: 0, total: 900,
        lineTotal: 1000, method: 'credit', customerId: customer, paid: 0);
    final stockBefore = await e.stock();
    final balanceBefore = await balanceOf();
    final (status, body) = await e.ret(inv, 10, method: 'credit');
    expect(status, 200, reason: '$body');
    expect((await e.returns()).single.total, 900.000);
    expect((await e.returns()).single.paid, 0);
    expect(await e.stock() - stockBefore, 10);
    expect(balanceBefore - await balanceOf(), 900.000);
    final entries = await (e.db.select(e.db.journalEntries)
          ..where((j) =>
              j.referenceType.equals('sales_return')))
        .get();
    expect(entries.length, 1);
    final lines = await (e.db.select(e.db.journalEntryLines)
          ..where((l) => l.entryId.equals(entries.single.id)))
        .get();
    final debit = lines.fold<double>(0, (s, l) => s + l.debit);
    final credit = lines.fold<double>(0, (s, l) => s + l.credit);
    expect(debit, closeTo(credit, 0.0005));
    // أكبر دائنٍ = تسوية الذمم المدينة بالمبلغ الصحيح.
    expect(lines.map((l) => l.credit).reduce((a, b) => a > b ? a : b), 900.000);
  });

  test('ح: مرتجع نقدي: قيد الترحيل 900 (لا 1000) وحركة الخزنة إن وُجدت', () async {
    final e = await _env();
    final inv = await e.sale(subtotal: 1000, discount: 100, tax: 0, total: 900,
        lineTotal: 1000);
    final stockBefore = await e.stock();
    expect((await e.ret(inv, 10)).$1, 200);
    expect(await e.stock() - stockBefore, 10);
    final entries = await (e.db.select(e.db.journalEntries)
          ..where((j) =>
              j.referenceType.equals('sales_return')))
        .get();
    expect(entries.length, 1);
    final lines = await (e.db.select(e.db.journalEntryLines)
          ..where((l) => l.entryId.equals(entries.single.id)))
        .get();
    final cashCredit = lines
        .where((l) => l.credit > 0 && l.description == 'رد نقدي')
        .fold<double>(0, (s, l) => s + l.credit);
    expect(cashCredit, 900.000);
    final safeTx = await (e.db.select(e.db.safeTransactions)
          ..where((t) => t.transactionType.equals('payment')))
        .get();
    expect(safeTx.map((t) => t.amount.abs()), contains(900.000));
    expect(safeTx.map((t) => t.amount.abs()), isNot(contains(1000.000)));
  });
}
