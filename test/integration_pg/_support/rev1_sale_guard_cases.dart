// مراجعة int45 (2026-12-29): أ1 وأ2 وأ3 وأ11 بأرقامها، على SQLite
// (`test/integration/rev1_sale_guard_test.dart`) وPostgreSQL
// (`test/integration_pg/rev1_sale_guard_pg_test.dart`).
//
// طلباتٌ مصنوعة بجلسة كاشيرٍ صحيحة بلا صلاحية تعديل السعر. صنفٌ بـ5.000 تكلفته
// 3.000، وصنفٌ بـ0.100، ومشروبٌ بـ0.507. بلا ضريبة.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:shelf/shelf.dart';

typedef _Reply = (int status, Map<String, dynamic> body);

void defineRev1SaleGuardCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late ApiSalesHandler api;
  late int cashier, colleague, manager, customer;
  late int branchA, branchB, storeA, storeB;
  late int dish, gum, drink, plate;

  setUpAll(() async {
    db = await open();
    await db.setSetting('pos_default_tax_rate', '0');
    await db.setSetting('credit_limit_policy', 'block');
    AuditLog.configure(ActivityLogger(db));
    api = ApiSalesHandler(db, {});

    Future<(int, int)> branch(String name) async {
      final id = await db.into(db.branches).insert(
          BranchesCompanion.insert(name: name, code: Value('R1$name')));
      return (
        id,
        await db.into(db.warehouses).insert(
            WarehousesCompanion.insert(name: 'مخزن $name', branchId: Value(id)))
      );
    }

    (branchA, storeA) = await branch('A');
    (branchB, storeB) = await branch('B');

    final permissions = {
      for (final p in await db.select(db.permissions).get()) p.code: p.id,
    };
    Future<int> user(String name, List<String> extra, List<int> branches) async {
      final role = await db
          .into(db.roles)
          .insert(RolesCompanion.insert(name: 'دور $name'));
      for (final code in [
        PermissionCodes.salesCreate,
        PermissionCodes.salesReturnCreate,
        PermissionCodes.posPaymentCredit,
        ...extra,
      ]) {
        await db.addPermissionToRole(role, permissions[code]!);
      }
      final id = await db.createUser(
          username: name,
          password: 'only-$name-password',
          displayName: name,
          roleId: role);
      for (final b in branches) {
        await db.into(db.userBranchAccess).insert(
            UserBranchAccessCompanion.insert(userId: id, branchId: b));
      }
      return id;
    }

    cashier = await user('rev1_cashier', const [], [branchA]);
    colleague = await user('rev1_colleague', const [], [branchA]);
    manager = await user('rev1_manager',
        const [PermissionCodes.overrideCreditLimit], [branchA, branchB]);
    customer = await db.insertParty(PartiesCompanion.insert(
        name: 'عميل بحدّ 10',
        isCustomer: const Value(true),
        creditLimit: const Value(10)));

    Future<int> product(String code, double price, double cost) async {
      final id = await db.insertProduct(ProductsCompanion.insert(
          code: 'R1-$code',
          name: code,
          salePrice: Value(price),
          costPrice: Value(cost),
          trackInventory: const Value(true)));
      for (final store in [storeA, storeB]) {
        await db.adjustStock(
            productId: id,
            warehouseId: store,
            quantity: 1000,
            type: 'purchase',
            unitCost: cost);
      }
      return id;
    }

    dish = await product('DISH', 5, 3);
    gum = await product('GUM', 0.1, 0.05);
    drink = await product('DRINK', 0.507, 0.2);
    plate = await product('PLATE', 20, 12);
  });
  tearDownAll(() => close());

  Map<String, dynamic> line(int product, Object? price, double total,
          [Map<String, Object?> more = const {}]) =>
      {
        'productId': product,
        'quantity': 1,
        'unitPrice': price,
        'discount': 0,
        'taxRate': 0,
        'taxAmount': 0,
        'total': total,
        ...more,
      };

  Map<String, dynamic> document(List<Map<String, dynamic>> items, double total,
          [Map<String, Object?> more = const {}]) =>
      {
        'globalId': UuidV7.generate(),
        'warehouseId': storeA,
        'userId': cashier,
        'subtotal': total,
        'discount': 0,
        'tax': 0,
        'total': total,
        'paid': total,
        'paymentMethod': 'cash',
        'items': items,
        ...more,
      };

  Future<_Reply> send(
    Future<Response> Function(Request) route,
    Map<String, dynamic> body, {
    int? as,
    int? device,
    Map<String, String> headers = const {},
  }) async {
    final r = await route(Request('POST', Uri.parse('http://localhost/api/x'),
        body: jsonEncode(body),
        headers: {'content-type': 'application/json', ...headers},
        context: {
          ApiUserCtx.userIdKey: as ?? cashier,
          'lanDeviceBranchId': ?device,
        }));
    final text = await r.readAsString();
    return (r.statusCode, Map<String, dynamic>.from(jsonDecode(text) as Map));
  }

  Future<int> invoices() async =>
      (await db.select(db.salesInvoices).get()).length;

  Future<double> stock(int product) async =>
      (await db.getProductById(product))!.currentStock;

  Map<String, dynamic> exchange(Map<String, dynamic> sale, int original) => {
        'exchangeKey': UuidV7.generate(),
        'originalInvoiceId': original,
        'isFullReturn': false,
        'returnLegs': [
          document([line(gum, 0.1, 0.1)], 0.1),
        ],
        'sale': sale,
      };

  Future<int> sold(List<Map<String, dynamic>> items, double total) async {
    final (status, body) = await send(api.postSale, document(items, total));
    expect(status, 200, reason: '$body');
    return body['serverId'] as int;
  }

  // ── أ1 ─────────────────────────────────────────────────────────────────────
  group('أ1: قيمةٌ غير منتهية أو سالبة ⇒ 422 ولا أثر', () {
    for (final bad in ['Infinity', 'NaN', '-Infinity', '1e999', '-5', 'خمسة']) {
      test('سعر "$bad" مع صنف 0.100', () async {
        final count = await invoices();
        final shelf = await stock(dish);
        final (status, body) = await send(api.postSale,
            document([line(dish, bad, 0), line(gum, 0.1, 0.1)], 0.1));
        expect((status, body['code']), (422, 'invalid_sale_value'),
            reason: '$body');
        expect(body['fields'], ['items[0].unitPrice']);
        expect(await invoices(), count);
        expect(await stock(dish), shelf);
      });
    }

    for (final field in [
      'quantity', 'discount', 'taxRate', 'taxAmount', 'total', 'quantityInBase',
    ]) {
      for (final bad in ['Infinity', 'NaN', -1]) {
        test('$field = $bad', () async {
          final count = await invoices();
          final (status, body) = await send(
              api.postSale, document([line(dish, 5, 5, {field: bad})], 5));
          expect((status, body['code']), (422, 'invalid_sale_value'),
              reason: '$body');
          expect(await invoices(), count);
        });
      }
    }

    test('رسومُ توصيلٍ سالبة لا تُنزل الإجمالي', () async {
      final count = await invoices();
      final (status, body) = await send(api.postSale,
          document([line(dish, 5, 5)], 0.1, {'subtotal': 5, 'deliveryFee': -4.9}));
      expect((status, body['code']), (422, 'invalid_sale_value'),
          reason: '$body');
      expect(await invoices(), count);
    });

    test('المحلل نفسه على شقَّي الاستبدال والمرتجع', () async {
      final original = await sold([line(gum, 0.1, 0.1)], 0.1);
      final count = await invoices();
      final (status, body) = await send(
          api.postSalesExchange,
          exchange(
              document([line(dish, 'Infinity', 0), line(gum, 0.1, 0.1)], 0.1),
              original));
      expect((status, body['code']), (422, 'invalid_sale_value'),
          reason: '$body');
      final (back, why) = await send(
          api.postSalesReturn,
          document([line(gum, 'NaN', 0.1)], 0.1,
              {'originalInvoiceId': original}));
      expect((back, why['code']), (422, 'invalid_sale_value'), reason: '$why');
      expect(await invoices(), count);
    });
  });

  // ── أ2 ─────────────────────────────────────────────────────────────────────
  group('أ2: معامل الوحدة لا يأتي من الجهاز', () {
    for (final (name, more) in [
      ('أبٌ فارغ', {'parentLineGlobalId': ''}),
      ('أبٌ من مسافات', {'parentLineGlobalId': '  '}),
      ('صنفٌ بلا وحدات', const <String, Object?>{}),
    ]) {
      test('$name: معامل 0.01 وسعر 0.050 لصنف 5.000 مرفوض', () async {
        final count = await invoices();
        final shelf = await stock(dish);
        final (status, body) = await send(
            api.postSale,
            document([
              line(dish, 0.05, 0.05, {'quantityInBase': 0.01, ...more}),
            ], 0.05));
        expect(status, 403, reason: '$body');
        expect('${body['violations']}', contains('priceBelowCost'));
        expect(await invoices(), count);
        expect(await stock(dish), shelf);
      });
    }

    test('بسعره الصحيح ومعاملٍ 0.01: تخرج وحدةٌ كاملة', () async {
      final shelf = await stock(dish);
      await sold([line(dish, 5, 5, {'quantityInBase': 0.01})], 5);
      expect(await stock(dish), shelf - 1);
    });

    test('كرتونةٌ حُذفت وحدتُها بعد البيع: تخرج حبّاتُها الاثنتا عشرة', () async {
      final unit = await db.into(db.productUnits).insert(
          ProductUnitsCompanion.insert(
              productId: dish,
              unitName: 'كرتونة',
              quantityInBase: const Value(12),
              salePrice: const Value(60)));
      await (db.update(db.productUnits)..where((u) => u.id.equals(unit)))
          .write(ProductUnitsCompanion(deletedAt: Value(DateTime.now())));
      final shelf = await stock(dish);
      await sold([
        line(dish, 60, 60, {'quantityInBase': 12, 'unitName': 'كرتونة'}),
      ], 60);
      expect(await stock(dish), shelf - 12);
    });

    test('شقُّ بيع الاستبدال كذلك', () async {
      final original = await sold([line(gum, 0.1, 0.1)], 0.1);
      final count = await invoices();
      final (status, body) = await send(
          api.postSalesExchange,
          exchange(
              document([line(dish, 0.05, 0.05, {'quantityInBase': 0.01})], 0.05),
              original));
      expect(status, 403, reason: '$body');
      expect(await invoices(), count);
    });
  });

  // ── أ3 ─────────────────────────────────────────────────────────────────────
  group('أ3: إجماليُّ الاستبدال من الرئيسي', () {
    test('بديلٌ بـ20.000 وإجماليٌّ 0.100: مرفوض ولا مرتجع', () async {
      final original = await sold([line(gum, 0.1, 0.1)], 0.1);
      final count = await invoices();
      final (status, body) = await send(
          api.postSalesExchange,
          exchange(
              document([line(plate, 20, 20)], 0.1, {'subtotal': 0.1}), original));
      expect((status, body['code']), (422, 'totals_mismatch'), reason: '$body');
      expect(await invoices(), count);
    });

    test('الإجماليّ الصحيح يُحفظ بأرقام الرئيسي', () async {
      final original = await sold([line(gum, 0.1, 0.1)], 0.1);
      final (status, body) = await send(api.postSalesExchange,
          exchange(document([line(plate, 20, 20)], 20), original));
      expect(status, 200, reason: '$body');
      final sale = (await db.getSalesInvoiceById(body['serverId'] as int))!;
      expect((sale.subtotal, sale.total, sale.paid), (20.0, 20.0, 20.0));
    });
  });

  // ── أ11 ────────────────────────────────────────────────────────────────────
  group('أ11: الفرع من الجهاز والجلسة', () {
    test('جهازُ فرع أ يكتب على فرع ب: 403 ولا أثر', () async {
      final count = await invoices();
      for (final more in [
        {'branchId': branchB, 'warehouseId': storeB},
        {'warehouseId': storeB},
        {'branchId': branchB},
      ]) {
        final (status, body) = await send(
            api.postSale, document([line(dish, 5, 5)], 5, more),
            device: branchA);
        expect((status, body['code']), (403, 'branch_not_allowed'),
            reason: '$more: $body');
      }
      final (status, body) = await send(
          api.postSalesReturn,
          document([line(gum, 0.1, 0.1)], 0.1,
              {'branchId': branchB, 'warehouseId': storeB}),
          device: branchA);
      expect((status, body['code']), (403, 'branch_not_allowed'),
          reason: '$body');
      expect(await invoices(), count);
    });

    test('مديرٌ له الفرعان يبيع عن فرع ب من جهاز فرع أ', () async {
      final (status, body) = await send(
          api.postSale,
          document([line(dish, 5, 5)], 5, {
            'branchId': branchB,
            'warehouseId': storeB,
            'userId': manager,
          }),
          as: manager,
          device: branchA);
      expect(status, 200, reason: '$body');
      expect((await db.getSalesInvoiceById(body['serverId'] as int))!.branchId,
          branchB);
    });

    test('طابورُ الجهاز تحت جلسة زميلٍ: يُحفظ باسم البائع وفرع الجهاز', () async {
      final (status, body) = await send(
          api.postSale,
          document([line(dish, 5, 5)], 5, {'branchId': branchA}),
          as: colleague,
          device: branchA,
          headers: {'x-idempotency-key': UuidV7.generate()});
      expect(status, 200, reason: '$body');
      final sale = (await db.getSalesInvoiceById(body['serverId'] as int))!;
      expect((sale.userId, sale.branchId), (cashier, branchA));
    });

    test('اسمُ المدير في الجسم لا يعطي الكاشيرَ تجاوزَ حدّ الائتمان', () async {
      Map<String, dynamic> credit() => document([line(plate, 20, 20)], 20, {
            'paid': 0,
            'paymentMethod': 'credit',
            'customerId': customer,
            'userId': manager,
          });
      final count = await invoices();
      final (status, body) = await send(api.postSale, credit());
      expect(status, isNot(200), reason: '$body');
      expect(await invoices(), count);
      expect((await db.getPartyById(customer))!.balance, 0);
      final (allowed, why) = await send(api.postSale, credit(), as: manager);
      expect(allowed, 200, reason: '$why');
    });
  });

  group('أ11: إجماليُّ المرتجع ومدفوعُه من بنوده', () {
    late int original;
    setUp(() async => original =
        await sold([line(drink, 0.507, 0.507), line(gum, 0.1, 0.1)], 0.607));

    Future<_Reply> back(double total, double paid) => send(
        api.postSalesReturn,
        document([line(drink, 0.507, 0.507)], total, {
          'paid': paid,
          'subtotal': 0.507,
          'originalInvoiceId': original,
        }));

    test('مشروب 0.507 لا يُرد بقيمة الفاتورة 0.607', () async {
      final count = await invoices();
      for (final (total, paid) in [(0.607, 0.607), (0.507, 0.607)]) {
        final (status, body) = await back(total, paid);
        expect((status, body['code']), (422, 'totals_mismatch'),
            reason: '$total/$paid: $body');
      }
      expect(await invoices(), count);
      final (status, body) = await back(0.507, 0.507);
      expect(status, 200, reason: '$body');
    });

    test('شقُّ مردود الاستبدال كذلك', () async {
      final count = await invoices();
      final (status, body) = await send(api.postSalesExchange, {
        ...exchange(document([line(plate, 20, 20)], 20), original),
        'returnLegs': [
          document([line(drink, 0.507, 0.507)], 0.607),
        ],
      });
      expect((status, body['code']), (422, 'totals_mismatch'), reason: '$body');
      expect(await invoices(), count);
    });
  });
}
