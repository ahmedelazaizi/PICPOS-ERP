// خصمُ سطر البيع مالٌ واحدٌ عند كلِّ قارئ، من أيِّ مسارٍ كُتب: الهاتف عبر الرئيسي
// (نسبة)، والجهاز المحلي، والتعديل. الحالات نفسها على SQLite
// (`test/integration/line_discount_money_test.dart`) وPostgreSQL
// (`test/integration_pg/line_discount_money_pg_test.dart`).
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/reporting/datasets/sales/sales_sources.dart';
import 'package:picpos_erp/data/reporting/engine/local_report_engine.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/reporting/report_document_service.dart';
import 'package:shelf/shelf.dart';

import '../../support/cert/cert_day.dart';

int _fils(num v) => (v * 1000).round();

void defineLineDiscountMoneyCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late CertDay day;
  late int branch, manager;

  /// 4 × 5.000 بخصم 10% = 2.000، و3 × 1.335 بخصم 7.5% = 0.300.
  late int five, small;
  var seq = 0;

  setUpAll(() async {
    db = await open();
    day = await CertDay.run(db);
    await db.setSetting('invoice_edit_policy', 'open');
    await db.openShift(day.user, 0);
    final admins = await (db.select(db.roles)
          ..where((r) => r.isSystemRole.equals(true)))
        .get();
    manager = await db.createUser(
        username: 'ld_manager',
        password: 'ld-only-password',
        displayName: 'مدير الخصم',
        roleId: admins.first.id);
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

  Future<int> product(String code, double price) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
        code: 'LD-$code-$seq',
        name: '$code $seq',
        salePrice: Value(price),
        taxRate: const Value(16),
        trackInventory: const Value(true)));
    await day.buy([
      PurchaseItemParams(
          productId: id,
          quantity: 500,
          unitCost: price / 2,
          salePrice: price,
          taxRate: 0,
          taxAmount: 0),
    ]);
    return id;
  }

  setUp(() async {
    seq++;
    five = await product('FIVE', 5);
    small = await product('SMALL', 1.335);
  });

  CartItemEntity line(int product, double quantity, double price, double off) =>
      CartItemEntity(
          productId: product,
          productName: 'صنف',
          productCode: 'S',
          quantity: quantity,
          unitPrice: price,
          discountPercent: off,
          taxRate: 16);

  /// بيعٌ على هذا الجهاز نفسه.
  Future<int> sellHere({double invoiceDiscount = 0, bool inclusive = false}) async {
    final result = await day.services
        .read(salesRepositoryProvider)
        .completeSalesTransaction(SaleRequest(
          items: [line(five, 4, 5, 10), line(small, 3, 1.335, 7.5)],
          customerId: day.customer,
          warehouseId: day.warehouse,
          userId: day.user,
          paymentMethod: 'credit',
          paidAmount: 0,
          taxEnabled: true,
          taxPercent: 16,
          pricesIncludeTax: inclusive,
          discountPercent: invoiceDiscount,
          globalId: UuidV7.generate(),
        ));
    expect(result.errorMessage, isNull);
    return result.invoiceId!;
  }

  /// البيعُ نفسه من هاتفٍ يكتبه الرئيسي.
  Future<int> sellByPhone() async {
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
      for (final k in ['subtotal', 'discount', 'tax', 'total', 'paid']) k: 0,
      'paymentMethod': 'cash',
      'items': [
        for (final (id, quantity, price, off) in [
          (five, 4.0, 5.0, 10.0),
          (small, 3.0, 1.335, 7.5),
        ])
          {
            'productId': id,
            'quantity': quantity,
            'unitPrice': price,
            'discount': off,
            'taxRate': 16.0,
            'quantityInBase': 1.0,
          },
      ],
    });
    final sold = await post({
      ...shown,
      'globalId': UuidV7.generate(),
      'paid': shown['total'],
      'paymentMethod': 'cash',
      'cashAmount': shown['total'],
      'cashSafeId': day.till,
    });
    return sold['serverId'] as int;
  }

  Future<List<double>> stored(int sale) async => [
        for (final id in [five, small])
          (await db.getSalesInvoiceItems(sale))
              .singleWhere((i) => i.productId == id)
              .discount,
      ];

  /// خصمُ الصنفين بالفلس في تقرير أسطر المبيعات.
  Future<List<Object?>> reported() async {
    final engine = LocalReportEngine(
      db,
      environment: ReportEnvironment(
        isLite: false,
        featureEnabled: (_) => true,
        eInvoicePlatform: null,
      ),
      sources: salesReportSources(db),
    );
    final today = DateTime.now();
    return [
      for (final id in [five, small])
        (await engine.run(
          ReportRequest(
            reportId: 'sales_by_item',
            period: ReportPeriod(today, today),
            filters: {'product': id},
          ),
          access: ReportAccess(can: (_) => true, allowedBranchIds: null),
        ))
            .totals['line_discount'],
    ];
  }

  Future<List<int>> receipt(int sale) async => [
        for (final i in (await day.services
                .read(salesRepositoryProvider)
                .getSalesPrintData(sale))!
            .items)
          _fils(i.discount),
      ];

  Future<List<int>> previewed(int sale) async => [
        for (final l in (await ReportDocumentService(db)
                .open('sales_by_item', sale, userId: manager))
            .lines)
          l.discount,
      ];

  /// مجموعُ أسطر الفاتورة الإلكترونية وخصومُها، بالفلس.
  Future<({int total, List<int> discounts})> eInvoice(int sale) async {
    final lines = ((await db.buildInvoicePayload(sale, 'jofotara'))['items']
            as List)
        .cast<Map<String, dynamic>>();
    double n(Map<String, dynamic> l, String key) => (l[key] as num).toDouble();
    return (
      total: lines.fold(
          0,
          (s, l) =>
              s +
              _fils(n(l, 'quantity') * n(l, 'unitPrice') - n(l, 'discount')) +
              _fils(n(l, 'taxAmount'))),
      discounts: [for (final l in lines) _fils(n(l, 'discount'))],
    );
  }

  Future<void> readsTwoAndThirty(int sale) async {
    expect(await stored(sale), [10, 7.5], reason: 'المحفوظ نسبة');
    expect(await reported(), [2000, 300], reason: 'تقرير الأسطر');
    expect(await previewed(sale), [2000, 300], reason: 'معاينة المستند');
    expect(await receipt(sale), [2000, 300], reason: 'الإيصال');
  }

  test('بيع الهاتف عبر الرئيسي: 2.000 و0.300 عند كل قارئ', () async {
    final sale = await sellByPhone();

    await readsTwoAndThirty(sale);
    final sent = await eInvoice(sale);
    // 18.000 + 2.880 + 3.705 + 0.593
    expect(sent.total, 25178);
    expect(sent.discounts, [2000, 300]);
    expect(_fils((await db.getSalesInvoiceById(sale))!.total), 25178);
  });

  test('بيع الجهاز المحلي: الأرقام نفسها', () async {
    final sale = await sellHere();

    await readsTwoAndThirty(sale);
    final sent = await eInvoice(sale);
    expect(sent.total, 25178);
    expect(sent.discounts, [2000, 300]);
    expect(_fils((await db.getSalesInvoiceById(sale))!.total), 25178);
  });

  test('أسعار شاملة وخصم فاتورة فوقه: خصم السطر وحده', () async {
    final sale = await sellHere(invoiceDiscount: 10, inclusive: true);

    await readsTwoAndThirty(sale);
    // 18.000 + 3.705 − 2.171 (10% من 21.705)
    expect((await eInvoice(sale)).total, 19534);
    expect(_fils((await db.getSalesInvoiceById(sale))!.total), 19534);
  });

  /// ما يرسله حوارُ التعديل: المحفوظ كما قُرئ، بلا خصم سطر.
  Future<void> save(int sale, {double? quantity, List<double>? off}) async {
    final invoice = (await db.getSalesInvoiceById(sale))!;
    final items = await db.getSalesInvoiceItems(sale);
    await day.services.read(salesRepositoryProvider).updateFullSalesInvoice(
          invoiceId: sale,
          userId: day.user,
          customerId: invoice.customerId,
          warehouseId: invoice.warehouseId,
          paid: invoice.paid,
          paymentMethod: invoice.paymentMethod,
          notes: invoice.notes,
          items: [
            for (final (n, i) in items.indexed)
              CartItemEntity(
                productId: i.productId,
                productName: 'صنف',
                productCode: '',
                quantity: i.productId == five ? quantity ?? i.quantity : i.quantity,
                unitPrice: i.unitPrice,
                discountPercent: off?[n] ?? 0,
                taxRate: i.taxRate,
                taxAmount: i.taxAmount,
                selectedUnitName: i.unitName,
                quantityInBase: i.quantityInBase,
              ),
          ],
        );
  }

  Future<int> entries() async => (await db
          .customSelect('SELECT COUNT(*) AS n FROM journal_entries')
          .getSingle())
      .read<int>('n');

  test('حفظ التعديل بلا تغيير لا يمسّ القيد ولا خصم السطر', () async {
    final sale = await sellHere();
    final before = await entries();

    await save(sale);

    expect(await entries(), before);
    await readsTwoAndThirty(sale);
  });

  test('تعديل يمرّر خصم السطر يحفظه نسبة: 6 × 5.000 بـ10% = 3.000', () async {
    final sale = await sellHere();

    await save(sale, quantity: 6, off: [
      for (final i in await db.getSalesInvoiceItems(sale))
        i.productId == five ? 10 : 7.5,
    ]);

    expect(await stored(sale), [10, 7.5]);
    expect(await reported(), [3000, 300]);
  });
}
