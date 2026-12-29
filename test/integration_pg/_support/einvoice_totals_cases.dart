// الفاتورة الإلكترونية تساوي الفاتورة بالفلس: ما يصل البوابة (الحمولة ثم
// المستند ثم الخدمة، ببوابة وهمية) يُقارن بالمحفوظ، ويمرّ بفاحص الأردن.
// الحالات نفسها على SQLite (`test/integration/einvoice_totals_test.dart`)
// وPostgreSQL (`test/integration_pg/einvoice_totals_pg_test.dart`).
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/combo_cart_lines.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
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

int _fils(num v) => (v * 1000).round();

void defineEInvoiceTotalsCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late CertDay day;
  late int branch;
  late int tea, bread, book, meal;
  late List<String> usual;
  var seq = 0;

  setUpAll(() async {
    db = await open();
    day = await CertDay.run(db);
    await db.openShift(day.user, 0);
    branch = (await db.getWarehouseById(day.warehouse))!.branchId!;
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

  Future<int> product(String code, double price,
      {double rate = 16, bool exempt = false, bool stocked = true}) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
        code: 'EI-$code-$seq',
        name: '$code $seq',
        salePrice: Value(price),
        taxRate: Value(rate),
        trackInventory: Value(stocked)));
    if (exempt) {
      await db
          .customStatement('UPDATE products SET tax_exempt = 1 WHERE id = $id');
    }
    if (stocked) {
      await day.buy([
        PurchaseItemParams(
            productId: id,
            quantity: 500,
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
    tea = await product('TEA', 0.333);
    bread = await product('BRD', 1.275, rate: 4);
    book = await product('BOK', 2.75, exempt: true);
    meal = await product('MEAL', 3.5, stocked: false);
    usual = [
      for (final (order, component) in [tea, bread].indexed)
        await db.addComboItem(
            groupId: await db.saveComboGroup(
                productId: meal, name: 'م$order', sortOrder: order),
            componentProductId: component),
    ];
  });

  CartItemEntity line(int productId, double price,
          {double quantity = 1, double rate = 16, double off = 0}) =>
      CartItemEntity(
          productId: productId,
          productName: 'صنف',
          productCode: 'S',
          quantity: quantity,
          unitPrice: price,
          discountPercent: off,
          taxRate: rate);

  Future<List<CartItemEntity>> mealLines() => db.comboCartLines(
      CartItemEntity(
          productId: meal,
          productName: 'وجبة',
          productCode: 'M',
          quantity: 1,
          unitPrice: 3.5,
          taxRate: 16),
      usual,
      newChoice: true);

  /// أسطرُ كلِّ تركيبة: ثلاث نسب (16 و4 ومعفى) وكميّةٌ كسريّة.
  Future<List<CartItemEntity>> mixed(
          {double off = 0, bool withMeal = false}) async =>
      [
        line(tea, 0.333, quantity: 7, off: off),
        line(bread, 1.275, quantity: 0.35, rate: 4),
        line(book, 2.75, off: off),
        if (withMeal) ...await mealLines(),
      ];

  Future<int> sell(List<CartItemEntity> items,
      {double discountPercent = 0,
      bool inclusive = false,
      double deliveryFee = 0}) async {
    final result = await day.services
        .read(salesRepositoryProvider)
        .completeSalesTransaction(SaleRequest(
          items: items,
          warehouseId: day.warehouse,
          userId: day.user,
          paymentMethod: 'cash',
          paidAmount: 100,
          cashAmount: 100,
          cashSafeId: day.till,
          taxEnabled: true,
          taxPercent: 16,
          pricesIncludeTax: inclusive,
          discountPercent: discountPercent,
          deliveryFee: deliveryFee,
          globalId: UuidV7.generate(),
        ));
    expect(result.errorMessage, isNull);
    return result.invoiceId!;
  }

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
    // رمزُ QR يحمل إجماليَّ المستند وضريبتَه بثلاث خانات.
    final qr = base64Decode(result.qrCode!);
    final tags = <int, String>{};
    for (var at = 0; at < qr.length; at += 2 + qr[at + 1]) {
      tags[qr[at]] = utf8.decode(qr.sublist(at + 2, at + 2 + qr[at + 1]));
    }
    expect(_fils(double.parse(tags[4]!)), _fils(body!['totalAmount'] as num));
    expect(_fils(double.parse(tags[5]!)), _fils(body!['totalTax'] as num));
    return body!;
  }

  /// فاحصُ الأردن على السطور المرسلة نفسها، ومستحقُّه بالفلس.
  (String, int) jordan(Map<String, dynamic> doc) {
    JoAmount a(Object? v) => JoAmount.parse((v as num).toStringAsFixed(9));
    final model = JoInvoiceModel(
      id: 'EIN1',
      uuid: '0194a1b2-0000-7000-8000-000000000001',
      icv: 1,
      issuedAt: DateTime.utc(2026, 12, 29),
      taxpayer: JoTaxpayerKind.generalSales,
      kind: JoInvoiceKind.local,
      payment: JoPayment.cash,
      seller: const JoSeller(
          tin: '12345678', registeredName: 'محل', incomeSourceSeq: '1'),
      lines: [
        for (final (i, l) in (doc['lineItems'] as List).cast<Map>().indexed)
          JoLine(
            lineId: i + 1,
            name: l['description'] as String,
            qty: a(l['quantity']),
            unitPriceExTax: a(l['unitPrice']),
            discount: a(l['discount']),
            ratePct: a(l['taxRate']),
            category: l['taxRate'] == 0 ? JoTaxCategory.z : JoTaxCategory.s,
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

  /// المرسلُ يساوي المحفوظ: المجموعُ والضريبةُ وكلُّ سطر، ورسومُ التوصيل خارجه.
  Future<void> matches(int saleId, {String why = ''}) async {
    final sale = (await db.getSalesInvoiceById(saleId))!;
    final goods = _fils(sale.total) - _fils(sale.deliveryFee);
    final tax = _fils(sale.tax);
    final doc = await sent(saleId);
    final lines = (doc['lineItems'] as List).cast<Map>();
    int sum(String key) =>
        lines.fold(0, (s, l) => s + _fils(l[key] as num));
    expect((sum('netAmount'), sum('taxAmount'), sum('totalAmount')),
        (goods - tax, tax, goods),
        reason: 'سطور $why');
    expect(
        (
          _fils(doc['subtotal'] as num),
          _fils(doc['totalTax'] as num),
          _fils(doc['totalAmount'] as num),
        ),
        (goods - tax, tax, goods),
        reason: 'مجاميع $why');
    final saved = [
      for (final i in await db.getSalesInvoiceItems(saleId))
        if (_fils(i.total) != 0) (_fils(i.total), _fils(i.taxAmount)),
    ]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
    final out = [
      for (final l in lines)
        (_fils(l['totalAmount'] as num), _fils(l['taxAmount'] as num)),
    ]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
    expect(out, saved, reason: 'كل سطر $why');
    expect(jordan(doc), ('', goods), reason: 'فاحص الأردن $why');
  }

  test('أسعار شاملة: بيعة 1.000 تُرسل 1.000 لا 1.160', () async {
    final sale = await sell([line(tea, 1)], inclusive: true);
    final doc = await sent(sale);
    expect((
      _fils(doc['subtotal'] as num),
      _fils(doc['totalTax'] as num),
      _fils(doc['totalAmount'] as num),
    ), (862, 138, 1000));
    await matches(sale);
  });

  test('خصم فاتورة 10% على 10.000: يُرسل 10.440 لا 11.600', () async {
    final sale =
        await sell([line(tea, 2.5, quantity: 4)], discountPercent: 10);
    final doc = await sent(sale);
    expect(_fils(doc['totalAmount'] as num), 10440);
    await matches(sale);
  });

  test('كل التركيبات: شامل × خصم فاتورة × خصم سطر × وجبة، بثلاث نسب', () async {
    var cases = 0;
    for (final inclusive in [false, true]) {
      for (final discount in [0.0, 7.5]) {
        for (final off in [0.0, 15.0]) {
          for (final withMeal in [false, true]) {
            await matches(
                await sell(await mixed(off: off, withMeal: withMeal),
                    discountPercent: discount, inclusive: inclusive),
                why: 'شامل=$inclusive فاتورة=$discount سطر=$off '
                    'وجبة=$withMeal');
            cases++;
          }
        }
      }
    }
    expect(cases, 16);
  });

  test('رسوم التوصيل خارج السطور: المرسل إجمالي الفاتورة ناقص الرسوم', () async {
    final sale = await sell(await mixed(), deliveryFee: 1.5);
    await matches(sale);
  });

  test('سطر مجاني بسعر صفر لا يُرسل، والمجموع كالفاتورة', () async {
    final gift = await product('GFT', 0, stocked: false);
    final sale = await sell([line(tea, 1), line(gift, 0)]);
    expect((await sent(sale))['lineItems'], hasLength(1));
    await matches(sale);
  });

  for (final inclusive in [false, true]) {
    test('إشعار دائن لبيعةٍ بخصمَين (شامل=$inclusive): يساوي مستندَ المرتجع',
        () async {
      final sale = await sell(await mixed(off: 15),
          discountPercent: 7.5, inclusive: inclusive);
      final res = await ApiHandler(db).buildRouter().call(Request(
            'POST',
            Uri.parse('http://lan.test/api/m1/pos/returns'),
            body: jsonEncode({
              'globalId': UuidV7.generate(),
              'originalInvoiceId': sale,
              'reason': 'اختبار',
              'paymentMethod': 'cash',
              'items': [
                for (final l in await db.getSalesInvoiceItems(sale))
                  {'id': l.id, 'quantity': l.quantity},
              ],
            }),
            headers: {'content-type': 'application/json'},
            context: {
              'lanDeviceKind': 'pos',
              'lanDeviceBranchId': branch,
              ApiUserCtx.userIdKey: day.user,
            },
          ));
      final text = await res.readAsString();
      expect(res.statusCode, 200, reason: text);
      await matches((jsonDecode(text) as Map)['serverId'] as int);
    });
  }

  // مسارُ الخادم يحفظ **نسبة** خصم السطر في عمود `discount` لا مبلغَه.
  for (final inclusive in [false, true]) {
    test('بيع الهاتف بخصم سطر 10% (شامل=$inclusive): المجموع كالفاتورة',
        () async {
      await db.setSetting('prices_include_tax', '$inclusive');
      addTearDown(() => db.setSetting('prices_include_tax', 'false'));
      Future<Map<String, dynamic>> post(Map<String, dynamic> body) async {
        final res = await ApiHandler(db).buildRouter().call(Request(
              'POST',
              Uri.parse('http://lan.test/api/m1/pos/sales'),
              body: jsonEncode(body),
              headers: {'content-type': 'application/json'},
              context: {
                'lanDeviceKind': 'pos',
                'lanDeviceBranchId': branch,
                ApiUserCtx.userIdKey: day.user,
              },
            ));
        final text = await res.readAsString();
        expect(res.statusCode, 200, reason: text);
        return Map<String, dynamic>.from(jsonDecode(text) as Map);
      }

      final shown = await post({
        'dryRun': true,
        'globalId': UuidV7.generate(),
        'subtotal': 0,
        'discount': 0,
        'tax': 0,
        'total': 0,
        'paid': 0,
        'paymentMethod': 'cash',
        'items': [
          {
            'productId': tea,
            'quantity': 6.0,
            'unitPrice': 0.333,
            'discount': 10.0,
            'taxRate': 16.0,
            'quantityInBase': 1.0,
          },
        ],
      });
      final body = await post({
        ...shown,
        'globalId': UuidV7.generate(),
        'paid': shown['total'],
        'paymentMethod': 'cash',
        'cashAmount': shown['total'],
        'cashSafeId': day.till,
      });
      await matches(body['serverId'] as int);
    });
  }
}
