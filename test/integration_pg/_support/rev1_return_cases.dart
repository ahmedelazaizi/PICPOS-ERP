// مراجعة int45 (2026-12-29): م3 وح1 وح2 وح3 بأرقامها، على SQLite
// (`test/integration/rev1_return_test.dart`) وPostgreSQL
// (`test/integration_pg/rev1_return_pg_test.dart`).
//
// البيعُ من مسار الرئيسي نفسِه (`POST /api/sales`) بلا ضريبة. الأرقامُ بالدينار،
// والدفاترُ (`returnCancelBooks`) بالفلس وبالألف من الوحدة.
import 'dart:convert';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/daos/sales_return_value_cap.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/return_reversal_request.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/returns/sales_return_reversal_service.dart';
import 'package:shelf/shelf.dart';

import '../../support/cert/cert_day.dart';
import '../../support/cert/cert_drift_db.dart';
import 'return_cancel_books.dart';

typedef _Sold = ({int product, double qty, double price, String? config});

_Sold _line(int product, double qty, double price, [String? config]) =>
    (product: product, qty: qty, price: price, config: config);

void defineRev1ReturnCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late CertDay day;
  late DriftCertDb cert;
  late ApiSalesHandler api;
  var seq = 0;

  setUpAll(() async {
    db = await open();
    cert = DriftCertDb(db);
    day = await CertDay.run(db);
    await db.openShift(day.user, 0);
    await db.ensureModifierTables();
    api = ApiSalesHandler(db, {});
  });
  tearDownAll(() async {
    day.dispose();
    await close();
  });
  setUp(() => seq++);

  Future<int> product(String code, double price,
      {bool stocked = true, String type = 'general', double? buyAt}) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
        code: '$code-$seq',
        name: '$code $seq',
        salePrice: Value(price),
        productType: Value(type),
        trackInventory: Value(stocked)));
    if (buyAt != null) {
      await day.buy([
        PurchaseItemParams(
            productId: id,
            quantity: 100,
            unitCost: buyAt,
            salePrice: price,
            taxRate: 0,
            taxAmount: 0),
      ]);
    }
    return id;
  }

  /// صنفُ وصفةٍ تُستهلك خامتُه وحدَها عند البيع.
  Future<int> recipe(String code, double price, int raw, double each) async {
    final id = await product(code, price, type: 'finished_goods');
    await db.customStatement(
        'UPDATE products SET cost_price = 1 WHERE id = $id');
    final bom = await db.createBOM(
        finishedProductId: id,
        bomCode: 'BOM-$code-$seq',
        components: [
          {'rawMaterialId': raw, 'quantity': each, 'wastagePercent': 0.0},
        ]);
    await (db.update(db.billOfMaterials)..where((b) => b.id.equals(bom))).write(
        const BillOfMaterialsCompanion(
            autoDepleteOnSale: Value(true),
            depletionPolicy: Value('always_auto_deplete')));
    return id;
  }

  Future<(int, Map<String, dynamic>)> post(
      Future<Response> Function(Request) route,
      Map<String, dynamic> body) async {
    final response = await route(Request(
        'POST', Uri.parse('http://localhost/api/sales'),
        body: jsonEncode(body),
        headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: day.user}));
    return (
      response.statusCode,
      Map<String, dynamic>.from(jsonDecode(await response.readAsString()) as Map)
    );
  }

  double total(List<_Sold> lines) =>
      (lines.fold<double>(0, (s, l) => s + l.qty * l.price) * 1000).round() /
      1000;

  Map<String, dynamic> document(List<_Sold> lines, String gid) => {
        'globalId': gid,
        'invoiceNumber': 'R1-$gid',
        'warehouseId': day.warehouse,
        'userId': day.user,
        'subtotal': total(lines),
        'discount': 0,
        'tax': 0,
        'total': total(lines),
        'paid': total(lines),
        'paymentMethod': 'cash',
        'cashSafeId': day.till,
        'items': [
          for (final l in lines)
            {
              'productId': l.product,
              'quantity': l.qty,
              'unitPrice': l.price,
              'discount': 0,
              'taxRate': 0,
              'taxAmount': 0,
              'total': (l.qty * l.price * 1000).round() / 1000,
              'quantityInBase': 1,
              'config': ?l.config,
            },
        ],
      };

  Future<int> sell(List<_Sold> lines) async {
    final (status, body) =
        await post(api.postSale, document(lines, UuidV7.generate()));
    expect(status, 200, reason: '$body');
    return body['serverId'] as int;
  }

  /// مرتجعُ شاشة المرتجعات: [quantities] بترتيب الأسطر على الفاتورة.
  Future<void> giveBack(int invoiceId, List<double> quantities,
      {bool damaged = false}) async {
    final items = await db.getSalesInvoiceItems(invoiceId)
      ..sort((a, b) => a.id.compareTo(b.id));
    final cache = <int, ProductEntity>{};
    for (final i in items) {
      final p = (await db.getProductById(i.productId))!;
      cache[p.id] = ProductEntity(
          id: p.id,
          name: p.name,
          code: p.code,
          salePrice: p.salePrice,
          costPrice: p.costPrice,
          currentStock: p.currentStock,
          minStock: p.minStock,
          productType: p.productType,
          trackInventory: p.trackInventory);
    }
    expect(
        await day.services.read(returnsRepositoryProvider).processSalesReturn(
              invoice: (await db.getSalesInvoiceById(invoiceId))!,
              returnQuantities: {
                for (final (n, q) in quantities.indexed)
                  if (q > 0) items[n].id: q,
              },
              productCache: cache,
              reason: 'اختبار',
              isDamaged: damaged,
              userId: day.user,
              userName: 'cert',
            ),
        isTrue);
  }

  Future<void> cancel(int invoiceId) async =>
      day.services.read(returnsRepositoryProvider).cancelSalesReturn(
            invoice: (await db.getSalesInvoiceById(invoiceId))!,
            userId: day.user,
            userName: 'cert',
            reason: 'إلغاء للاختبار',
          );

  /// ما خرج من الخزائن رداً على [invoiceId]، بالفلس.
  Future<int> paidOut(int invoiceId) async => (((await cert.select(
                  'SELECT COALESCE(SUM(amount), 0) AS n FROM safe_transactions '
                  "WHERE reference_type = 'sales_return' AND "
                  "transaction_type = 'payment' AND reference_id = $invoiceId"))
              .single['n']! as num) *
          1000)
      .round();

  Future<int> stock(int id) async =>
      (await returnCancelBooks(cert))['stock $id'] ?? 0;

  Future<int> cogs() async {
    final code = await db.getMappedAccountCode(
        'cogs', AccountingDao.accountPurposes['cogs']!);
    return (await returnCancelBooks(cert))['account $code'] ?? 0;
  }

  group('م3: ما لا يترك حركةَ مخزونٍ يُرد مرةً واحدة', () {
    late int burger, cola, service, sale;

    setUp(() async {
      final raw = await product('RAW', 0, type: 'raw_material', buyAt: 0.8);
      burger = await recipe('BRG', 3, raw, 1);
      cola = await product('COLA', 0.5, buyAt: 0.2);
      service = await product('SRV', 3, stocked: false);
    });

    for (final kind in ['وصفة', 'خدمة']) {
      test('$kind 3.000 وكولا 0.500: المرتجع الثاني مرفوض والخارج 3.000',
          () async {
        final dish = kind == 'وصفة' ? burger : service;
        sale = await sell([_line(dish, 1, 3), _line(cola, 1, 0.5)]);
        await giveBack(sale, [1, 0]);
        expect(await paidOut(sale), 3000);
        final before = await returnCancelBooks(cert);
        Object? refusal;
        try {
          await giveBack(sale, [1, 0]);
        } on Exception catch (e) {
          refusal = e;
        }
        expect(await paidOut(sale), 3000, reason: 'الخارج على فاتورة 3.500');
        expect(refusal, isNotNull);
        expect(await returnCancelBooks(cert), before);
        expect(await db.getReturnedQuantitiesForInvoice(sale), {dish: 1.0},
            reason: 'الشاشة تعرض المرتجع');
        // الباقي وحدَه ما زال يُرد.
        await giveBack(sale, [0, 1]);
        expect(await paidOut(sale), 3500);
      });
    }

    test('ثلاث وجبات: واحدةٌ ثم ثلاثٌ مرفوضة ثم اثنتان', () async {
      sale = await sell([_line(burger, 3, 3)]);
      await giveBack(sale, [1]);
      await expectLater(giveBack(sale, [3]), throwsA(anything));
      await giveBack(sale, [2]);
      expect(await paidOut(sale), 9000);
      expect(await db.getReturnedQuantitiesForInvoice(sale), {burger: 3.0});
      await expectLater(giveBack(sale, [1]), throwsA(anything));
    });

    test('الإلغاء يفتح الكمية من جديد، مرةً واحدة', () async {
      sale = await sell([_line(service, 1, 3), _line(cola, 1, 0.5)]);
      await giveBack(sale, [1, 0]);
      await cancel(sale);
      expect(await db.getReturnedQuantitiesForInvoice(sale), isEmpty);
      await giveBack(sale, [1, 0]);
      await expectLater(giveBack(sale, [1, 0]), throwsA(anything));
    });

    test('مرتجعٌ أقدم من تسجيل الكمية: قيمتُه تبقى محسوبة', () async {
      sale = await sell([_line(burger, 1, 3), _line(cola, 1, 0.5)]);
      await giveBack(sale, [1, 0]);
      await db.customStatement("UPDATE activity_logs SET old_value = NULL "
          "WHERE action = 'refund' AND entity_id = $sale");
      await expectLater(giveBack(sale, [1, 0]),
          throwsA(isA<ReturnValueOverInvoiceException>()));
      await giveBack(sale, [0, 1]);
      expect(await paidOut(sale), 3500);
    });

    test('مستندُ مرتجعٍ من جهازٍ بعد مرتجع الشاشة مرفوض', () async {
      sale = await sell([_line(service, 1, 3), _line(cola, 1, 0.5)]);
      await giveBack(sale, [1, 0]);
      final (status, body) = await post(api.postSalesReturn, {
        ...document([_line(service, 1, 3)], UuidV7.generate()),
        'originalInvoiceId': sale,
      });
      expect(status, 403, reason: '$body');
      expect('${body['violations']}', contains('returnQtyOverRemaining'));
    });
  });

  group('ح1: إلغاءُ مرتجعٍ سليمٍ لوصفةٍ يأخذ خاماته', () {
    late int raw, dish, sale, cost;

    setUp(() async {
      raw = await product('RAW', 0, type: 'raw_material', buyAt: 11.02);
      dish = await recipe('DISH', 20, raw, 1);
      cost = await cogs();
      sale = await sell([_line(dish, 3, 20)]);
      expect(await stock(raw), 97000);
      expect(await cogs() - cost, 33060);
    });

    test('100 ← 97 ← 100 ← 97، ثم مرتجعٌ لاحق بتكلفته 33.060', () async {
      final sold = await returnCancelBooks(cert);
      await giveBack(sale, [3]);
      expect(await stock(raw), 100000);
      await cancel(sale);
      expect(await returnCancelBooks(cert), sold,
          reason: 'الدفاتر والرفّ كما كانا قبل المرتجع');
      expect(await stock(raw), 97000);
      await giveBack(sale, [3]);
      expect(await stock(raw), 100000);
      expect(await cogs() - cost, 0);
    });

    test('عكسُ السند بعينه يأخذ خاماته وحدَها', () async {
      final role = await db
          .into(db.roles)
          .insert(RolesCompanion.insert(name: 'معتمد $seq'));
      final approve = await (db.select(db.permissions)
            ..where(
                (p) => p.code.equals(PermissionCodes.accountingJournalApprove)))
          .getSingle();
      await db.addPermissionToRole(role, approve.id);
      final approver = await db.createUser(
          username: 'rev1_approver_$seq',
          password: 'cert-approver-password',
          displayName: 'معتمد',
          roleId: role);
      await giveBack(sale, [1]);
      final voucher = (await cert.select(
              "SELECT voucher_number AS v FROM safe_transactions WHERE "
              "reference_type = 'sales_return' AND reference_id = $sale"))
          .single['v']! as String;
      await giveBack(sale, [1]);
      expect(await stock(raw), 99000);
      await SalesReturnReversalService(db).reverse(ReturnReversalRequest(
          originalInvoiceId: sale,
          returnVoucher: voucher,
          cashSide: ReturnReversalCashSide.operatingLoss,
          reason: 'عكس للاختبار',
          executedBy: day.user,
          approvedBy: approver));
      expect(await stock(raw), 98000);
      expect(await cogs() - cost, 22040);
      expect(await db.getReturnedQuantitiesForInvoice(sale), {dish: 1.0});
    });
  });

  test('ح2: برجران على سطرين (0.800 لكلٍّ) يعودان من الجهاز 1.600', () async {
    final raw = await product('RAW', 0, type: 'raw_material', buyAt: 1);
    final burger = await recipe('BRG', 3, raw, 0.8);
    final lines = [_line(burger, 1, 3), _line(burger, 1, 3)];
    final before = await stock(raw);
    final sale = await sell(lines);
    expect(before - await stock(raw), 1600);
    final gid = (await db.getSalesInvoiceById(sale))!.globalId;
    final (status, body) = await post(api.postSalesReturn, {
      ...document(lines, UuidV7.generate()),
      'originalInvoiceId': sale,
      'originalInvoiceGlobalId': gid,
    });
    expect(status, 200, reason: '$body');
    expect(await stock(raw), before);
  });

  test('ح2: مرتجعان منفصلان بلا معرّف سطر يعيدان 0.800 ثم 0.800', () async {
    final raw = await product('RAW', 0, type: 'raw_material', buyAt: 1);
    final burger = await recipe('BRG', 3, raw, 0.8);
    final before = await stock(raw);
    final sale = await sell([_line(burger, 1, 3), _line(burger, 1, 3)]);
    for (final left in [800, 0]) {
      final (status, body) = await post(api.postSalesReturn, {
        ...document([_line(burger, 1, 3)], UuidV7.generate()),
        'originalInvoiceId': sale,
      });
      expect(status, 200, reason: '$body');
      expect(before - await stock(raw), left);
    }
  });

  test('ح3: يعود بيكون السطر المُسمّى لا غيره، ومعرّفُ فاتورةٍ أخرى مرفوض',
      () async {
    final dish = await product('DISH', 2.9, buyAt: 1);
    final bacon = await product('BACON', 6, type: 'raw_material', buyAt: 4);
    final group =
        await db.createModifierGroup(name: 'إضافات $seq', maxSelect: 5);
    final addOn = await db.createModifierItem(
        groupId: group, name: 'بيكون', extraPrice: 0.4);
    await db.setModifierItemStockLink(addOn,
        linkedProductId: bacon, stockQuantity: 0.05);
    final addOnGid = (await db.customSelect(
            'SELECT global_id AS g FROM modifier_items WHERE id = ?',
            variables: [Variable.withInt(addOn)]).getSingle())
        .data['g'] as String;
    final config = jsonEncode({
      'v': 1,
      'mods': [
        {'g': 'g', 'i': addOnGid, 'n': 'بيكون', 'q': 1, 'p': 0.4},
      ],
    });
    final before = await stock(bacon);
    // السعرُ نفسُه على السطرين، كأبوي وجبتين بصفر.
    final sale = await sell([_line(dish, 1, 2.9), _line(dish, 1, 2.9, config)]);
    expect(before - await stock(bacon), 50);
    final items = await db.getSalesInvoiceItems(sale)
      ..sort((a, b) => a.id.compareTo(b.id));

    Future<(int, Map<String, dynamic>)> send(String? line) {
      final body = document([_line(dish, 1, 2.9)], UuidV7.generate());
      return post(api.postSalesReturn, {
        ...body,
        'originalInvoiceId': sale,
        'items': [
          {
            ...(body['items'] as List).single as Map<String, dynamic>,
            'originalLineGlobalId': ?line,
          },
        ],
      });
    }

    final other = await sell([_line(dish, 1, 2.9)]);
    final stranger = (await db.getSalesInvoiceItems(other)).single.globalId;
    final (refused, why) = await send(stranger);
    expect(refused, 422, reason: '$why');

    final (status, body) = await send(items[1].globalId);
    expect(status, 200, reason: '$body');
    expect(await stock(bacon), before);
    final saved = await db.getSalesInvoiceItems(body['serverId'] as int);
    expect(saved.single.originalLineGlobalId, items[1].globalId);
  });
}
