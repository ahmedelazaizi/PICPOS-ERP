// S-TAX-2 · ت-2 — the host judges the tax of a RETURN line (direct return,
// return without an invoice, orphan return, both legs of an exchange) against
// the ORIGINAL invoice line, instead of trusting the client's rate / amount.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';

void main() {
  late AppDatabase db;
  late ApiSalesHandler handler;
  late int roleId;
  late int cashierId;
  late int pA; // own rate 0 → effective 14 (company default)
  late int pB; // own rate 5
  late int warehouseId;
  late int originalId;
  var seq = 0;

  Future<void> grant(String code, {String? mode}) async {
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(code)))
        .getSingle();
    await db.into(db.rolePermissions).insert(RolePermissionsCompanion.insert(
        roleId: roleId,
        permissionId: perm.id,
        grantMode: mode == null ? const Value.absent() : Value(mode)));
  }

  Future<int> product(String code, double rate) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: code,
      name: code,
      salePrice: const Value(100.0),
      costPrice: const Value(60.0),
      taxRate: Value(rate),
      currentStock: const Value(1000),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
        productId: id,
        warehouseId: warehouseId,
        quantity: 1000,
        type: 'purchase',
        unitCost: 60);
    return id;
  }

  setUp(() async {
    seq = 0;
    db = AppDatabase.forTesting();
    AuditLog.configure(ActivityLogger(db));
    await db.setSetting('pos_default_tax_rate', '0.14');
    roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'كاشير', isSystemRole: const Value(false)));
    cashierId = await db.createUser(
        username: 'tax2_cashier',
        password: 'pw123456',
        displayName: 'Tax2',
        roleId: roleId);
    await grant(PermissionCodes.salesCreate);
    await grant(PermissionCodes.salesReturnCreate);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    pA = await product('T2-A', 0);
    pB = await product('T2-B', 5);
    // Original: A 10×100 @14% (tax 140), B 4×50 @5% (tax 10).
    originalId = await db.createSalesInvoice(
      invoiceNumber: 'T2-ORIG',
      warehouseId: warehouseId,
      userId: 1,
      subtotal: 1200,
      discount: 0,
      tax: 150,
      total: 1350,
      paid: 1350,
      paymentMethod: 'cash',
      globalId: 't2-orig-gid',
      items: [
        SalesInvoiceItemsCompanion(
          productId: Value(pA),
          quantity: const Value(10),
          unitPrice: const Value(100),
          discount: const Value(0),
          taxRate: const Value(14),
          taxAmount: const Value(140),
          total: const Value(1140),
          costPrice: const Value(60),
        ),
        SalesInvoiceItemsCompanion(
          productId: Value(pB),
          quantity: const Value(4),
          unitPrice: const Value(50),
          discount: const Value(0),
          taxRate: const Value(5),
          taxAmount: const Value(10),
          total: const Value(210),
          costPrice: const Value(30),
        ),
      ],
    );
    handler = ApiSalesHandler(db, {});
  });

  tearDown(() async => db.close());

  Request req(String path, Map<String, dynamic> body) => Request(
        'POST',
        Uri.parse('http://localhost/api/sales/$path'),
        body: jsonEncode(body),
        headers: {'Content-Type': 'application/json'},
        context: {ApiUserCtx.userIdKey: cashierId},
      );

  Map<String, dynamic> line(int pid, double qty, double price, double rate,
          double tax) =>
      {
        'productId': pid,
        'quantity': qty,
        'unitPrice': price,
        'discount': 0,
        'taxRate': rate,
        'taxAmount': tax,
        'total': qty * price + tax,
        'costPrice': 60.0,
      };

  Future<(int, Map<String, dynamic>)> postReturn(
    List<Map<String, dynamic>> items, {
    Object? original = 'orig',
  }) async {
    final n = ++seq;
    final sum = items.fold<double>(0, (s, i) => s + (i['total'] as double));
    final r = await handler.postSalesReturn(req('return', {
      'globalId': 't2-ret-$n',
      'invoiceNumber': 'T2-R$n',
      if (original == 'orig') 'originalInvoiceId': originalId,
      if (original != 'orig' && original != null) 'originalInvoiceId': original,
      'subtotal': sum,
      'discount': 0,
      'tax': 0,
      'total': sum,
      'paid': 0,
      'paymentMethod': 'cash',
      'warehouseId': warehouseId,
      'userId': cashierId,
      'items': items,
    }));
    final raw = await r.readAsString();
    Map<String, dynamic> j = {};
    try {
      j = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {}
    return (r.statusCode, j);
  }

  Future<int> returnCount() async => (await (db.select(db.salesInvoices)
            ..where((s) => s.saleType.equals('return')))
          .get())
      .length;

  group('direct return against an invoice', () {
    test('the original rate and proportional tax → accepted', () async {
      final (s, b) = await postReturn([line(pA, 2, 100, 14, 28)]);
      expect(s, 200, reason: '$b');
      expect(await returnCount(), 1);
    });

    test('a rate that differs from the original line → 403 with expectedRates',
        () async {
      final (s, b) = await postReturn([line(pA, 2, 100, 0, 0)]);
      expect(s, 403, reason: '$b');
      expect(b['code'], 'tax_override_not_allowed');
      final l = (b['lines'] as List).single as Map<String, dynamic>;
      expect(l['productId'], pA);
      expect(l['sentRate'], 0);
      expect((l['expectedRates'] as List).single, closeTo(14, 0.001));
      expect(l['reason'], 'zero_rate_on_taxable_item');
      expect(await returnCount(), 0);
    });

    test('a higher rate than the original is refused too', () async {
      final (s, b) = await postReturn([line(pB, 1, 50, 14, 7)]);
      expect(s, 403, reason: '$b');
      expect((b['lines'] as List).single['expectedRates'], [5]);
    });

    test('the right rate but a tax amount that is not proportional → 403',
        () async {
      final (s, b) = await postReturn([line(pA, 2, 100, 14, 0)]);
      expect(s, 403, reason: '$b');
      expect(b['code'], 'tax_override_not_allowed');
      final l = (b['lines'] as List).single as Map<String, dynamic>;
      expect(l['reason'], 'amount_differs_from_original');
      expect(l['expectedTaxAmount'], closeTo(28, 0.001));
      expect(await returnCount(), 0);
    });

    test('a partial quantity must carry the proportional tax', () async {
      final (s1, _) = await postReturn([line(pA, 1, 100, 14, 28)]);
      expect(s1, 403);
      final (s2, b2) = await postReturn([line(pA, 1, 100, 14, 14)]);
      expect(s2, 200, reason: '$b2');
    });

    test('unconditional pos_tax_toggle clears it; a conditional one asks for '
        'approval', () async {
      await grant(PermissionCodes.posTaxToggle,
          mode: PermissionCodes.grantConditional);
      final (s, b) = await postReturn([line(pA, 2, 100, 0, 0)]);
      expect(s, 403);
      expect(b['code'], 'approval_required');
    });

    test('the refusal is audited with the line reasons', () async {
      await postReturn([line(pA, 2, 100, 0, 0)]);
      final logs = await (db.select(db.activityLogs)
            ..where((l) => l.action.equals('sale_tax_override_rejected')))
          .get();
      expect(logs, hasLength(1));
      expect(logs.single.newValue ?? '', contains('zero_rate_on_taxable_item'));
    });
  });

  group('two lines of one product on the invoice', () {
    late int multiId;
    setUp(() async {
      multiId = await db.createSalesInvoice(
        invoiceNumber: 'T2-MULTI',
        warehouseId: warehouseId,
        userId: 1,
        subtotal: 300,
        discount: 0,
        tax: 14,
        total: 314,
        paid: 314,
        paymentMethod: 'cash',
        globalId: 't2-multi-gid',
        items: [
          SalesInvoiceItemsCompanion(
            productId: Value(pA),
            quantity: const Value(1),
            unitPrice: const Value(100),
            taxRate: const Value(14),
            taxAmount: const Value(14),
            total: const Value(114),
            costPrice: const Value(60),
          ),
          SalesInvoiceItemsCompanion(
            productId: Value(pA),
            quantity: const Value(2),
            unitPrice: const Value(80),
            taxRate: const Value(0),
            taxAmount: const Value(0),
            total: const Value(160),
            costPrice: const Value(60),
          ),
        ],
      );
    });

    test('different prices tell the lines apart', () async {
      final (s, b) = await postReturn(
          [line(pA, 1, 80, 0, 0)], original: multiId);
      expect(s, 200, reason: '$b');
      final (s2, b2) = await postReturn(
          [line(pA, 1, 100, 0, 0)], original: multiId);
      expect(s2, 403, reason: '$b2');
      expect(((b2['lines'] as List).single['expectedRates'] as List).single,
          closeTo(14, 0.001));
    });

    test('same price and two rates is ambiguous → refused with every rate',
        () async {
      final amb = await db.createSalesInvoice(
        invoiceNumber: 'T2-AMB',
        warehouseId: warehouseId,
        userId: 1,
        subtotal: 200,
        discount: 0,
        tax: 14,
        total: 214,
        paid: 214,
        paymentMethod: 'cash',
        globalId: 't2-amb-gid',
        items: [
          for (final r in [14.0, 0.0])
            SalesInvoiceItemsCompanion(
              productId: Value(pA),
              quantity: const Value(1),
              unitPrice: const Value(100),
              taxRate: Value(r),
              taxAmount: Value(r == 0 ? 0 : 14),
              total: Value(r == 0 ? 100 : 114),
              costPrice: const Value(60),
            ),
        ],
      );
      final (s, b) =
          await postReturn([line(pA, 1, 100, 14, 14)], original: amb);
      expect(s, 403, reason: '$b');
      final l = (b['lines'] as List).single as Map<String, dynamic>;
      expect(l['reason'], 'ambiguous_original_line_rate');
      expect((l['expectedRates'] as List).toSet(), {14, 0});
    });
  });

  group('return with no invoice / an invoice the host does not hold', () {
    // The no-invoice price rule needs this grant; the tax rule is the subject.
    setUp(() => grant(PermissionCodes.posReturnPriceEdit));

    test('the effective rate of the item is accepted', () async {
      final (s, b) = await postReturn(
          [line(pA, 1, 100, 14, 14), line(pB, 1, 50, 5, 2.5)],
          original: null);
      expect(s, 200, reason: '$b');
    });

    test('a different rate is refused (0 on a taxable item)', () async {
      final (s, b) = await postReturn([line(pA, 1, 100, 0, 0)], original: null);
      expect(s, 403, reason: '$b');
      expect(b['code'], 'tax_override_not_allowed');
      expect(((b['lines'] as List).single['expectedRates'] as List).single,
          closeTo(14, 0.001));
      expect(await returnCount(), 0);
    });

    test('an unknown invoice id does not dodge the guard', () async {
      final (s, b) =
          await postReturn([line(pA, 1, 100, 0, 0)], original: 987654);
      expect(s, 403, reason: '$b');
      expect(b['code'], 'tax_override_not_allowed');
    });
  });

  group('exchange', () {
    Future<(int, Map<String, dynamic>)> postExchange({
      required Map<String, dynamic> returnLine,
      required Map<String, dynamic> saleLine,
    }) async {
      final n = ++seq;
      final r = await handler.postSalesExchange(req('exchange', {
        'exchangeKey': 't2-ex-$n',
        'originalInvoiceId': originalId,
        'isFullReturn': false,
        'returnLegs': [
          {
            'globalId': 't2-exr-$n',
            'invoiceNumber': 'T2-XR$n',
            'warehouseId': warehouseId,
            'userId': cashierId,
            'subtotal': returnLine['quantity'] * returnLine['unitPrice'],
            'total': returnLine['total'],
            'paid': 0,
            'items': [returnLine],
          }
        ],
        'sale': {
          'globalId': 't2-exs-$n',
          'invoiceNumber': 'T2-XS$n',
          'warehouseId': warehouseId,
          'userId': cashierId,
          'subtotal': saleLine['quantity'] * saleLine['unitPrice'],
          'discount': 0,
          'total': saleLine['total'],
          'paid': saleLine['total'],
          'paymentMethod': 'cash',
          'items': [saleLine],
        },
      }));
      final raw = await r.readAsString();
      Map<String, dynamic> j = {};
      try {
        j = jsonDecode(raw) as Map<String, dynamic>;
      } catch (_) {}
      return (r.statusCode, j);
    }

    test('both legs on their own rates → accepted', () async {
      final (s, b) = await postExchange(
        returnLine: line(pA, 1, 100, 14, 14),
        saleLine: line(pB, 1, 100, 5, 5),
      );
      expect(s, 200, reason: '$b');
    });

    test('the RETURN leg with a rate that differs from the original → 403',
        () async {
      final (s, b) = await postExchange(
        returnLine: line(pA, 1, 100, 0, 0),
        saleLine: line(pB, 1, 100, 5, 5),
      );
      expect(s, 403, reason: '$b');
      expect(b['code'], 'tax_override_not_allowed');
      expect(((b['lines'] as List).single['expectedRates'] as List).single,
          closeTo(14, 0.001));
      expect(await returnCount(), 0);
    });

    test('the SALE leg keeps its own guard', () async {
      final (s, b) = await postExchange(
        returnLine: line(pA, 1, 100, 14, 14),
        saleLine: line(pB, 1, 100, 0, 0),
      );
      expect(s, 403, reason: '$b');
      expect(b['code'], 'tax_override_not_allowed');
    });
  });
}
