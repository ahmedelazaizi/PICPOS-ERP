// RET-ROUND-1: مرتجعٌ جزئيٌّ من سطرٍ سعره شاملٌ الضريبة كان يُرفض بقيدٍ غير
// متوازنٍ بوحدةٍ صغرى واحدة — الضريبةُ 0.6895 والصافي 4.3105 كانا يُقرَّبان كلٌّ
// على حدة (0.690 و4.311) فيزيد المدين عن دائن الصندوق. الاختبارُ يمرّ بمسار
// الهاتف نفسه `POST /api/sales/return` (حمولةٌ بضريبةٍ خامٍّ كما أرسلها الهاتف)،
// وبمسار `POST /api/m1/pos/returns` للمجموع التراكمي لمرتجعاتٍ متتالية.
import 'dart:convert';

import 'package:drift/drift.dart' show BooleanExpressionOperators, OrderingTerm, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:shelf/shelf.dart';

double r3(double v) => double.parse(v.toStringAsFixed(3));
int minor(double v) => FinancialUtils.toMinorUnits(v);

class _Env {
  _Env(this.db, this.user, this.branch, this.warehouse, this.product);
  final AppDatabase db;
  final int user, branch, warehouse, product;
  int _seq = 0;

  /// فاتورةُ بيعٍ نقديٍّ بسطرٍ واحد، السعرُ شاملٌ الضريبة.
  Future<int> sale({
    required int qty,
    required double price,
    required double rate,
    double lineDiscount = 0,
    double cost = 4.0,
  }) {
    final lineTotal = r3(qty * price - lineDiscount);
    final lineTax = rate == 0 ? 0.0 : r3(lineTotal * rate / (100 + rate));
    final n = ++_seq;
    return db.createSalesInvoice(
      invoiceNumber: 'RR1-S-$n',
      warehouseId: warehouse,
      branchId: branch,
      userId: user,
      subtotal: r3(lineTotal - lineTax + lineDiscount),
      discount: lineDiscount,
      tax: lineTax,
      total: lineTotal,
      paid: lineTotal,
      paymentMethod: 'cash',
      globalId: 'rr1-orig-$n',
      items: [
        SalesInvoiceItemsCompanion(
          productId: Value(product),
          quantity: Value(qty.toDouble()),
          unitPrice: Value(price),
          discount: Value(lineDiscount),
          total: Value(lineTotal),
          costPrice: Value(cost),
          taxRate: Value(rate),
          taxAmount: Value(lineTax),
        ),
      ],
    );
  }

  /// مسار الهاتف: `POST /api/sales/return` بالحمولة التي كان يبنيها
  /// `processSalesReturn` (ضريبةُ الوحدة = ضريبةُ السطر × qty/quantity بلا تقريب).
  Future<Response> phoneReturn(int invoiceId, double qty) async {
    final inv = (await db.getSalesInvoiceById(invoiceId))!;
    final line = (await db.getSalesInvoiceItems(invoiceId)).single;
    final share = qty / line.quantity;
    final total = r3(line.total * share);
    final tax = line.taxAmount * share; // خام كما أرسله الهاتف
    return ApiSalesHandler(db, {}).postSalesReturn(Request(
      'POST',
      Uri.parse('http://localhost:8080/api/sales/return'),
      body: jsonEncode({
        'globalId': 'rr1-ret-${++_seq}',
        'originalInvoiceId': invoiceId,
        'originalInvoiceGlobalId': inv.globalId,
        'warehouseId': warehouse,
        'userId': user,
        'subtotal': qty * line.unitPrice,
        'discount': 0.0,
        'tax': tax,
        'total': total,
        'paid': total,
        'paymentMethod': 'cash',
        'isFullReturn': false,
        'items': [
          {
            'productId': product,
            'quantity': qty,
            'unitPrice': line.unitPrice,
            'discount': line.discount * share,
            'total': total,
            'costPrice': line.costPrice,
            'quantityInBase': 1.0,
            'taxRate': line.taxRate,
            'taxAmount': tax,
          },
        ],
      }),
      context: {ApiUserCtx.userIdKey: user},
    ));
  }

