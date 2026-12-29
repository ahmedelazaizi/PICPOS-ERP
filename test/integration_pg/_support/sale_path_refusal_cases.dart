// مراجعة إصلاحات int45 (2026-12-29): ن1 (الرئيسي) ون4 ون5 ون8 بأرقامها، على
// SQLite (`test/integration/sale_path_refusal_test.dart`) وPostgreSQL
// (`test/integration_pg/sale_path_refusal_pg_test.dart`).
//
// الطلباتُ تمرّ بميدلوير الأخطاء نفسِه الذي أمام الأجهزة: ما يُقرأ هنا هو ما يصل
// الجهاز. الأرقامُ بالدينار، بلا ضريبة.
import 'dart:convert';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/daos/sales_return_value_cap.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_errors.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:shelf/shelf.dart';

import '../../support/cert/cert_day.dart';

typedef _Reply = (int status, Map<String, dynamic> body);

int _fils(num v) => (v * 1000).round();

void defineSalePathRefusalCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late CertDay day;
  late ApiSalesHandler sales;
  late ApiPurchaseHandler purchases;
  late int cashier, dish, shelfItem;
  var seq = 0;

  setUpAll(() async {
    db = await open();
    day = await CertDay.run(db);
    await db.openShift(day.user, 0);
    await db.setSetting('credit_limit_policy', 'block');
    await db.setSetting('pos_default_tax_rate', '0');
    await db.setSetting('invoice_edit_policy', 'open');
    await db.setSetting('enable_negative_sales', 'false');
    AuditLog.configure(ActivityLogger(db));
    sales = ApiSalesHandler(db, {});
    purchases = ApiPurchaseHandler(db, {});

    // كاشيرٌ بلا تجاوز حدّ الائتمان.
    final role = await db
        .into(db.roles)
        .insert(RolesCompanion.insert(name: 'كاشير بلا تجاوز'));
    final ids = {
      for (final p in await db.select(db.permissions).get()) p.code: p.id,
    };
    for (final code in [
      PermissionCodes.salesCreate,
      PermissionCodes.salesReturnCreate,
      PermissionCodes.posPaymentCredit,
    ]) {
      await db.addPermissionToRole(role, ids[code]!);
    }
    cashier = await db.createUser(
        username: 'sale_path_cashier',
        password: 'only-sale-path-password',
        displayName: 'كاشير',
        roleId: role);

    Future<int> product(String code, double price, double onShelf) async {
      final id = await db.insertProduct(ProductsCompanion.insert(
          code: code,
          name: code,
          salePrice: Value(price),
          costPrice: const Value(3),
          trackInventory: const Value(true)));
      await db.adjustStock(
          productId: id,
          warehouseId: day.warehouse,
          quantity: onShelf,
          type: 'purchase',
          unitCost: 3);
      return id;
    }

    dish = await product('SP-DISH', 5, 1000);
    shelfItem = await product('SP-TWO', 60, 2);
  });
  tearDownAll(() async {
    day.dispose();
    await close();
  });
  setUp(() => seq++);

  Future<_Reply> send(
    Future<Response> Function(Request) route,
    Map<String, dynamic> body, {
    int? as,
    bool queued = false,
  }) async {
    final wire = const Pipeline()
        .addMiddleware(ApiErrors.middleware())
        .addHandler(route);
    final r = await wire(Request('POST', Uri.parse('http://localhost/api/x'),
        body: jsonEncode(body),
        headers: {
          'content-type': 'application/json',
          if (queued) 'x-idempotency-key': UuidV7.generate(),
        },
        context: {ApiUserCtx.userIdKey: as ?? day.user}));
    final text = await r.readAsString();
    return (r.statusCode, Map<String, dynamic>.from(jsonDecode(text) as Map));
  }

  /// سطرُ [quantity] من [product]؛ [discount] نسبةٌ مئوية كما يرسلها الكاشير.
  Map<String, dynamic> line(int product, double quantity, double price,
          {double discount = 0, double? total}) =>
      {
        'productId': product,
        'quantity': quantity,
        'unitPrice': price,
        'discount': discount,
        'taxRate': 0,
        'taxAmount': 0,
        'total': total ??
            _fils(quantity * price * (1 - discount / 100)) / 1000,
        'quantityInBase': 1,
      };

  Map<String, dynamic> document(
      List<Map<String, dynamic>> items, double subtotal, double total,
      [Map<String, Object?> more = const {}]) {
    final gid = UuidV7.generate();
    return {
      'globalId': gid,
      'invoiceNumber': 'SP-$gid',
      'warehouseId': day.warehouse,
      'userId': day.user,
      'subtotal': subtotal,
      'discount': _fils(subtotal - total) / 1000,
      'tax': 0,
      'total': total,
      'paid': total,
      'paymentMethod': 'cash',
      'cashSafeId': day.till,
      'items': items,
      ...more,
    };
  }

  Future<SalesInvoiceData> sold(Map<String, dynamic> body) async {
    final (status, reply) = await send(sales.postSale, body);
    expect(status, 200, reason: '$reply');
    return (await db.getSalesInvoiceById(reply['serverId'] as int))!;
  }

  Future<SalesInvoiceData> invoice(int id) async =>
      (await db.getSalesInvoiceById(id))!;

  Future<int> invoices() async =>
      (await db.select(db.salesInvoices).get()).length;

  Future<double> stock(int product) async =>
      (await db.getProductById(product))!.currentStock;

  Future<void> balanced() async {
    final rows = await db
        .customSelect(
            'SELECT entry_id FROM journal_entry_lines GROUP BY entry_id '
            'HAVING ABS(SUM(debit) - SUM(credit)) > 0.0005')
        .get();
    expect(rows, isEmpty);
  }

  /// ما يبنيه جهازٌ لم يُحدَّث لمرتجع [quantity] من سطرٍ بيع منه [soldQuantity]
  /// بخصم [percent]%: النسبةُ مطروحةٌ من الإجمالي كأنها مبلغ.
  Map<String, dynamic> oldDeviceReturn(SalesInvoiceData original,
      {required double quantity,
      required double soldQuantity,
      required double refund,
      double price = 5,
      double percent = 10}) {
    final asAmount = percent * (quantity / soldQuantity);
    return {
      ...document([
        line(dish, quantity, price,
            discount: asAmount, total: quantity * price - asAmount),
      ], quantity * price, refund),
      'discount': 0.0,
      'originalInvoiceId': original.id,
      'originalInvoiceGlobalId': original.globalId,
    };
  }

  group('ن1: مرتجعُ سطرٍ عليه خصم % من جهازٍ لم يُحدَّث', () {
    test('5.000 بخصم 10%: السطرُ يصل −5.000، ويُقبل ويُحفظ 4.500', () async {
      final shelf = await stock(dish);
      final original =
          await sold(document([line(dish, 1, 5, discount: 10)], 5, 4.5));
      final payload = oldDeviceReturn(original,
          quantity: 1, soldQuantity: 1, refund: 4.5);
      expect((payload['items'] as List).single['total'], -5.0);
      final (status, body) = await send(sales.postSalesReturn, payload);
      expect(status, 200, reason: '$body');
      final back = await invoice(body['serverId'] as int);
      expect((back.total, back.paid), (4.5, 4.5));
      final item = (await db.getSalesInvoiceItems(back.id)).single;
      expect((item.total, item.discount), (4.5, 10.0));
      expect(await stock(dish), shelf);
      await balanced();
    });

    test('واحدةٌ من ثلاثٍ بـ13.500: السطرُ يصل 1.667 ويُحفظ 4.500', () async {
      final original =
          await sold(document([line(dish, 3, 5, discount: 10)], 15, 13.5));
      final (status, body) = await send(
          sales.postSalesReturn,
          oldDeviceReturn(original,
              quantity: 1, soldQuantity: 3, refund: 4.5));
      expect(status, 200, reason: '$body');
      final item =
          (await db.getSalesInvoiceItems(body['serverId'] as int)).single;
      expect((item.total, item.discount), (4.5, 10.0));
    });

    test('شقُّ مردود الاستبدال كذلك', () async {
      final original =
          await sold(document([line(dish, 1, 5, discount: 10)], 5, 4.5));
      final (status, body) = await send(sales.postSalesExchange, {
        'exchangeKey': UuidV7.generate(),
        'originalInvoiceId': original.id,
        'originalInvoiceGlobalId': original.globalId,
        'isFullReturn': true,
        'returnLegs': [
          oldDeviceReturn(original, quantity: 1, soldQuantity: 1, refund: 4.5),
        ],
        'sale': document([line(dish, 2, 5)], 10, 10),
      });
      expect(status, 200, reason: '$body');
      final leg = (await db.select(db.salesInvoices).get())
          .where((s) => s.saleType == 'return')
          .last;
      expect(leg.total, 4.5);
      expect((await db.getSalesInvoiceItems(leg.id)).single.total, 4.5);
      await balanced();
    });

    test('الكميةُ والسعرُ والمعاملُ ما زالت مرفوضة، والإجماليُّ غيرُ المنتهي',
        () async {
      final original =
          await sold(document([line(dish, 1, 5, discount: 10)], 5, 4.5));
      final count = await invoices();
      for (final bad in [
        {'quantity': -1},
        {'unitPrice': -5},
        {'quantityInBase': -1},
        {'total': 'NaN'},
        {'discount': 'Infinity'},
      ]) {
        final payload = oldDeviceReturn(original,
            quantity: 1, soldQuantity: 1, refund: 4.5);
        ((payload['items'] as List).single as Map).addAll(bad);
        final (status, body) = await send(sales.postSalesReturn, payload);
        expect((status, body['code']), (422, 'invalid_sale_value'),
            reason: '$bad: $body');
      }
      expect(await invoices(), count);
    });
  });

  group('ن4: رفضُ العمل 422 بسببه، لا 500', () {
    /// عميلٌ حدُّه 500.000 ورصيدُه 480.000.
    Future<int> indebted() => db.insertParty(PartiesCompanion.insert(
        name: 'عميل الحد $seq',
        isCustomer: const Value(true),
        creditLimit: const Value(500),
        balance: const Value(480)));

    Map<String, dynamic> onCredit(int customer) =>
        document([line(shelfItem, 1, 60)], 60, 60, {
          'paid': 0,
          'paymentMethod': 'credit',
          'customerId': customer,
          'userId': cashier,
        });

    test('آجلٌ 60.000 فوق حدّ 500.000 ورصيد 480.000', () async {
      final customer = await indebted();
      final count = await invoices();
      final (status, body) =
          await send(sales.postSale, onCredit(customer), as: cashier);
      expect((status, body['code']), (422, 'credit_limit_exceeded'),
          reason: '$body');
      expect('${body['message']}', contains('الحد الائتماني'));
      expect(await invoices(), count);
      expect((await db.getPartyById(customer))!.balance, 480);
    });

    test('وفي شقّ بيع الاستبدال: لا مرتجعَ ولا بيع', () async {
      final customer = await indebted();
      final original = await sold(document([line(dish, 1, 5)], 5, 5));
      final count = await invoices();
      final (status, body) = await send(
          sales.postSalesExchange,
          {
            'exchangeKey': UuidV7.generate(),
            'originalInvoiceId': original.id,
            'returnLegs': [document([line(dish, 1, 5)], 5, 5)],
            'sale': onCredit(customer),
          },
          as: cashier);
      expect((status, body['code']), (422, 'credit_limit_exceeded'),
          reason: '$body');
      expect(await invoices(), count);
    });

    test('استبدالٌ ببديلٍ لا يكفيه الرف (2 من 3)', () async {
      final original = await sold(document([line(dish, 1, 5)], 5, 5));
      final count = await invoices();
      final (status, body) = await send(sales.postSalesExchange, {
        'exchangeKey': UuidV7.generate(),
        'originalInvoiceId': original.id,
        'returnLegs': [document([line(dish, 1, 5)], 5, 5)],
        'sale': document([line(shelfItem, 3, 60)], 180, 180),
      });
      expect((status, body['code']), (422, 'INSUFFICIENT_STOCK'),
          reason: '$body');
      expect(await invoices(), count);
    });

    test('بيعٌ متأخر في سنةٍ مغلقة، وفي سنةٍ غائبة', () async {
      final year = DateTime.now().year - 3;
      await db.into(db.fiscalYears).insert(FiscalYearsCompanion.insert(
          name: 'سنة $year',
          startDate: DateTime(year),
          endDate: DateTime(year, 12, 31, 23, 59, 59),
          isClosed: const Value(true)));
      final count = await invoices();
      for (final (at, code) in [
        (DateTime(year, 6, 1, 12), 'period_closed'),
        (DateTime(year - 1, 6, 1, 12), 'fiscal_year_missing'),
      ]) {
        final (status, body) = await send(
            sales.postSale,
            document([line(dish, 1, 5)], 5, 5,
                {'invoiceDate': at.toIso8601String()}),
            queued: true);
        expect((status, body['code']), (422, code), reason: '$at: $body');
        expect('${body['message']}', contains('سنة مالية'));
      }
      expect(await invoices(), count);
    });

    test('مرتجعٌ واستبدالٌ والسنةُ الحالية مغلقة', () async {
      final original = await sold(document([line(dish, 2, 5)], 10, 10));
      final open = (await db.getFiscalYearByDate(DateTime.now()))!;
      Future<void> close(bool value) => (db.update(db.fiscalYears)
            ..where((y) => y.id.equals(open.id)))
          .write(FiscalYearsCompanion(isClosed: Value(value)));
      await close(true);
      addTearDown(() => close(false));
      final count = await invoices();
      final leg = document([line(dish, 1, 5)], 5, 5,
          {'originalInvoiceId': original.id});
      final (back, why) = await send(sales.postSalesReturn, leg);
      expect((back, why['code']), (422, 'period_closed'), reason: '$why');
      final (status, body) = await send(sales.postSalesExchange, {
        'exchangeKey': UuidV7.generate(),
        'originalInvoiceId': original.id,
        'returnLegs': [leg],
        'sale': document([line(dish, 1, 5)], 5, 5),
      });
      expect((status, body['code']), (422, 'period_closed'), reason: '$body');
      expect(await invoices(), count);
    });

    test('قيدٌ يرفضه دليلُ الحسابات: accounting_post_failed بلا أثر', () async {
      final code = await db.getMappedAccountCode(
          'sales', AccountingDao.accountPurposes['sales']!);
      final account = (await db.getAccountByCode(code))!;
      Future<void> nature(String value) => (db.update(db.accounts)
            ..where((a) => a.id.equals(account.id)))
          .write(AccountsCompanion(accountNature: Value(value)));
      await nature('view');
      addTearDown(() => nature(account.accountNature));
      final count = await invoices();
      final shelf = await stock(dish);
      final (status, body) =
          await send(sales.postSale, document([line(dish, 1, 5)], 5, 5));
      expect((status, body['code']), (422, 'accounting_post_failed'),
          reason: '$body');
      expect(await invoices(), count);
      expect(await stock(dish), shelf);
    });
  });

  group('ن8: معرّفٌ غائب لا يقع على فاتورةٍ برقمه', () {
    /// فاتورةُ العميل ب: الرقمُ نفسُه الذي كان لفاتورةٍ ضاعت مع الاستعادة.
    Future<SalesInvoiceData> othersInvoice() async {
      final customer = await db.insertParty(PartiesCompanion.insert(
          name: 'العميل ب $seq', isCustomer: const Value(true)));
      return sold(document([line(dish, 12, 5)], 60, 60, {
        'invoiceNumber': 'POS-50-$seq',
        'paid': 0,
        'paymentMethod': 'credit',
        'customerId': customer,
      }));
    }

    test('تحصيلُ 30.000 على POS-50 الضائعة: 404، وحسابُ ب يبقى 60.000',
        () async {
      final b = await othersInvoice();
      final named = {
        'salesId': b.id,
        'invoiceNumber': b.invoiceNumber,
        'amount': 30,
        'globalId': UuidV7.generate(),
      };
      final (status, body) = await send(
          sales.postSalesPayment, {...named, 'salesGlobalId': 'lost-$seq'});
      expect(status, 404, reason: '$body');
      expect((await invoice(b.id)).paid, 0);
      expect((await db.getPartyById(b.customerId!))!.balance, 60);
      // جهازٌ لا يرسل معرّفاً: بالرقم كما كان.
      final (old, reply) = await send(sales.postSalesPayment, named);
      expect(old, 200, reason: '$reply');
      expect((await invoice(b.id)).paid, 30);
    });

    test('إلغاءُ POS-50 الضائعة: 404، وفاتورةُ ب حيّة', () async {
      final b = await othersInvoice();
      final (status, body) = await send(sales.postVoidSale, {
        'salesId': b.id,
        'salesGlobalId': 'lost-$seq',
        'invoiceNumber': b.invoiceNumber,
        'reason': 'إلغاء',
        'globalId': UuidV7.generate(),
      });
      expect(status, 404, reason: '$body');
      expect((await invoice(b.id)).status, isNot('voided'));
    });

    test('مرتجعٌ لفاتورةٍ ضائعة لا يُحسب على صاحبة الرقم', () async {
      final b = await othersInvoice();
      final lost = UuidV7.generate();
      final (status, body) = await send(sales.postSalesReturn, {
        ...document([line(dish, 1, 5)], 5, 5),
        'originalInvoiceId': b.id,
        'originalInvoiceGlobalId': lost,
      });
      expect(status, 200, reason: '$body');
      expect((await invoice(b.id)).status, b.status);
      expect(await db.returnValueRemaining(b), 60);
      expect(await db.getReturnedQuantitiesForInvoice(b.id), isEmpty);
      final back = await invoice(body['serverId'] as int);
      expect(back.originalInvoiceId, isNull);
      expect(back.notes, contains('|gid:$lost'));
    });

    test('المشتريات: الدفعُ والإلغاءُ والمرتجعُ وتعديلُه 404', () async {
      final id = await day.buy([
        PurchaseItemParams(
            productId: dish,
            quantity: 4,
            unitCost: 3,
            salePrice: 5,
            taxRate: 0,
            taxAmount: 0),
      ]);
      Future<PurchaseInvoiceData> purchase() =>
          (db.select(db.purchaseInvoices)..where((p) => p.id.equals(id)))
              .getSingle();
      final before = await purchase();
      final shelf = await stock(dish);
      for (final (name, route) in [
        ('payment', purchases.postPurchasePayment),
        ('void', purchases.postVoidPurchase),
        ('return', purchases.postPurchaseReturn),
        ('return/edit', purchases.postPurchaseReturnEdit),
      ]) {
        final (status, body) = await send(route, {
          'purchaseId': id,
          'purchaseGlobalId': 'lost-$seq',
          'invoiceNumber': before.invoiceNumber,
          'amount': 5,
          'globalId': UuidV7.generate(),
          'items': [
            {
              'productId': dish,
              'returnQuantity': 1,
              'unitCost': 3,
              'total': 3,
            },
          ],
          'totalReturn': 3,
        });
        expect(status, 404, reason: '$name: $body');
      }
      final after = await purchase();
      expect((after.paid, after.status), (before.paid, before.status));
      expect(await stock(dish), shelf);
    });
  });

  test('ن5: بديلُ الاستبدال يُحفظ بوقت بيعه، والسطرُ الحيُّ بوقت وصوله',
      () async {
    final original = await sold(document([line(dish, 2, 5)], 10, 10));
    final soldAt = DateTime.now().subtract(const Duration(hours: 3));
    for (final at in [soldAt, null]) {
      final (status, body) = await send(
          sales.postSalesExchange,
          {
            'exchangeKey': UuidV7.generate(),
            'originalInvoiceId': original.id,
            'originalInvoiceGlobalId': original.globalId,
            'returnLegs': [document([line(dish, 1, 5)], 5, 5)],
            'sale': document([line(dish, 1, 5)], 5, 5,
                {'invoiceDate': ?at?.toIso8601String()}),
          },
          queued: true);
      expect(status, 200, reason: '$body');
      final sale = await invoice(body['serverId'] as int);
      expect(
          sale.invoiceDate.difference(at ?? DateTime.now()).inSeconds.abs(),
          lessThan(60));
      final entry = await (db.select(db.journalEntries)
            ..where((e) =>
                e.referenceType.equals('sale') & e.referenceId.equals(sale.id)))
          .getSingle();
      expect(entry.entryDate.difference(sale.invoiceDate).inSeconds.abs(),
          lessThan(60));
    }
  });
}
