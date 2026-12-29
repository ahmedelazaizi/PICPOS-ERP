// إتمام الوجبات: الفاتورة الإلكترونية، وتقرير يجمع بالوجبة، وبيع الهاتف المباشر
// (الإتاحة وقائمة القناة). الحالات نفسها على SQLite
// (`test/integration/meal_completion_test.dart`) وPostgreSQL
// (`test/integration_pg/meal_completion_pg_test.dart`).
//
// وجبة بـ3.500: شاورما (مفرق 2.500)، بطاطا (1.000)، مشروب (0.500). الضريبة 16%
// مضافة، وتكلفة كل مكوّن نصف مفرقه.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/reporting/datasets/sales/sales_sources.dart';
import 'package:picpos_erp/data/reporting/engine/local_report_engine.dart';
import 'package:picpos_erp/data/repositories/channel_price_book.dart';
import 'package:picpos_erp/data/repositories/combo_cart_lines.dart';
import 'package:picpos_erp/data/repositories/sale_permission_gate.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/e_invoicing/e_invoice_service_wrapper.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_amount.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_invoice_model.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_local_validator.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_policy.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_type_code.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara_service.dart';
import 'package:shelf/shelf.dart';

import '../../support/cert/cert_day.dart';
import '../../support/cert/cert_drift_db.dart';

int _fils(num v) => (v * 1000).round();

/// سطر أُرسل: (الاسم، الكمية، صافيه، ضريبته) بالفلس.
typedef SentLine = (String, double, int, int);

void defineMealCompletionCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late CertDay day;
  late int branch;
  late int meal, shawarma, fries, drink;
  late List<String> usual;
  var seq = 0;

  setUpAll(() async {
    db = await open();
    day = await CertDay.run(db);
    await db.openShift(day.user, 0);
    branch = (await db.getWarehouseById(day.warehouse))!.branchId!;
    // بيع الهاتف يقبل صندوق فرعه وحده.
    await (db.update(db.safes)..where((s) => s.id.equals(day.till)))
        .write(SafesCompanion(branchId: Value(branch)));
    await db.saveEInvoiceConfig(
        platform: 'jofotara',
        clientId: 'cid',
        clientSecret: 'secret',
        registrationNumber: '12345678',
        isEnabled: true);
  });
  tearDownAll(() async {
    day.dispose();
    await close();
  });

  Future<int> product(String code, double price, {bool stocked = true}) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
        code: '$code-$seq',
        name: '$code $seq',
        salePrice: Value(price),
        taxRate: const Value(16),
        trackInventory: Value(stocked)));
    if (stocked) {
      await day.buy([
        PurchaseItemParams(
            productId: id,
            quantity: 50,
            unitCost: price / 2,
            salePrice: price,
            taxRate: 0,
            taxAmount: 0),
      ]);
    }
    return id;
  }

  Future<String> part(String group, int order, int component) async =>
      db.addComboItem(
          groupId: await db.saveComboGroup(
              productId: meal, name: group, sortOrder: order),
          componentProductId: component);

  setUp(() async {
    seq++;
    shawarma = await product('SHW', 2.5);
    fries = await product('FRS', 1);
    drink = await product('DRK', 0.5);
    meal = await product('MEAL', 3.5, stocked: false);
    usual = [
      await part('الرئيسي', 0, shawarma),
      await part('الجانبي', 1, fries),
      await part('المشروب', 2, drink),
    ];
  });

  Future<List<CartItemEntity>> cart(List<String> choices,
          {double meals = 1, double price = 3.5}) =>
      db.comboCartLines(
          CartItemEntity(
              productId: meal,
              productName: 'وجبة',
              productCode: 'M',
              quantity: meals,
              unitPrice: price,
              taxRate: 16),
          choices,
          newChoice: true);

  CartItemEntity alone(int productId, double price, {double quantity = 1}) =>
      CartItemEntity(
          productId: productId,
          productName: 'منفرد',
          productCode: 'S',
          quantity: quantity,
          unitPrice: price,
          taxRate: 16);

  Future<int> sell(List<CartItemEntity> items,
      {required double pay,
      double discountPercent = 0,
      bool pricesIncludeTax = false}) async {
    final result = await day.services
        .read(salesRepositoryProvider)
        .completeSalesTransaction(SaleRequest(
          items: items,
          warehouseId: day.warehouse,
          userId: day.user,
          paymentMethod: 'cash',
          paidAmount: pay,
          cashAmount: pay,
          cashSafeId: day.till,
          taxEnabled: true,
          taxPercent: 16,
          pricesIncludeTax: pricesIncludeTax,
          discountPercent: discountPercent,
          globalId: UuidV7.generate(),
        ));
    expect(result.errorMessage, isNull);
    return result.invoiceId!;
  }

  /// طلب هاتف الكاشير المقترن بفرع المخزن.
  Future<(int, Map<String, dynamic>)> call(String method, String path,
      {Map<String, dynamic>? body, int? user, bool queued = false}) async {
    final res = await ApiHandler(db).buildRouter().call(Request(
          method,
          Uri.parse('http://lan.test$path'),
          body: body == null ? null : jsonEncode(body),
          headers: {
            'content-type': 'application/json',
            if (queued) 'x-idempotency-key': UuidV7.generate(),
          },
          context: {
            'lanDeviceKind': 'pos',
            'lanDeviceBranchId': branch,
            ApiUserCtx.userIdKey: user ?? day.user,
          },
        ));
    return (
      res.statusCode,
      Map<String, dynamic>.from(jsonDecode(await res.readAsString()) as Map)
    );
  }

  // ── 1. الفاتورة الإلكترونية ───────────────────────────────────────────────
  group('الفاتورة الإلكترونية', () {
    /// ما يصل البوابة فعلاً عن [saleId]: الحمولة ثم المستند ثم الخدمة، ببوابة
    /// وهمية.
    Future<Map<String, dynamic>> sent(int saleId) async {
      Map<String, dynamic>? body;
      final wrapper = EInvoiceServiceWrapper()
        ..transmitGate = (() async => true)
        ..configure(
          platform: EInvoicePlatform.jofotara,
          jofotaraConfig: const JofotaraConfig(
              clientId: 'cid',
              clientSecret: 'secret',
              registrationNumber: '12345678'),
          httpClient: MockClient((req) async {
            if (req.url.path.contains('token')) {
              return http.Response(
                  jsonEncode({'access_token': 't', 'expires_in': 3600}), 200);
            }
            body = jsonDecode(req.body) as Map<String, dynamic>;
            return http.Response(
                jsonEncode({'invoiceId': 'I', 'invoiceHash': 'H'}), 200);
          }),
        );
      final result = await wrapper.submitInvoice(UnifiedInvoice.fromPayload(
          await db.buildInvoicePayload(saleId, 'jofotara')));
      expect(result.success, isTrue, reason: result.errorMessage);
      return body!;
    }

    List<SentLine> lines(Map<String, dynamic> doc) => [
          for (final l in (doc['lineItems'] as List).cast<Map>())
            (
              l['description'] as String,
              (l['quantity'] as num).toDouble(),
              _fils(l['netAmount'] as num),
              _fils(l['taxAmount'] as num),
            ),
        ];

    (int, int, int) totals(Map<String, dynamic> doc) => (
          _fils(doc['subtotal'] as num),
          _fils(doc['totalTax'] as num),
          _fils(doc['totalAmount'] as num),
        );

    /// فاحص الأردن على السطور المرسلة نفسها، ومجموعه بالفلس.
    (String, int) jordan(Map<String, dynamic> doc) {
      JoAmount a(Object? v) => JoAmount.parse((v as num).toStringAsFixed(9));
      final items = (doc['lineItems'] as List).cast<Map>();
      final model = JoInvoiceModel(
        id: 'EIN1',
        uuid: '0194a1b2-0000-7000-8000-000000000001',
        icv: 1,
        issuedAt: DateTime.utc(2026, 12, 29),
        taxpayer: JoTaxpayerKind.generalSales,
        kind: JoInvoiceKind.local,
        payment: JoPayment.cash,
        seller: const JoSeller(
            tin: '12345678', registeredName: 'مطعم', incomeSourceSeq: '1'),
        lines: [
          for (final (i, l) in items.indexed)
            JoLine(
              lineId: i + 1,
              name: l['description'] as String,
              qty: a(l['quantity']),
              unitPriceExTax: a(l['unitPrice']),
              discount: a(l['discount']),
              ratePct: a(l['taxRate']),
              category: l['taxExempt'] == true || l['taxRate'] == 0
                  ? JoTaxCategory.z
                  : JoTaxCategory.s,
            ),
        ],
      );
      return (
        [
          for (final i in JoLocalValidator.validate(model, JoPolicy()))
            '${i.code} ${i.fieldPath}',
        ].join('، '),
        _fils(double.parse(model.totals.payable.toXml())),
      );
    }

    test('الوجبة 3.500: لا سطر بصفر، والمجموع 4.060 والضريبة 0.560', () async {
      final doc = await sent(await sell(await cart(usual), pay: 4.06));
      expect(lines(doc), [
        ('MEAL $seq - SHW $seq', 1.0, 2188, 350),
        ('MEAL $seq - FRS $seq', 1.0, 875, 140),
        ('MEAL $seq - DRK $seq', 1.0, 437, 70),
      ]);
      expect(totals(doc), (3500, 560, 4060));
      expect(jordan(doc), ('', 4060));
    });

    test('المشروب معفى: ضريبته صفر، والمجموع 3.990', () async {
      await db.customStatement(
          'UPDATE products SET tax_exempt = 1 WHERE id = $drink');
      final doc = await sent(await sell(await cart(usual), pay: 3.99));
      expect([for (final l in lines(doc)) l.$4], [350, 140, 0]);
      expect(totals(doc), (3500, 490, 3990));
      expect(jordan(doc), ('', 3990));
    });

    test('وجبتان وصنف منفرد بخصم فاتورة 10%: المجموع كالفاتورة 9.918',
        () async {
      final sale = await sell(
          [...await cart(usual, meals: 2), alone(shawarma, 2.5)],
          pay: 9.918,
          discountPercent: 10);
      final saved = (await db.getSalesInvoiceById(sale))!;
      expect((_fils(saved.total), _fils(saved.tax)), (9918, 1368));
      final doc = await sent(sale);
      expect(totals(doc), (8550, 1368, 9918));
      expect(jordan(doc).$1, isEmpty);
      expect(jordan(doc).$2, 9918);
    });

    test('الأسعار شاملة الضريبة: 3.500 تُرسل 3.017 و0.483', () async {
      final sale =
          await sell(await cart(usual), pay: 3.5, pricesIncludeTax: true);
      final saved = (await db.getSalesInvoiceById(sale))!;
      final doc = await sent(sale);
      expect(_fils(saved.total), 3500);
      expect(totals(doc),
          (3500 - _fils(saved.tax), _fils(saved.tax), 3500));
      expect(jordan(doc), ('', 3500));
    });

    test('مكوّن مجاني في الوجبة لا يُرسل بصفر', () async {
      final sauce = await product('SAU', 0, stocked: false);
      final gid = await part('صلصة', 3, sauce);
      final doc = await sent(await sell(await cart([...usual, gid]), pay: 4.06));
      expect([for (final l in lines(doc)) l.$3], [2188, 875, 437]);
      expect(jordan(doc), ('', 4060));
    });

    test('إشعار دائن بوجبة كاملة من الهاتف: 4.060 بلا سطر بصفر', () async {
      final sale = await sell(await cart(usual), pay: 4.06);
      final (status, body) =
          await call('POST', '/api/m1/pos/returns', body: {
        'globalId': UuidV7.generate(),
        'originalInvoiceId': sale,
        'reason': 'اختبار',
        'paymentMethod': 'cash',
        'items': [
          for (final l in await db.getSalesInvoiceItems(sale))
            {'id': l.id, 'quantity': l.quantity},
        ],
      });
      expect(status, 200, reason: '$body');
      final doc = await sent(body['serverId'] as int);
      expect([for (final l in lines(doc)) l.$3], [2188, 875, 437]);
      expect(totals(doc), (3500, 560, 4060));
    });

    test('فاتورة بلا وجبة تُرسل كما كانت', () async {
      final doc = await sent(
          await sell([alone(shawarma, 2.5, quantity: 2)], pay: 5.8));
      expect(lines(doc), [('SHW $seq', 2.0, 5000, 800)]);
      expect(totals(doc), (5000, 800, 5800));
    });
  });

  // ── 2. التقرير ────────────────────────────────────────────────────────────
  group('تقرير المبيعات حسب الوجبة', () {
    Future<ReportResult> run(String id) => LocalReportEngine(
          db,
          environment: ReportEnvironment(
            isLite: false,
            featureEnabled: (_) => true,
            eInvoicePlatform: null,
          ),
          sources: salesReportSources(db),
        ).run(
          ReportRequest(
            reportId: id,
            period: ReportPeriod(
                DateTime.now().subtract(const Duration(days: 1)),
                DateTime.now().add(const Duration(days: 1))),
            allRows: true,
          ),
          access: ReportAccess(can: (_) => true),
        );

    /// (المبيع، المرتجع، الصافي بالفلس) لأصناف هذه الحالة.
    Future<Map<int, (num, num, num)>> rows() async => {
          for (final r in (await run('sales_by_meal')).rows)
            if ([meal, shawarma, fries, drink].contains(r['sold_item.id']))
              r['sold_item.id']! as int: (
                r['sold_item_quantity']! as num,
                r['returned_item_quantity']! as num,
                r['line_net_sales']! as num,
              ),
        };

    Future<void> giveBack(int invoiceId, Map<int, double> quantities) async {
      final items = await db.getSalesInvoiceItems(invoiceId);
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
                  for (final i in items)
                    if (quantities.containsKey(i.productId))
                      i.id: quantities[i.productId]!,
                },
                productCache: cache,
                reason: 'اختبار',
                userId: day.user,
                userName: 'cert',
              ),
          isTrue);
    }

    test('وجبتان وشاورما منفردة: 7.000 للوجبة و2.500 للمنفرد', () async {
      await sell([...await cart(usual, meals: 2), alone(shawarma, 2.5)],
          pay: 11.02);
      expect(await rows(), {meal: (2, 0, 7000), shawarma: (1, 0, 2500)});
    });

    test('مرتجع مشروب من وجبتين: ينقص 0.437 ولا وجبة مرتجعة؛ ثم وجبة كاملة',
        () async {
      final sale = await sell(await cart(usual, meals: 2), pay: 8.12);
      await giveBack(sale, {drink: 1});
      expect(await rows(), {meal: (2, 0, 6563)});
      final other = await sell(await cart(usual, meals: 2), pay: 8.12);
      await giveBack(other, {meal: 1, shawarma: 1, fries: 1, drink: 1});
      expect(await rows(), {meal: (4, 1, 6563 + 3500)});
    });

    test('مستند مرتجع الهاتف: وجبة ومنفرد من الصنف نفسه، كلٌّ في صفّه', () async {
      final sale = await sell(
          [...await cart(usual, meals: 2), alone(shawarma, 2.5)],
          pay: 11.02);
      final saved = await db.getSalesInvoiceItems(sale);
      Future<void> back(List<SalesInvoiceItem> lines) async {
        final (status, body) = await call('POST', '/api/m1/pos/returns', body: {
          'globalId': UuidV7.generate(),
          'originalInvoiceId': sale,
          'reason': 'اختبار',
          'paymentMethod': 'cash',
          'items': [
            for (final l in lines) {'id': l.id, 'quantity': 1},
          ],
        });
        expect(status, 200, reason: '$body');
      }

      final parts = [
        for (final l in saved)
          if (l.productId == meal || l.parentLineGlobalId != null) l,
      ];
      await back(parts);
      expect(await rows(), {meal: (2, 1, 3500), shawarma: (1, 0, 2500)});
      await back([for (final l in saved) if (!parts.contains(l)) l]);
      expect(await rows(), {meal: (2, 1, 3500), shawarma: (1, 1, 0)});
    });

    test('المجموع والتكلفة والربح كتقرير الأصناف بالفلس', () async {
      final byMeal = await run('sales_by_meal');
      final byItem = await run('profit_by_item');
      expect(byMeal.totals['line_net_sales'], byItem.totals['line_net_sales']);
      expect(byMeal.totals['sales_cost'], byItem.totals['sales_cost']);
      expect(byMeal.totals['line_gross_profit'],
          byItem.totals['line_gross_profit']);
    });
  });

  // ── 3 و4. بيع الهاتف المباشر ──────────────────────────────────────────────
  group('بيع الهاتف المباشر', () {
    late int cashier;

    setUp(() async {
      final role = await db
          .into(db.roles)
          .insert(RolesCompanion.insert(name: 'هاتف $seq'));
      for (final code in ['sales_create', 'pos_access']) {
        final p = await (db.select(db.permissions)
              ..where((p) => p.code.equals(code)))
            .getSingle();
        await db.addPermissionToRole(role, p.id);
      }
      cashier = await db.createUser(
          username: 'phone_$seq',
          password: 'cert-phone-password-$seq',
          displayName: 'هاتف',
          roleId: role);
    });

    Map<String, dynamic> line(double price,
            {double quantity = 1, Map<String, dynamic> extra = const {}}) =>
        {
          'productId': shawarma,
          'quantity': quantity,
          'unitPrice': price,
          'discount': 0.0,
          'taxRate': 16.0,
          'quantityInBase': 1.0,
          ...extra,
        };

    /// المعاينة كما يرسلها الهاتف: سعره وحده بلا مجاميع.
    Future<(int, Map<String, dynamic>)> preview(List<Map<String, dynamic>> items,
            {int? user}) =>
        call('POST', '/api/m1/pos/sales', user: user, body: {
          'dryRun': true,
          'globalId': UuidV7.generate(),
          'subtotal': 0,
          'discount': 0,
          'tax': 0,
          'total': 0,
          'paid': 0,
          'paymentMethod': 'cash',
          'items': items,
        });

    /// البيع بأرقام المعاينة، كما يفعل الهاتف.
    Map<String, dynamic> sale(Map<String, dynamic> shown, {DateTime? at}) => {
          ...shown,
          'globalId': UuidV7.generate(),
          'paid': shown['total'],
          'paymentMethod': 'cash',
          'cashAmount': shown['total'],
          'cashSafeId': day.till,
          if (at != null) 'invoiceDate': at.toUtc().toIso8601String(),
        };

    Object? soldPrice(Map<dynamic, dynamic> shown) =>
        ((shown['items'] as List).single as Map)['unitPrice'];

    Future<int> invoices() async =>
        (await DriftCertDb(db).select(
                'SELECT COUNT(*) AS n FROM sales_invoices'))
            .single['n']! as int;

    Future<void> ban(String channel, {int? of}) => db.setAvailability(
        of ?? shawarma,
        branchId: 0,
        channel: channel,
        available: false);

    test('صنف ممنوع في المحل: 422 في المعاينة وفي البيع ولا فاتورة', () async {
      final shown = (await preview([line(2.5)])).$2;
      await ban('pos');
      final (status, body) = await preview([line(2.5)]);
      expect((status, body['code']), (422, 'item_unavailable'), reason: '$body');
      expect(body['message'], contains('SHW $seq'));
      final before = await invoices();
      final (sold, why) =
          await call('POST', '/api/m1/pos/sales', body: sale(shown));
      expect((sold, why['code']), (422, 'item_unavailable'), reason: '$why');
      expect(await invoices(), before);
    });

    test('ممنوع على الطاولات وحدها: يُباع مباشرة 2.900', () async {
      await ban('tables');
      final (status, shown) = await preview([line(2.5)]);
      expect(status, 200, reason: '$shown');
      final (sold, body) =
          await call('POST', '/api/m1/pos/sales', body: sale(shown));
      expect(sold, 200, reason: '$body');
      expect(_fils((body['receipt'] as Map)['total'] as num), 2900);
    });

    test('بيع سبق المنع يُحفظ، وإعادة إرسال المحفوظ لا تُرفض', () async {
      final shown = (await preview([line(2.5)])).$2;
      final early =
          sale(shown, at: DateTime.now().subtract(const Duration(hours: 1)));
      await ban('pos');
      final (status, body) =
          await call('POST', '/api/m1/pos/sales', body: early, queued: true);
      expect(status, 200, reason: '$body');
      final count = await invoices();
      final (again, second) = await call('POST', '/api/m1/pos/sales',
          body: {...early, 'invoiceDate': DateTime.now().toIso8601String()},
          queued: true);
      expect((again, second['serverId']), (200, body['serverId']),
          reason: '$second');
      expect(await invoices(), count);
    });

    test('قائمة الهاتف بلا الممنوع في المحل والطاولات معاً', () async {
      Future<Set<int>> shown() async {
        final ids = <int>{};
        for (var page = 0;; page++) {
          final (status, body) = await call(
              'GET', '/api/m1/pos/bootstrap?pageSize=250&page=$page');
          expect(status, 200, reason: '$body');
          ids.addAll([
            for (final p in body['catalog'] as List) (p as Map)['id'] as int,
          ]);
          if (body['hasMore'] != true) return ids;
        }
      }

      await ban('pos');
      expect(await shown(), containsAll([shawarma, fries]));
      await ban('tables');
      final after = await shown();
      expect(after, isNot(contains(shawarma)));
      expect(after, contains(fries));
    });

    group('قائمة القناة', () {
      late int list;

      setUp(() async {
        list = await db.into(db.priceLists).insert(PriceListsCompanion.insert(
            code: 'POS-$seq',
            name: 'محل $seq',
            channel: const Value('pos'),
            branchId: Value(branch)));
        for (final (price, from) in [(2.8, 1.0), (2.2, 3.0)]) {
          await db.into(db.priceListItems).insert(PriceListItemsCompanion.insert(
              priceListId: list,
              productId: shawarma,
              price: price,
              minQuantity: Value(from)));
        }
      });
      tearDown(() async {
        await db.customStatement(
            'DELETE FROM price_list_items WHERE price_list_id = $list');
        await db.customStatement(
            'UPDATE price_lists SET is_active = ${db.sqlBool(false)} '
            'WHERE id = $list');
      });

      test('قائمة الأصناف على الهاتف بسعر القناة 2.800، وغيرها بسعر البطاقة',
          () async {
        final prices = <int, num>{};
        for (var page = 0;; page++) {
          final (_, body) = await call(
              'GET', '/api/m1/pos/bootstrap?pageSize=250&page=$page');
          for (final p in (body['catalog'] as List).cast<Map>()) {
            prices[p['id'] as int] = p['salePrice'] as num;
          }
          if (body['hasMore'] != true) break;
        }
        expect((prices[shawarma], prices[fries]), (2.8, 1.0));
      });

      test('كاشير بلا pos_price_edit: السعر القديم 2.500 يُسعَّر 2.800، وثلاث '
          'حبات بـ2.200', () async {
        final (status, one) = await preview([line(2.5)], user: cashier);
        expect(status, 200, reason: '$one');
        expect(soldPrice(one), 2.8);
        expect(_fils(one['total'] as num), 3248);
        final (_, three) =
            await preview([line(2.8, quantity: 3)], user: cashier);
        expect(soldPrice(three), 2.2);
        expect(_fils(three['total'] as num), 7656);
      });

      test('البيع بسعر القائمة يحفظ رقمها، والمجموع 3.248', () async {
        final shown = (await preview([line(2.5)])).$2;
        final (status, body) =
            await call('POST', '/api/m1/pos/sales', body: sale(shown));
        expect(status, 200, reason: '$body');
        final saved =
            (await db.getSalesInvoiceItems(body['serverId'] as int)).single;
        expect((saved.unitPrice, saved.priceListId), (2.8, list));
        expect(_fils((await db.getSalesInvoiceById(body['serverId'] as int))!
            .total), 3248);
      });

      test('سعر كتبه صاحب pos_price_edit يبقى، ومن غيره 403', () async {
        final (status, shown) = await preview([line(2.65)]);
        expect(status, 200, reason: '$shown');
        expect(soldPrice(shown), 2.65);
        // سعر البطاقة نفسه حين يصرّح الهاتف أنه مكتوب باليد.
        final (_, card) = await preview([
          line(2.5, extra: {'manualPrice': true}),
        ]);
        expect(soldPrice(card), 2.5);
        expect((await preview([line(2.65)], user: cashier)).$1, 403);
      });

      test('طلب معلق من الهاتف يُسعَّر بالقائمة', () async {
        final (status, body) = await call('POST', '/api/m1/pos/holds', body: {
          'globalId': UuidV7.generate(),
          'discount': 0,
          'items': [line(2.5)],
        });
        expect(status, 201, reason: '$body');
        final held = jsonDecode(body['payload_json'] as String) as Map;
        expect(soldPrice(held), 2.8);
      });
    });
  });

  // ── 4. فاتورة A4 بقائمة قناة المحل ────────────────────────────────────────
  group('فاتورة A4', () {
    late int list;

    setUp(() async {
      list = await db.into(db.priceLists).insert(PriceListsCompanion.insert(
          code: 'A4-$seq',
          name: 'محل A4 $seq',
          channel: const Value('pos'),
          branchId: Value(branch)));
      for (final (price, from) in [(2.8, 1.0), (2.2, 3.0)]) {
        await db.into(db.priceListItems).insert(PriceListItemsCompanion.insert(
            priceListId: list,
            productId: shawarma,
            price: price,
            minQuantity: Value(from)));
      }
    });
    tearDown(() async {
      await db.customStatement(
          'DELETE FROM price_list_items WHERE price_list_id = $list');
      await db.customStatement(
          'UPDATE price_lists SET is_active = ${db.sqlBool(false)} '
          'WHERE id = $list');
    });

    test('السعر من القائمة بشريحته وفرع مخزنه', () async {
      final priceOf = await ChannelPriceBook.byWarehouse(db);
      ListedPrice? of(int product, double quantity, int? warehouse) =>
          priceOf(product, quantity: quantity, warehouseId: warehouse);
      final elsewhere = await db.into(db.warehouses).insert(
          WarehousesCompanion.insert(
              name: 'مخزن بلا فرع $seq', branchId: const Value(null)));
      expect(of(shawarma, 1, day.warehouse), (price: 2.8, priceListId: list));
      expect(of(shawarma, 3, day.warehouse), (price: 2.2, priceListId: list));
      expect(of(shawarma, 1, elsewhere), isNull);
      expect(of(fries, 1, day.warehouse), isNull);
    });

    test('بلا pos_price_edit: سعر القائمة مقبول وسعر البطاقة مرفوض، ويُحفظ رقمها',
        () async {
      final role = await db
          .into(db.roles)
          .insert(RolesCompanion.insert(name: 'محاسب A4 $seq'));
      final clerk = await db.createUser(
          username: 'a4_$seq',
          password: 'cert-a4-password-$seq',
          displayName: 'محاسب',
          roleId: role);
      // كما تبنيه `_saveInvoice`: مخزن بلا فرع ولا نوع بيع.
      SaleRequest request(double price, {int? user, int? listId}) =>
          SaleRequest(
            items: [
              alone(shawarma, price).copyWith(priceListId: listId),
            ],
            warehouseId: day.warehouse,
            userId: user ?? clerk,
            paymentMethod: 'cash',
            paidAmount: 3.248,
            taxEnabled: true,
            taxPercent: 16,
          );
      Future<String?> gate(double price) async =>
          (await SalePermissionGate(db).check(request(price)))?.message;
      expect(await gate(2.8), isNull);
      expect(await gate(2.5), contains('pos_price_edit'));

      final result = await day.services
          .read(salesRepositoryProvider)
          .completeSalesTransaction(
              request(2.8, user: day.user, listId: list));
      expect(result.errorMessage, isNull);
      final saved = await db.getSalesInvoiceItems(result.invoiceId!);
      expect((saved.single.unitPrice, saved.single.priceListId), (2.8, list));
      expect(
          _fils((await db.getSalesInvoiceById(result.invoiceId!))!.total), 3248);
    });
  });
}