  /// مسار الكاشير `POST /api/m1/pos/returns` — الخادمُ يحسب الضريبة والإجمالي.
  Future<(int, String)> m1Return(int invoiceId, double qty) async {
    final line = (await db.getSalesInvoiceItems(invoiceId)).single;
    final response = await ApiHandler(db).buildRouter().call(Request(
      'POST',
      Uri.parse('http://localhost/api/m1/pos/returns'),
      headers: {'Content-Type': 'application/json'},
      context: {
        ApiUserCtx.userIdKey: user,
        'lanDeviceKind': 'pos',
        'lanDeviceBranchId': branch,
      },
      body: jsonEncode({
        'globalId': 'rr1-m1-${++_seq}',
        'originalInvoiceId': invoiceId,
        'reason': 'return',
        'paymentMethod': 'cash',
        'items': [
          {'id': line.id, 'quantity': qty},
        ],
      }),
    ));
    return (response.statusCode, await response.readAsString());
  }

  Future<List<SalesInvoiceData>> returnsOf(int invoiceId) async {
    final all = await (db.select(db.salesInvoices)
          ..where((s) => s.saleType.equals('return'))
          ..orderBy([(s) => OrderingTerm.asc(s.id)]))
        .get();
    return [
      for (final r in all)
        if ((r.notes ?? '').contains('#$invoiceId')) r,
    ];
  }

  /// قيودُ المرتجع المرحَّلة (مفتاحُها مستندُ المرتجع في مسار الخادم) مع سطورها.
  Future<List<List<JournalEntryLine>>> returnEntries(int invoiceId) async {
    final ids = [for (final r in await returnsOf(invoiceId)) r.id];
    final entries = await (db.select(db.journalEntries)
          ..where((j) =>
              j.referenceType.equals('sales_return') &
              j.referenceId.isIn(ids))
          ..orderBy([(j) => OrderingTerm.asc(j.id)]))
        .get();
    return [
      for (final e in entries)
        await (db.select(db.journalEntryLines)
              ..where((l) => l.entryId.equals(e.id)))
            .get(),
    ];
  }
}

Future<_Env> _env() async {
  final db = AppDatabase.forTesting();
  addTearDown(db.close);
  AuditLog.configure(ActivityLogger(db));
  await db.syncDefaultAccounts();
  final role = await db.into(db.roles).insert(
      RolesCompanion.insert(name: 'rr1', isSystemRole: const Value(false)));
  final user = await db.createUser(
      username: 'rr1_user',
      password: 'pw123456',
      displayName: 'RR1',
      roleId: role);
  for (final code in [
    PermissionCodes.posAccess,
    PermissionCodes.salesReturnCreate,
  ]) {
    final p = await (db.select(db.permissions)..where((x) => x.code.equals(code)))
        .getSingle();
    await db.into(db.rolePermissions).insert(
        RolePermissionsCompanion.insert(roleId: role, permissionId: p.id));
  }
  final branch = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'RR1 branch'));
  final warehouse = await db.into(db.warehouses).insert(
      WarehousesCompanion.insert(name: 'RR1 wh', branchId: Value(branch)));
  final product = await db.insertProduct(ProductsCompanion.insert(
      code: 'RR1',
      name: 'RR1 product',
      salePrice: const Value(5),
      costPrice: const Value(4),
      currentStock: const Value(100000)));
  await db.adjustStock(
      productId: product,
      warehouseId: warehouse,
      quantity: 100000,
      type: 'purchase',
      unitCost: 4);
  return _Env(db, user, branch, warehouse, product);
}

int _debit(List<JournalEntryLine> ls) =>
    ls.fold(0, (s, l) => s + minor(l.debit));
int _credit(List<JournalEntryLine> ls) =>
    ls.fold(0, (s, l) => s + minor(l.credit));

/// دائنُ الصندوق (الرد النقدي) في قيدٍ واحد.
double _cashCredit(List<JournalEntryLine> ls) => ls
    .where((l) => l.description == 'رد نقدي')
    .fold(0.0, (s, l) => s + l.credit);

double _taxDebit(List<JournalEntryLine> ls) => ls
    .where((l) => l.description == 'عكس ضريبة مرتجع')
    .fold(0.0, (s, l) => s + l.debit);

