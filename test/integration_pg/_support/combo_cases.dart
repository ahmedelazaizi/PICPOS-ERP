// الكومبو (مخطط 203 · الأثر 4-ج): الحالاتُ نفسُها على SQLite
// (`test/integration/combo_test.dart`) وPostgreSQL
// (`test/integration_pg/combo_pg_test.dart`).
//
// وجبةٌ بـ3.500: شاورما (مفرق 2.500)، بطاطا (1.000)، مشروب (0.500؛ بديلُه عصيرٌ
// +0.300). الضريبةُ 16% مضافة. الأرقامُ بالدينار.
import 'dart:convert';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/combo_cart_lines.dart';
import 'package:picpos_erp/data/repositories/sale_permission_gate.dart';
import 'package:picpos_erp/data/repositories/sales_sync_items.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';

import '../../support/cert/cert_check.dart';
import '../../support/cert/cert_day.dart';
import '../../support/cert/cert_drift_db.dart';

int _fils(num v) => (v * 1000).round();

void defineComboCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late CertDay day;
  late DriftCertDb cert;
  late int meal, shawarma, fries, drink, juice;
  late String shawarmaItem, friesItem, drinkItem, juiceItem;
  var seq = 0;

  setUpAll(() async {
    db = await open();
    cert = DriftCertDb(db);
    day = await CertDay.run(db);
    await db.openShift(day.user, 0);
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

  setUp(() async {
    seq++;
    shawarma = await product('SHW', 2.5);
    fries = await product('FRS', 1);
    drink = await product('DRK', 0.5);
    juice = await product('JCE', 0.5);
    meal = await product('MEAL', 3.5, stocked: false);
    Future<int> group(String name, int order) => db.saveComboGroup(
        productId: meal, name: name, sortOrder: order);
    shawarmaItem = await db.addComboItem(
        groupId: await group('الرئيسي', 0), componentProductId: shawarma);
    friesItem = await db.addComboItem(
        groupId: await group('الجانبي', 1), componentProductId: fries);
    final drinks = await group('المشروب', 2);
    drinkItem = await db.addComboItem(
        groupId: drinks, componentProductId: drink);
    juiceItem = await db.addComboItem(
        groupId: drinks,
        componentProductId: juice,
        extraPrice: 0.3,
        sortOrder: 1);
  });

  List<String> usual() => [shawarmaItem, friesItem, drinkItem];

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

  Future<int> sell(List<CartItemEntity> items,
      {required double pay, double discountPercent = 0}) async {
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
          discountPercent: discountPercent,
          globalId: UuidV7.generate(),
        ));
    expect(result.errorMessage, isNull);
    return result.invoiceId!;
  }

  /// (الإجمالي، الضريبة، الخصم) بالفلس.
  Future<(int, int, int)> header(int invoice) async {
    final i = (await db.getSalesInvoiceById(invoice))!;
    return (_fils(i.total), _fils(i.tax), _fils(i.discount));
  }

  /// (الصنف، الكمية، صافي السطر) لكلِّ سطرٍ بالترتيب.
  Future<List<(int, double, int)>> lines(int invoice) async => [
        for (final l in (await db.getSalesInvoiceItems(invoice))
          ..sort((a, b) => a.id.compareTo(b.id)))
          (l.productId, l.quantity, _fils(l.total - l.taxAmount)),
      ];

  Future<double> stock(int product) async => ((await cert.select(
              'SELECT COALESCE(SUM(quantity), 0) AS n FROM inventory_balances '
              'WHERE product_id = $product'))
          .single['n']! as num)
      .toDouble();

  Future<List<double>> shelves() async => [
        for (final p in [shawarma, fries, drink, juice]) await stock(p)
      ];

  Future<void> invariantsHold() async {
    final report = await certifyReport(cert, only: {'C02', 'C07', 'C08'});
    expect([for (final v in report.violations) '$v'], isEmpty);
    final unbalanced = await cert.select(
        'SELECT entry_id AS id FROM journal_entry_lines GROUP BY entry_id '
        'HAVING ABS(SUM(debit) - SUM(credit)) > 0.0005');
    expect(unbalanced, isEmpty);
  }

  /// يرتجع [quantities] (صنف ← كمية) من الفاتورة، ويرجع ما رُدّ بالفلس.
  Future<int> giveBack(int invoiceId, Map<int, double> quantities) async {
    final items = await db.getSalesInvoiceItems(invoiceId);
    final chosen = {
      for (final i in items)
        if (quantities.containsKey(i.productId)) i.id: quantities[i.productId]!,
    };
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
    Future<double> paidOut() async => ((await cert.select(
                'SELECT COALESCE(SUM(ABS(amount)), 0) AS n FROM '
                "safe_transactions WHERE reference_type = 'sales_return'"))
            .single['n']! as num)
        .toDouble();
    final before = await paidOut();
    expect(
        await day.services.read(returnsRepositoryProvider).processSalesReturn(
              invoice: (await db.getSalesInvoiceById(invoiceId))!,
              returnQuantities: chosen,
              productCache: cache,
              reason: 'اختبار',
              userId: day.user,
              userName: 'cert',
            ),
        isTrue);
    return _fils(await paidOut() - before);
  }

  test('الوجبة 3.500: الأب بصفر، والحصص 2.188 و0.875 و0.437، والإجمالي 4.060',
      () async {
    final before = await shelves();
    final sale = await sell(await cart(usual()), pay: 4.06);
    expect(await header(sale), (4060, 560, 0));
    expect(await lines(sale), [
      (meal, 1.0, 0),
      (shawarma, 1.0, 2188),
      (fries, 1.0, 875),
      (drink, 1.0, 437),
    ]);
    final saved = await db.getSalesInvoiceItems(sale);
    final parent = saved.firstWhere((l) => l.productId == meal);
    expect((parent.total, parent.parentLineGlobalId), (0.0, null));
    expect([
      for (final l in saved)
        if (l.productId != meal) l.parentLineGlobalId,
    ], List.filled(3, parent.globalId));
    expect([
      for (final c in (jsonDecode(parent.configJson!) as Map)['combo'] as List)
        (c as Map)['i'],
    ], usual());
    final after = await shelves();
    expect([for (var i = 0; i < 4; i++) before[i] - after[i]], [1, 1, 1, 0]);
    expect(
        await cert.select(
            'SELECT id FROM stock_movements WHERE product_id = $meal'),
        isEmpty);
    await invariantsHold();
  });

  test('بديل العصير: حصّته 0.737 والإجمالي 4.408', () async {
    final sale = await sell(
        await cart([shawarmaItem, friesItem, juiceItem], price: 3.8),
        pay: 4.408);
    expect(await header(sale), (4408, 608, 0));
    expect([for (final l in await lines(sale)) l.$3], [0, 2188, 875, 737]);
  });

  test('المشروب معفى: الضريبة 0.490 والإجمالي 3.990', () async {
    await db.customStatement(
        'UPDATE products SET tax_exempt = 1 WHERE id = $drink');
    final sale = await sell(await cart(usual()), pay: 3.99);
    expect(await header(sale), (3990, 490, 0));
  });

  test('وجبتان: 4.376 + 1.750 + 0.874 = 7.000', () async {
    final sale = await sell(await cart(usual(), meals: 2), pay: 8.12);
    expect(await header(sale), (8120, 1120, 0));
    expect(await lines(sale), [
      (meal, 2.0, 0),
      (shawarma, 2.0, 4376),
      (fries, 2.0, 1750),
      (drink, 2.0, 874),
    ]);
  });

  test('خصم فاتورة 10%: 0.350 والضريبة 0.504 والإجمالي 3.654', () async {
    final sale = await sell(await cart(usual()),
        pay: 3.654, discountPercent: 10);
    expect(await header(sale), (3654, 504, 350));
  });

  test('مرتجع الوجبة كاملة 4.060 وتعود المكوّنات الثلاثة', () async {
    final before = await shelves();
    final sale = await sell(await cart(usual()), pay: 4.06);
    expect(
        await giveBack(sale, {meal: 1, shawarma: 1, fries: 1, drink: 1}), 4060);
    expect(await shelves(), before);
    await invariantsHold();
  });

  test('مرتجع المشروب وحده 0.507، ثم الباقي 3.553', () async {
    final before = await shelves();
    final sale = await sell(await cart(usual()), pay: 4.06);
    expect(await giveBack(sale, {drink: 1}), 507);
    expect((await shelves())[2], before[2]);
    expect(await giveBack(sale, {shawarma: 1, fries: 1}), 3553);
    expect(await shelves(), before);
    await invariantsHold();
  });

  test('مكوّنٌ بكميّة 2: نصيبُه صحيحٌ بالفلس على مرتجع أيِّ وجبة', () async {
    final group = await db.saveComboGroup(
        productId: meal, name: 'حلوى', minSelect: 0, sortOrder: 3);
    final sweet = await product('SWT', 0.25);
    final item = await db.addComboItem(
        groupId: group, componentProductId: sweet, quantity: 2);
    final before = await stock(sweet);
    final sale =
        await sell(await cart([...usual(), item], meals: 3), pay: 12.18);
    expect(before - await stock(sweet), 6);
    final share = (await lines(sale)).last.$3; // ثلاث وجبات
    expect(share % 3, 0);
    final one = await giveBack(sale, {sweet: 1});
    expect(await stock(sweet), before - 4);
    expect(one, share ~/ 3 + _fils(share / 3000 * 0.16));
  });

  // ح7: بطاقةُ الوجبة عليها تكلفة 2.000، ومكوّناتُها تكلّف 2.000.
  test('تكلفةُ الوجبة تكلفةُ مكوّناتها وحدها: 2.000 لا 4.000', () async {
    await db.customStatement(
        'UPDATE products SET cost_price = 2 WHERE id = $meal');
    final code = await db.getMappedAccountCode(
        'cogs', AccountingDao.accountPurposes['cogs']!);
    Future<double> cogs() async => ((await cert.select(
                'SELECT COALESCE(SUM(l.debit - l.credit), 0) AS n FROM '
                'journal_entry_lines l JOIN accounts a ON a.id = l.account_id '
                "WHERE a.code = '$code'"))
            .single['n']! as num)
        .toDouble();
    final before = await cogs();
    final sale = await sell(await cart(usual()), pay: 4.06);
    expect(_fils(await cogs() - before), 2000);
    expect([
      for (final l in await db.getSalesInvoiceItems(sale))
        if (l.productId == meal) l.costPrice,
    ], [0.0]);
    await invariantsHold();
  });

  group('جهازٌ على الرئيسي', () {
    /// حمولةُ بيعٍ كما يبنيها الكاشير الفرعي.
    Future<(int, Map<String, dynamic>)> send(List<CartItemEntity> items,
        {Map<String, dynamic> Function(int, Map<String, dynamic>)? tamper,
        String saleType = 'default',
        int? user,
        DateTime? at,
        Map<String, dynamic>? exchangeOf}) async {
      final gid = UuidV7.generate();
      final nets = [
        for (final i in items) _fils(i.quantity * i.effectivePrice) / 1000
      ];
      final taxes = [for (final n in nets) _fils(n * 0.16) / 1000];
      final subtotal = _fils(nets.fold<double>(0, (s, v) => s + v)) / 1000;
      final tax = _fils(taxes.fold<double>(0, (s, v) => s + v)) / 1000;
      final sync = await buildPosSyncItems(db, items,
          nets: nets,
          taxes: taxes,
          rates: List.filled(items.length, 16),
          invoiceGid: gid);
      final sale = {
            'globalId': gid,
            'invoiceNumber': 'DEV-$gid',
            'warehouseId': day.warehouse,
            'userId': user ?? day.user,
            'saleType': saleType,
            'invoiceDate': ?at?.toIso8601String(),
            'subtotal': subtotal,
            'discount': 0,
            'tax': tax,
            'total': _fils(subtotal + tax) / 1000,
            'paid': _fils(subtotal + tax) / 1000,
            'paymentMethod': 'cash',
            'cashAmount': _fils(subtotal + tax) / 1000,
            'cashSafeId': day.till,
            'items': [
              for (final (i, item) in sync.indexed)
                tamper == null ? item.toJson() : tamper(i, item.toJson()),
            ],
          };
      final api = ApiSalesHandler(db, {});
      final route = exchangeOf == null ? api.postSale : api.postSalesExchange;
      final response = await route(Request(
          'POST', Uri.parse('http://localhost/api/sales'),
          body: jsonEncode(
              exchangeOf == null ? sale : {...exchangeOf, 'sale': sale}),
          headers: {'content-type': 'application/json'},
          context: {ApiUserCtx.userIdKey: user ?? day.user}));
      return (
        response.statusCode,
        Map<String, dynamic>.from(
            jsonDecode(await response.readAsString()) as Map)
      );
    }

    Future<int> invoices() async => ((await cert.select(
                'SELECT COUNT(*) AS n FROM sales_invoices'))
            .single['n']! as num)
        .toInt();

    test('وجبةٌ صحيحة تُحفظ بأسطرها مربوطةً وتخصم مكوّناتها', () async {
      final before = await shelves();
      final count = await invoices();
      final (status, body) = await send(await cart(usual(), meals: 2));
      expect(status, 200, reason: '$body');
      expect(await invoices(), count + 1);
      final after = await shelves();
      expect([for (var i = 0; i < 4; i++) before[i] - after[i]], [2, 2, 2, 0]);
    });

    test('هاتفٌ لا يعرف الكومبو: 422 item_needs_upgrade وصفر فواتير', () async {
      final count = await invoices();
      final (status, body) = await send([
        CartItemEntity(
            productId: meal,
            productName: 'وجبة',
            productCode: 'M',
            quantity: 1,
            unitPrice: 3.5,
            taxRate: 16),
      ]);
      expect((status, body['code']), (422, 'item_needs_upgrade'),
          reason: '$body');
      expect(await invoices(), count);
    });

    test('حصصٌ يرسلها الجهاز مخالفة: 422 ولا حركة', () async {
      final count = await invoices();
      final before = await shelves();
      // المجموعُ 3.500 نفسُه بتوزيعٍ آخر.
      const forged = [0.0, 2.0, 1.063, 0.437];
      final (status, body) = await send(await cart(usual()),
          tamper: (i, line) => i == 0
              ? line
              : {
                  ...line,
                  'unitPrice': forged[i],
                  'taxAmount': _fils(forged[i] * 0.16) / 1000,
                  'total': (_fils(forged[i]) + _fils(forged[i] * 0.16)) / 1000,
                });
      expect((status, body['code']), (422, 'combo_mismatch'), reason: '$body');
      expect(await invoices(), count);
      expect(await shelves(), before);
    });

    test('مكوّنٌ مُسقَط أو سطرٌ يدّعي أنه مكوّن: مرفوض', () async {
      final count = await invoices();
      final whole = await cart(usual());
      final short = [...whole]..removeLast();
      expect((await send(short)).$2['code'], 'combo_mismatch');
      // سطرٌ عاديٌّ بسعرٍ زهيد ملحَقٌ بالوجبة.
      final (status, body) = await send(
          [...whole, whole.last.copyWith(unitPrice: 0.001)]);
      expect((status, body['code']), (422, 'combo_mismatch'), reason: '$body');
      expect(await invoices(), count);
    });

    Future<int> cashier() async {
      final role = await db
          .into(db.roles)
          .insert(RolesCompanion.insert(name: 'كاشير $seq'));
      final sell = await (db.select(db.permissions)
            ..where((p) => p.code.equals('sales_create')))
          .getSingle();
      await db.addPermissionToRole(role, sell.id);
      return db.createUser(
          username: 'combo_cashier_$seq',
          password: 'cert-cashier-password-$seq',
          displayName: 'كاشير',
          roleId: role);
    }

    test('وجبةٌ على قائمة القناة: 3.200 بلا صلاحية ومعها رقمُ القائمة، والبديل '
        '3.500، وسعرُ البطاقة وحدَه مرفوض', () async {
      final user = await cashier();
      final list = await db.into(db.priceLists).insert(
          PriceListsCompanion.insert(
              code: 'DLV-$seq',
              name: 'توصيل $seq',
              channel: const Value('delivery')));
      addTearDown(() async {
        await db.customStatement(
            'DELETE FROM price_list_items WHERE price_list_id = $list');
        await db.customStatement('DELETE FROM price_lists WHERE id = $list');
      });
      for (final (id, price) in [(meal, 3.2), (shawarma, 9.0)]) {
        await db.into(db.priceListItems).insert(PriceListItemsCompanion.insert(
            priceListId: list, productId: id, price: price));
      }
      final withJuice = [shawarmaItem, friesItem, juiceItem];
      Future<String?> gate(List<CartItemEntity> items) async =>
          (await SalePermissionGate(db).check(SaleRequest(
                  items: items,
                  warehouseId: day.warehouse,
                  userId: user,
                  paymentMethod: 'cash',
                  paidAmount: 1,
                  saleType: 'delivery')))
              ?.message;
      expect(await gate(await cart(usual(), price: 3.2)), isNull);
      expect(await gate(await cart(withJuice, price: 3.5)), isNull);
      expect(await gate(await cart(withJuice, price: 3.2)),
          contains('pos_price_edit'));
      expect(await gate(await cart(usual(), price: 3.5)),
          contains('pos_price_edit'));

      final (status, body) = await send(await cart(withJuice, price: 3.5),
          saleType: 'delivery', user: user);
      expect(status, 200, reason: '$body');
      final saved = await db.getSalesInvoiceItems(body['serverId'] as int);
      expect({for (final l in saved) l.productId: l.priceListId},
          {meal: list, shawarma: null, fries: null, juice: null});
      final (denied, why) = await send(await cart(usual(), price: 3.5),
          saleType: 'delivery', user: user);
      expect(denied, 403, reason: '$why');
    });

    // م4: بيعت والجهازُ بلا شبكة، ثم تغيّر شيءٌ على الرئيسي قبل وصولها.
    group('وجبةٌ أوفلاين', () {
      late DateTime soldAt;

      // التعريفُ أقدمُ من البيع والتغييرُ بعده، والختمُ بالثانية: لا يُصدَّق
      // الجهازُ إلا فيما عُدِّل بعد البيع.
      setUp(() async {
        const second = Duration(milliseconds: 1100);
        await Future<void>.delayed(second);
        soldAt = DateTime.now();
        await Future<void>.delayed(second);
      });
      Future<void> reprice(int product, double price) async {
        final p = (await db.getProductById(product))!;
        await db.updateProduct(p.copyWith(salePrice: price),
            changedBy: day.user);
      }

      Future<List<Map<String, Object?>>> reviews(int sale) => cert.select(
          'SELECT resolution, reason, client_payload FROM sync_conflict_log '
          "WHERE table_name = 'sales_invoices' AND record_id = '$sale'");

      /// تصل [items] الآن وقد بيعت عند [soldAt]: مقبولةٌ بحصصها، وللمراجعة.
      Future<void> acceptedForReview(List<CartItemEntity> items,
          {required List<int> shares, required int user}) async {
        final before = await shelves();
        final (status, body) = await send(items, at: soldAt, user: user);
        expect(status, 200, reason: '$body');
        final sale = body['serverId'] as int;
        expect([for (final l in await lines(sale)) l.$3], [0, ...shares]);
        expect((await header(sale)).$1, _fils(shares.reduce((a, b) => a + b) * 1.16) ~/ 1000);
        expect(await shelves(), isNot(before));
        final review = (await reviews(sale)).single;
        expect(review['resolution'], 'pending_review');
        expect('${review['reason']}', contains('MEAL'));
        await invariantsHold();
      }

      test('الشاورما من 2.500 إلى 3.000: تُقبل بحصّتها 2.188 وتُراجَع، والبيعُ '
          'الجديد بالقديم مرفوض', () async {
        final user = await cashier();
        final items = await cart(usual());
        await reprice(shawarma, 3);
        await acceptedForReview(items, shares: [2188, 875, 437], user: user);
        final (status, body) = await send(items, user: user);
        expect((status, body['code']), (422, 'combo_mismatch'),
            reason: '$body');
        // وحصّةُ اليوم 2.333 من السلّة الجديدة، بلا مراجعة.
        final (now, fresh) = await send(await cart(usual()), user: user);
        expect(now, 200, reason: '$fresh');
        expect((await lines(fresh['serverId'] as int))[1].$3, 2333);
        expect(await reviews(fresh['serverId'] as int), isEmpty);
      });

      test('سعرُ الوجبة والمكوّن معاً: تُقبل بـ3.500', () async {
        final user = await cashier();
        final items = await cart(usual());
        await reprice(shawarma, 3);
        await reprice(meal, 4);
        await acceptedForReview(items, shares: [2188, 875, 437], user: user);
      });

      // ن5: شقُّ البيع في الاستبدال بوقت بيعه كأيّ بيع.
      test('بديلاً في استبدال: تُقبل بحصصها 2.188 ووقتها، وتُراجَع', () async {
        final original = await sell([
          CartItemEntity(
              productId: fries,
              productName: 'بطاطا',
              productCode: 'F',
              quantity: 1,
              unitPrice: 1,
              taxRate: 16),
        ], pay: 1.16);
        final items = await cart(usual());
        await reprice(shawarma, 3);
        final (status, body) = await send(items, at: soldAt, exchangeOf: {
          'exchangeKey': UuidV7.generate(),
          'originalInvoiceId': original,
          'returnLegs': [
            {
              'globalId': UuidV7.generate(),
              'warehouseId': day.warehouse,
              'userId': day.user,
              'subtotal': 1,
              'tax': 0.16,
              'total': 1.16,
              'paid': 1.16,
              'paymentMethod': 'cash',
              'items': [
                {
                  'productId': fries,
                  'quantity': 1,
                  'unitPrice': 1,
                  'taxRate': 16,
                  'taxAmount': 0.16,
                  'total': 1.16,
                },
              ],
            },
          ],
        });
        expect(status, 200, reason: '$body');
        final sale = body['serverId'] as int;
        expect([for (final l in await lines(sale)) l.$3], [0, 2188, 875, 437]);
        expect(
            (await db.getSalesInvoiceById(sale))!
                .invoiceDate
                .difference(soldAt)
                .inSeconds,
            0);
        expect((await reviews(sale)).single['resolution'], 'pending_review');
        await invariantsHold();
      });

      test('إضافةُ البديل من 0.300 إلى 0.500: تُقبل بما بيعت به', () async {
        final user = await cashier();
        final items =
            await cart([shawarmaItem, friesItem, juiceItem], price: 3.8);
        final row = await (db.select(db.comboItems)
              ..where((i) => i.globalId.equals(juiceItem)))
            .getSingle();
        await db.updateComboItem(row.id, extraPrice: 0.5);
        await acceptedForReview(items, shares: [2188, 875, 737], user: user);
      });

      test('حدودُ المجموعة وكميّةُ المكوّن وحذفُ البند: تُقبل بما بيعت به',
          () async {
        final user = await cashier();
        final items = await cart(usual());
        final group = await (db.select(db.comboGroups)
              ..where((g) => g.productId.equals(meal) & g.name.equals('الجانبي')))
            .getSingle();
        await db.updateComboGroup(group.id,
            name: group.name, minSelect: 2, maxSelect: 2);
        final row = await (db.select(db.comboItems)
              ..where((i) => i.globalId.equals(friesItem)))
            .getSingle();
        await db.updateComboItem(row.id, quantity: 2);
        await db.deleteComboItem(row.id);
        await acceptedForReview(items, shares: [2188, 875, 437], user: user);
      });

      test('حصصٌ لم تكن في أيّ وقت: 422 ولو أُرِّخت قبل التغيير', () async {
        final items = await cart(usual());
        await reprice(shawarma, 3);
        final count = await invoices();
        const forged = [0.0, 2.0, 1.063, 0.437];
        final (status, body) = await send(items,
            at: soldAt,
            tamper: (i, line) => i == 0
                ? line
                : {
                    ...line,
                    'unitPrice': forged[i],
                    'taxAmount': _fils(forged[i] * 0.16) / 1000,
                    'total':
                        (_fils(forged[i]) + _fils(forged[i] * 0.16)) / 1000,
                  });
        expect((status, body['code']), (422, 'combo_mismatch'),
            reason: '$body');
        // وعُشرُ شاورما لبندٍ لم يُعدَّل، ولو قال التكوينُ إنه كذلك.
        final (short, why) = await send(items,
            at: soldAt,
            tamper: (i, line) => i == 0
                ? {
                    ...line,
                    'config': (line['config'] as String)
                        .replaceFirst('"q":1.0', '"q":0.1'),
                  }
                : {...line, if (i == 1) 'quantityInBase': 0.1});
        expect((short, why['code']), (422, 'combo_mismatch'), reason: '$why');
        expect(await invoices(), count);
      });
    });
    test('سعرُ وجبةٍ دون سعرها بلا صلاحية تعديل السعر: 403', () async {
      final user = await cashier();
      final request = SaleRequest(
          items: await cart(usual(), price: 1),
          warehouseId: day.warehouse,
          userId: user,
          paymentMethod: 'cash',
          paidAmount: 1.16,
          taxEnabled: true,
          taxPercent: 16,
          cashOutsideDrawer: true);
      final refused = await day.services
          .read(salesRepositoryProvider)
          .completeSalesTransaction(request);
      expect(refused.errorMessage, contains('pos_price_edit'));
    });
  });
}