double _netDebit(List<JournalEntryLine> ls) => ls
    .where((l) => (l.description ?? '').startsWith('مردودات مبيعات'))
    .fold(0.0, (s, l) => s + l.debit);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('تكاثر RET-ROUND-1: 5.000 شامل 16% كمية 2، مرتجع 1 نقداً — قيدٌ متوازن',
      () async {
    final e = await _env();
    final inv = await e.sale(qty: 2, price: 5.0, rate: 16);
    final line = (await e.db.getSalesInvoiceItems(inv)).single;
    expect(line.taxAmount, 1.379);

    final res = await e.phoneReturn(inv, 1);
    expect(res.statusCode, 200, reason: await res.readAsString());

    final entries = await e.returnEntries(inv);
    expect(entries, hasLength(1));
    final ls = entries.single;
    expect(_debit(ls), _credit(ls));
    expect(_cashCredit(ls), 5.000);
    // الصافي + الضريبة = المبلغ بالضبط، والضريبة مقرَّبة مرةً واحدة.
    expect(minor(_netDebit(ls)) + minor(_taxDebit(ls)), minor(5.0));
    expect(_taxDebit(ls), 0.69);
    expect(_netDebit(ls), 4.31);
  });

  group('مصفوفة الحدّ: كمية × سعر × ضريبة (مسار الهاتف)', () {
    for (final price in [5.0, 3.333, 0.001]) {
      for (final rate in [16.0, 14.0, 0.0, 5.0]) {
        test('سعر $price ضريبة $rate%', () async {
          final e = await _env();
          for (final k in [1, 2, 3]) {
            final inv = await e.sale(qty: 3, price: price, rate: rate);
            final line = (await e.db.getSalesInvoiceItems(inv)).single;
            final res = await e.phoneReturn(inv, k.toDouble());
            final body = await res.readAsString();
            expect(res.statusCode, 200, reason: 'k=$k $body');
            final ls = (await e.returnEntries(inv)).single;
            expect(_debit(ls), _credit(ls), reason: 'k=$k');
            final refund = r3(line.total * k / 3);
            expect(_cashCredit(ls), refund, reason: 'k=$k');
            expect(minor(_netDebit(ls)) + minor(_taxDebit(ls)), minor(refund),
                reason: 'k=$k');
            // لا يتجاوز مبلغُ الاسترداد قيمةَ ما رُدّ.
            expect(minor(refund) <= minor(line.total), isTrue);
          }
        });
      }
    }
  });

  test('مرتجع على فاتورة فيها خصم سطر (مسار الهاتف)', () async {
    final e = await _env();
    for (final k in [1, 2, 3]) {
      final i2 = await e.sale(qty: 3, price: 5.0, rate: 16, lineDiscount: 0.5);
      final res = await e.phoneReturn(i2, k.toDouble());
      expect(res.statusCode, 200, reason: 'k=$k ${await res.readAsString()}');
      final ls = (await e.returnEntries(i2)).single;
      expect(_debit(ls), _credit(ls));
    }
  });

  group('مرتجعاتٌ متتالية (مسار الكاشير m1): المجموع لا يتجاوز الفاتورة', () {
    final sequences = <List<double>>[
      [1],
      [2],
      [3],
      [1, 1],
      [1, 2],
      [2, 1],
      [1, 1, 1],
    ];
    for (final price in [5.0, 3.333, 0.001]) {
      for (final rate in [16.0, 14.0, 0.0, 5.0]) {
        test('سعر $price ضريبة $rate%', () async {
          final e = await _env();
          for (final seq in sequences) {
            final inv = await e.sale(qty: 3, price: price, rate: rate);
            final invoice = (await e.db.getSalesInvoiceById(inv))!;
            final line = (await e.db.getSalesInvoiceItems(inv)).single;
            for (final q in seq) {
              final (status, body) = await e.m1Return(inv, q);
              expect(status, 200, reason: '$seq q=$q $body');
            }
            final rets = await e.returnsOf(inv);
            expect(rets, hasLength(seq.length), reason: '$seq');
            final sumTotal = rets.fold<int>(0, (s, r) => s + minor(r.total));
            final sumTax = rets.fold<int>(0, (s, r) => s + minor(r.tax));
            final sumNet = sumTotal - sumTax;
            expect(sumTotal <= minor(invoice.total), isTrue, reason: '$seq');
            expect(sumTax <= minor(line.taxAmount), isTrue,
                reason: '$seq tax $sumTax > ${line.taxAmount}');
            expect(sumNet <= minor(invoice.total) - minor(line.taxAmount),
                isTrue,
                reason: '$seq net $sumNet');
            final full = seq.fold<double>(0, (s, q) => s + q) == 3;
            if (full) {
              expect(sumTax, minor(line.taxAmount),
                  reason: '$seq: الأخير يأخذ ما تبقّى من الضريبة');
              expect(sumNet, minor(invoice.total) - minor(line.taxAmount),
                  reason: '$seq: صافي مجموع المرتجعات = صافي السطر');
              expect(sumTotal, minor(invoice.total), reason: '$seq');
            }
            for (final ls in await e.returnEntries(inv)) {
              expect(_debit(ls), _credit(ls), reason: '$seq');
            }
          }
        });
      }
    }
  });
}
