// DEFECT-065..071 — الخادمُ يشتقّ المبالغَ المشتقّة ولا يثق بما يرسله العميل.
//
// Real handlers over a real in-memory database. Per endpoint: a correct request
// is accepted unchanged; a request WITHOUT the derived fields gets the server's
// figures; a tampered figure is refused 422 `totals_mismatch` and NOTHING is
// stored.
@Tags(['qa', 'p0'])
library;

import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_party_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:shelf/shelf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late ApiPurchaseHandler purchases;
  late ApiPartyHandler parties;
  late ApiDataHandler data;
  late int userId, warehouseId, supplierId, taxed, other, service;
  var seq = 0;

  setUp(() async {
    seq = 0;
    db = AppDatabase.forTesting();
    AuditLog.configure(ActivityLogger(db));
    await db.syncDefaultAccounts();
    purchases = ApiPurchaseHandler(db, {});
    parties = ApiPartyHandler(db, {});
    data = ApiDataHandler(db, {});
    final roleId = await db
        .into(db.roles)
        .insert(RolesCompanion.insert(
            name: 'trust-qa', isSystemRole: const Value(false)));
    for (final code in [
      PermissionCodes.purchasesCreate,
      PermissionCodes.purchasesEdit,
      PermissionCodes.purchasesCostEdit,
      PermissionCodes.salesCreate,
      PermissionCodes.salesEdit,
      PermissionCodes.landedCostApply,
      PermissionCodes.inventoryEdit,
      PermissionCodes.customersAdd,
      PermissionCodes.customersEdit,
      PermissionCodes.suppliersAdd,
      PermissionCodes.suppliersEdit,
      PermissionCodes.purchasesReturnCreate,
      PermissionCodes.purchasesReturnEdit,
    ]) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code)))
          .getSingle();
      await db.addPermissionToRole(roleId, p.id);
    }
    userId = await db.createUser(
        username: 'trust-qa',
        password: 'pw123456',
        displayName: 'QA',
        roleId: roleId);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    await db.into(db.userWarehouseAccess).insert(UserWarehouseAccessCompanion.insert(userId: userId, warehouseId: warehouseId));
    supplierId = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'Trust supplier', isSupplier: const Value(true)));
    // The company default VAT is 0 here so only the product's own rate taxes.
    await db.setSetting('pos_default_tax_rate', '0');
    taxed = await db.insertProduct(ProductsCompanion.insert(
        code: 'T10',
        name: 'Taxed 10%',
        salePrice: const Value(100),
        costPrice: const Value(10),
        taxRate: const Value(10),
        trackInventory: const Value(true)));
    other = await db.insertProduct(ProductsCompanion.insert(
        code: 'T00',
        name: 'Untaxed',
        salePrice: const Value(50),
        costPrice: const Value(20),
        trackInventory: const Value(true)));
    service = await db.insertProduct(ProductsCompanion.insert(
        code: 'SVC',
        name: 'Service',
        salePrice: const Value(30),
        costPrice: const Value(0),
        trackInventory: const Value(false)));
  });

  tearDown(() async => db.close());

  Request req(String method, String path, Map<String, dynamic> body) =>
      Request(method, Uri.parse('http://localhost$path'),
          body: jsonEncode(body),
          headers: {'content-type': 'application/json'},
          context: {ApiUserCtx.userIdKey: userId});

  Future<(int, Map<String, dynamic>)> run(Future<Response> r) async {
    final res = await r;
    final text = await res.readAsString();
    return (res.statusCode, jsonDecode(text) as Map<String, dynamic>);
  }

  void expectMismatch((int, Map<String, dynamic>) r, String field) {
    expect(r.$1, 422, reason: '${r.$2}');
    expect(r.$2['code'], 'totals_mismatch');
    expect(r.$2['fields'], contains(field));
  }

  Map<String, dynamic> purchase(List<Map<String, dynamic>> lines,
      {Map<String, dynamic> header = const {}, double paid = 0}) {
    final n = ++seq;
    return {
      'globalId': 'trust-pur-$n',
      'supplierId': supplierId,
      'warehouseId': warehouseId,
      'paid': paid,
      'paymentMethod': paid > 0 ? 'cash' : 'credit',
      'items': lines,
      ...header,
    };
  }

  Future<int> invoiceCount() async =>
      (await db.select(db.purchaseInvoices).get()).length;
  Future<PurchaseInvoiceData> invoice(int id) async => (await (db.select(
          db.purchaseInvoices)
        ..where((i) => i.id.equals(id)))
      .getSingle());
  Future<List<PurchaseInvoiceItem>> lines(int id) async => (await (db.select(
          db.purchaseInvoiceItems)
        ..where((i) => i.invoiceId.equals(id)))
      .get());
  Future<double> stock(int productId) async =>
      (await db.getProductById(productId))!.currentStock;

  group('[DEFECT-071] فاتورة مشتريات — الخادم يشتقّ الضريبة والمجاميع', () {
    test('طلب صحيح (يرسل مبالغه كما يفعل سطحُ المكتب) يُقبل كما هو', () async {
      final r = await run(purchases.postPurchase(req('POST', '/api/purchases', purchase([
        {
          'productId': taxed,
          'quantity': 4.0,
          'unitCost': 10.0,
          'taxRate': 10.0,
          'taxAmount': 4.0,
          'total': 44.0,
        }
      ], header: {'subtotal': 40.0, 'tax': 4.0, 'total': 44.0}))));
      expect(r.$1, 200, reason: '${r.$2}');
      final id = r.$2['serverId'] as int;
      final inv = await invoice(id);
      expect(inv.total, closeTo(44, 0.001));
      expect(inv.tax, closeTo(4, 0.001));
      final l = (await lines(id)).single;
      expect(l.taxAmount, closeTo(4, 0.001));
      expect(l.total, closeTo(44, 0.001));
      expect(await stock(taxed), 4);
    });

    test('بلا مبالغ مشتقّة (هاتف/عميل رفيع) ⇒ الخادم يحسب الضريبة والمجاميع', () async {
      final r = await run(purchases.postPurchase(req('POST', '/api/purchases', purchase([
        {'productId': taxed, 'quantity': 4.0, 'unitCost': 10.0},
        {'productId': other, 'quantity': 2.0, 'unitCost': 20.0},
      ]))));
      expect(r.$1, 200, reason: '${r.$2}');
      final id = r.$2['serverId'] as int;
      final inv = await invoice(id);
      expect(inv.tax, closeTo(4, 0.001), reason: 'ضريبة الصنف 10٪ على 40 فقط');
      expect(inv.total, closeTo(84, 0.001));
      final ls = await lines(id);
      final byProduct = {for (final x in ls) x.productId: x};
      expect(byProduct[taxed]!.taxRate, 10);
      expect(byProduct[taxed]!.taxAmount, closeTo(4, 0.001));
      expect(byProduct[taxed]!.total, closeTo(44, 0.001));
      expect(byProduct[other]!.taxAmount, 0);
      expect(byProduct[other]!.total, closeTo(40, 0.001));
    });

    test('خصم السطر يخفّض وعاء الضريبة (نفس قاعدة سطح المكتب)', () async {
      final r = await run(purchases.postPurchase(req('POST', '/api/purchases', purchase([
        {'productId': taxed, 'quantity': 4.0, 'unitCost': 10.0, 'discount': 10.0},
      ]))));
      expect(r.$1, 200, reason: '${r.$2}');
      final inv = await invoice(r.$2['serverId'] as int);
      expect(inv.tax, closeTo(3, 0.001));
      expect(inv.total, closeTo(33, 0.001));
    });

    test('إجمالي سطر مُتلاعَب به ⇒ 422 totals_mismatch ولا يُخزَّن شيء', () async {
      final r = await run(purchases.postPurchase(req('POST', '/api/purchases', purchase([
        {'productId': taxed, 'quantity': 4.0, 'unitCost': 10.0, 'taxAmount': 4.0, 'total': 1.0},
      ]))));
      expectMismatch(r, 'items[0].total');
      expect(await invoiceCount(), 0);
      expect(await stock(taxed), 0);
      expect(
          (await (db.select(db.parties)..where((p) => p.id.equals(supplierId))).getSingle())
              .balance,
          0);
    });

    test('ضريبة سطر مُتلاعَب بها ⇒ 422 ولا يُخزَّن شيء', () async {
      final r = await run(purchases.postPurchase(req('POST', '/api/purchases', purchase([
        {'productId': taxed, 'quantity': 4.0, 'unitCost': 10.0, 'taxAmount': 0.5},
      ]))));
      expectMismatch(r, 'items[0].taxAmount');
      expect(await invoiceCount(), 0);
    });

    test('نسبة ضريبة لا يعرفها الخادم ⇒ 422 (النسبة من بيانات الخادم لا العميل)', () async {
      final r = await run(purchases.postPurchase(req('POST', '/api/purchases', purchase([
        {'productId': taxed, 'quantity': 4.0, 'unitCost': 10.0, 'taxRate': 1.0, 'taxAmount': 0.4},
      ]))));
      expectMismatch(r, 'items[0].taxRate');
      expect(await invoiceCount(), 0);
    });

    test('إجمالي الفاتورة (الترويسة) مُتلاعَب به ⇒ 422', () async {
      final r = await run(purchases.postPurchase(req('POST', '/api/purchases', purchase([
        {'productId': taxed, 'quantity': 4.0, 'unitCost': 10.0},
      ], header: {'total': 1.0}))));
      expectMismatch(r, 'total');
      expect(await invoiceCount(), 0);
    });

    test('سطر بونص بكلفة صفر + سطر خدمة + فاتورة كلها صفر ⇒ مقبولة', () async {
      final r = await run(purchases.postPurchase(req('POST', '/api/purchases', purchase([
        {'productId': taxed, 'quantity': 10.0, 'unitCost': 10.0},
        {'productId': taxed, 'quantity': 2.0, 'unitCost': 0.0},
        {'productId': service, 'quantity': 1.0, 'unitCost': 5.0},
      ]))));
      expect(r.$1, 200, reason: '${r.$2}');
      final inv = await invoice(r.$2['serverId'] as int);
      expect(inv.tax, closeTo(10, 0.001), reason: 'الضريبة على 100 فقط');
      expect(inv.total, closeTo(115, 0.001));

      final zero = await run(purchases.postPurchase(req('POST', '/api/purchases', purchase([
        {'productId': taxed, 'quantity': 3.0, 'unitCost': 0.0},
      ]))));
      expect(zero.$1, 200, reason: '${zero.$2}');
      expect((await invoice(zero.$2['serverId'] as int)).total, 0);
    });

    test('شراء آجل: ذمّة المورد = الإجمالي الذي حسبه الخادم', () async {
      final r = await run(purchases.postPurchase(req('POST', '/api/purchases', purchase([
        {'productId': taxed, 'quantity': 4.0, 'unitCost': 10.0},
      ]))));
      expect(r.$1, 200, reason: '${r.$2}');
      final inv = await invoice(r.$2['serverId'] as int);
      expect(inv.total, closeTo(44, 0.001));
      expect(inv.status, 'pending');
      expect(
          (await (db.select(db.parties)..where((p) => p.id.equals(supplierId))).getSingle())
              .balance,
          closeTo(44, 0.001));
      expect(inv.invoiceNumber, startsWith('PINV-'));
    });

    test('مسار التعديل: حساب الخادم، ورفضُ المتلاعَب بلا أثر', () async {
      final created = await run(purchases.postPurchase(req('POST', '/api/purchases', purchase([
        {'productId': taxed, 'quantity': 4.0, 'unitCost': 10.0},
      ]))));
      final id = created.$2['serverId'] as int;

      Map<String, dynamic> edit(Map<String, dynamic> line,
              {Map<String, dynamic> header = const {}}) =>
          {
            'supplierId': supplierId,
            'warehouseId': warehouseId,
            'paid': 0,
            'paymentMethod': 'credit',
            'items': [line],
            ...header,
          };

      final bad = await run(purchases.putPurchase(
          req('PUT', '/api/purchases/$id',
              edit({'productId': taxed, 'quantity': 5.0, 'unitCost': 10.0, 'total': 1.0})),
          '$id'));
      expectMismatch(bad, 'items[0].total');
      expect((await invoice(id)).total, closeTo(44, 0.001), reason: 'لم يتغيّر');
      expect((await lines(id)).single.quantity, 4);

      final badHeader = await run(purchases.putPurchase(
          req('PUT', '/api/purchases/$id',
              edit({'productId': taxed, 'quantity': 5.0, 'unitCost': 10.0},
                  header: {'tax': 99.0})),
          '$id'));
      expectMismatch(badHeader, 'tax');

      final ok = await run(purchases.putPurchase(
          req('PUT', '/api/purchases/$id',
              edit({'productId': taxed, 'quantity': 5.0, 'unitCost': 10.0})),
          '$id'));
      expect(ok.$1, 200, reason: '${ok.$2}');
      final inv = await invoice(id);
      expect(inv.tax, closeTo(5, 0.001));
      expect(inv.total, closeTo(55, 0.001));
    });
  });

  group('[DEFECT-065] عرض السعر — الخادم يشتقّ الضريبة والإجمالي', () {
    Map<String, dynamic> quote(Map<String, dynamic> line,
            {Map<String, dynamic> header = const {}}) =>
        {
          'globalId': 'trust-q-${++seq}',
          'warehouseId': warehouseId,
          'userId': userId,
          'items': [line],
          ...header,
        };
    Future<int> quotes() async => (await db.select(db.quotations).get()).length;

    test('طلب صحيح يُقبل كما هو', () async {
      final r = await run(data.postQuotation(req('POST', '/api/quotations', quote({
        'productId': taxed,
        'quantity': 2.0,
        'unitPrice': 100.0,
        'discount': 10.0,
        'taxRate': 10.0,
        'taxAmount': 18.0,
        'total': 198.0,
      }, header: {'subtotal': 200.0, 'discount': 20.0, 'tax': 18.0, 'total': 198.0}))));
      expect(r.$1, 200, reason: '${r.$2}');
      final q = (await db.select(db.quotations).get()).single;
      expect(q.total, closeTo(198, 0.001));
      expect(q.tax, closeTo(18, 0.001));
    });

    test('بلا مبالغ مشتقّة ⇒ الخادم يحسب الخطّ والترويسة', () async {
      final r = await run(data.postQuotation(req('POST', '/api/quotations', quote({
        'productId': taxed,
        'quantity': 2.0,
        'unitPrice': 100.0,
        'discount': 10.0,
      }))));
      expect(r.$1, 200, reason: '${r.$2}');
      final q = (await db.select(db.quotations).get()).single;
      expect(q.subtotal, closeTo(200, 0.001));
      expect(q.discount, closeTo(20, 0.001));
      expect(q.tax, closeTo(18, 0.001));
      expect(q.total, closeTo(198, 0.001));
      final it = (await db.select(db.quotationItems).get()).single;
      expect(it.taxRate, 10);
      expect(it.taxAmount, closeTo(18, 0.001));
      expect(it.total, closeTo(198, 0.001));
    });

    test('ضريبة/إجمالي/ترويسة مُتلاعَب بها ⇒ 422 ولا يُخزَّن شيء', () async {
      final line = {'productId': taxed, 'quantity': 2.0, 'unitPrice': 100.0};
      expectMismatch(
          await run(data.postQuotation(req('POST', '/api/quotations',
              quote({...line, 'taxAmount': 50.0})))),
          'items[0].taxAmount');
      expectMismatch(
          await run(data.postQuotation(req('POST', '/api/quotations',
              quote({...line, 'total': 1.0})))),
          'items[0].total');
      expectMismatch(
          await run(data.postQuotation(req('POST', '/api/quotations',
              quote(line, header: {'total': 1.0})))),
          'total');
      expectMismatch(
          await run(data.postQuotation(req('POST', '/api/quotations',
              quote({...line, 'taxRate': 99.0})))),
          'items[0].taxRate');
      expect(await quotes(), 0);
      expect((await db.select(db.quotationItems).get()), isEmpty);
    });

    test('التعديل: المتلاعَب يُرفض بلا أثر، والصحيح يُحسب من الخادم', () async {
      final created = await run(data.postQuotation(req('POST', '/api/quotations',
          quote({'productId': taxed, 'quantity': 2.0, 'unitPrice': 100.0}))));
      final id = created.$2['id'] as int;
      final before = (await db.select(db.quotations).get()).single.total;
      expect(before, closeTo(220, 0.001));

      final bad = await run(data.putQuotation(
          req('PUT', '/api/quotations/$id', {
            'items': [
              {'productId': taxed, 'quantity': 3.0, 'unitPrice': 100.0, 'total': 5.0}
            ]
          }),
          '$id'));
      expectMismatch(bad, 'items[0].total');
      expect((await db.select(db.quotations).get()).single.total, closeTo(220, 0.001));
      expect((await db.select(db.quotationItems).get()).single.quantity, 2);

      final ok = await run(data.putQuotation(
          req('PUT', '/api/quotations/$id', {
            'items': [
              {'productId': taxed, 'quantity': 3.0, 'unitPrice': 100.0}
            ]
          }),
          '$id'));
      expect(ok.$1, 200, reason: '${ok.$2}');
      final q = (await db.select(db.quotations).get()).single;
      expect(q.total, closeTo(330, 0.001));
      expect(q.tax, closeTo(30, 0.001));
    });

    test('تعديل ترويسة فقط بإجمالي مُرسَل: لا يُقبل رقمٌ لا يسنده بنود', () async {
      final created = await run(data.postQuotation(req('POST', '/api/quotations',
          quote({'productId': taxed, 'quantity': 2.0, 'unitPrice': 100.0}))));
      final id = created.$2['id'] as int;
      final r = await run(data.putQuotation(
          req('PUT', '/api/quotations/$id', {'total': 1.0, 'notes': 'x'}), '$id'));
      expect(r.$1, 200, reason: '${r.$2}');
      expect((await db.select(db.quotations).get()).single.total, closeTo(220, 0.001));
    });
  });

  group('[DEFECT-065b] أوامر الشراء/البيع', () {
    test('أمر شراء: صحيح يُقبل، مفقود يُحسب، مُتلاعَب به يُرفض', () async {
      Map<String, dynamic> po(Map<String, dynamic> line, {Map<String, dynamic> h = const {}}) => {
            'globalId': 'trust-po-${++seq}',
            'supplierId': warehouseId,
            'warehouseId': warehouseId,
            'items': [line],
            ...h,
          };
      final okFull = await run(data.postPurchaseOrder(req('POST', '/api/purchase-orders',
          po({'productId': other, 'quantity': 3.0, 'unitCost': 10.0, 'total': 30.0},
              h: {'subtotal': 30.0, 'total': 30.0}))));
      expect(okFull.$1, 200, reason: '${okFull.$2}');
      final okMissing = await run(data.postPurchaseOrder(req('POST', '/api/purchase-orders',
          po({'productId': other, 'quantity': 3.0, 'unitCost': 10.0}))));
      expect(okMissing.$1, 200, reason: '${okMissing.$2}');
      final orders = await db.select(db.purchaseOrders).get();
      expect(orders.map((o) => o.total), everyElement(closeTo(30, 0.001)));
      expect((await db.select(db.purchaseOrderItems).get()).map((i) => i.total),
          everyElement(closeTo(30, 0.001)));

      final bad = await run(data.postPurchaseOrder(req('POST', '/api/purchase-orders',
          po({'productId': other, 'quantity': 3.0, 'unitCost': 10.0, 'total': 1.0}))));
      expectMismatch(bad, 'items[0].total');
      final badHeader = await run(data.postPurchaseOrder(req('POST', '/api/purchase-orders',
          po({'productId': other, 'quantity': 3.0, 'unitCost': 10.0}, h: {'total': 1.0}))));
      expectMismatch(badHeader, 'total');
      expect((await db.select(db.purchaseOrders).get()), hasLength(2));
    });

    test('أمر بيع: مفقود يُحسب ومُتلاعَب به يُرفض', () async {
      Map<String, dynamic> so(Map<String, dynamic> line, {Map<String, dynamic> h = const {}}) => {
            'globalId': 'trust-so-${++seq}',
            'warehouseId': warehouseId,
            'items': [line],
            ...h,
          };
      final ok = await run(data.postSalesOrder(req('POST', '/api/sales-orders',
          so({'productId': other, 'quantity': 2.0, 'unitPrice': 50.0}))));
      expect(ok.$1, 200, reason: '${ok.$2}');
      expect((await db.select(db.salesOrders).get()).single.total, closeTo(100, 0.001));
      final bad = await run(data.postSalesOrder(req('POST', '/api/sales-orders',
          so({'productId': other, 'quantity': 2.0, 'unitPrice': 50.0, 'total': 1.0}))));
      expectMismatch(bad, 'items[0].total');
      expect((await db.select(db.salesOrders).get()), hasLength(1));
    });
  });

  group('[DEFECT-066] التكاليف المحمَّلة — توزيعها يحسبه الخادم', () {
    late PurchaseInvoiceData inv;
    late List<PurchaseInvoiceItem> invLines;

    setUp(() async {
      final id = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        items: [
          PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: taxed, quantity: 10, unitCost: 10, total: 100),
          PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: other, quantity: 10, unitCost: 20, total: 200),
        ],
      );
      inv = await invoice(id);
      invLines = await lines(id);
    });

    Map<String, dynamic> sheet({
      required String gid,
      Object? allocations,
      Map<String, dynamic> extra = const {},
    }) => {
          'globalId': gid,
          'sheetNumber': 'LC-$gid',
          'purchaseInvoiceGlobalId': inv.globalId,
          'allocationMethod': 'by_value',
          'items': [
            {'globalId': 'lci-$gid', 'costType': 'shipping', 'description': 'نقل', 'amount': 30.0}
          ],
          'allocations': ?allocations,
          ...extra,
        };

    List<Map<String, dynamic>> allocs({double aAmount = 10, double aNew = 11}) => [
          {
            'globalId': 'lca-1',
            'purchaseItemGlobalId': invLines.firstWhere((l) => l.productId == taxed).globalId,
            'originalCost': 10.0,
            'allocatedAmount': aAmount,
            'newUnitCost': aNew,
            'quantity': 10.0,
          },
          {
            'globalId': 'lca-2',
            'purchaseItemGlobalId': invLines.firstWhere((l) => l.productId == other).globalId,
            'originalCost': 20.0,
            'allocatedAmount': 20.0,
            'newUnitCost': 22.0,
            'quantity': 10.0,
          },
        ];

    test('توزيع صحيح يُقبل ويُطبَّق، ومعرّفات العميل تُحفظ', () async {
      final r = await run(data.postLandedCostApply(
          req('POST', '/api/landed-cost/apply', sheet(gid: 's1', allocations: allocs()))));
      expect(r.$1, 200, reason: '${r.$2}');
      final s = (await db.select(db.landedCostSheets).get()).single;
      expect(s.status, 'applied');
      expect(s.totalAdditionalCost, closeTo(30, 0.001));
      final rows = await db.select(db.landedCostAllocations).get();
      expect(rows.map((a) => a.globalId), unorderedEquals(['lca-1', 'lca-2']));
      expect(rows.firstWhere((a) => a.productId == taxed).allocatedAmount, closeTo(10, 0.001));
    });

    test('بلا توزيع من العميل ⇒ الخادم يحسبه (by_value) ويطبّقه', () async {
      final r = await run(data.postLandedCostApply(
          req('POST', '/api/landed-cost/apply', sheet(gid: 's2'))));
      expect(r.$1, 200, reason: '${r.$2}');
      final rows = await db.select(db.landedCostAllocations).get();
      expect(rows, hasLength(2));
      final a = rows.firstWhere((x) => x.productId == taxed);
      final b = rows.firstWhere((x) => x.productId == other);
      expect(a.allocatedAmount, closeTo(10, 0.001));
      expect(a.newUnitCost, closeTo(11, 0.001));
      expect(a.originalCost, closeTo(10, 0.001));
      expect(b.allocatedAmount, closeTo(20, 0.001));
      expect(b.newUnitCost, closeTo(22, 0.001));
      expect((await db.select(db.landedCostSheets).get()).single.status, 'applied');
      expect((await db.getProductById(taxed))!.costPrice, greaterThan(10));
    });

    test('توزيع/تكلفة جديدة مُتلاعَب بها ⇒ 422 ولا يُخزَّن ولا تُمزَج تكلفة', () async {
      final before = (await db.getProductById(taxed))!.costPrice;
      final r = await run(data.postLandedCostApply(req('POST', '/api/landed-cost/apply',
          sheet(gid: 's3', allocations: allocs(aAmount: 25, aNew: 3.5)))));
      expectMismatch(r, 'allocations[0].allocatedAmount');
      expect(r.$2['fields'], contains('allocations[0].newUnitCost'));
      expect(await db.select(db.landedCostSheets).get(), isEmpty);
      expect(await db.select(db.landedCostItems).get(), isEmpty);
      expect(await db.select(db.landedCostAllocations).get(), isEmpty);
      expect((await db.getProductById(taxed))!.costPrice, before);
    });

    test('إجمالي تكلفة مُتلاعَب به ⇒ 422', () async {
      final r = await run(data.postLandedCostApply(req('POST', '/api/landed-cost/apply',
          sheet(gid: 's4', extra: {'totalAdditionalCost': 5.0}))));
      expectMismatch(r, 'totalAdditionalCost');
      expect(await db.select(db.landedCostSheets).get(), isEmpty);
    });
  });

  group('[DEFECT-067] سندُ إدخال/إخراج مخزنيّ', () {
    Map<String, dynamic> bond(String type, List<Map<String, dynamic>> items,
            {Map<String, dynamic> h = const {}}) =>
        {
          'globalId': 'trust-bond-${++seq}',
          'type': type,
          'warehouseId': warehouseId,
          'items': items,
          ...h,
        };
    Future<int> bonds() async => (await db.select(db.inventoryBonds).get()).length;

    test('إدخال: التكلفة مُدخَلة والقيمة مشتقّة (كمية × تكلفة)', () async {
      final r = await run(data.postInventoryBond(req('POST', '/api/inventory/bonds',
          bond('in', [
            {'productId': other, 'quantity': 5.0, 'unitCost': 8.0}
          ], h: {'totalValue': 40.0}))));
      expect(r.$1, 200, reason: '${r.$2}');
      final je = await (db.select(db.journalEntries)
            ..where((e) => e.referenceType.equals('inventory_bond')))
          .get();
      expect(je, hasLength(1));
      expect(await stock(other), 5);
    });

    test('م-ح-47: إدخال والحساب المقابل غير مربوط ⇒ يفشل ولا يُخزَّن سند ولا مخزون ولا قيد', () async {
      final code = AccountingDao.accountPurposes['inventory_surplus']!;
      await db.customStatement("DELETE FROM account_mappings WHERE purpose = 'inventory_surplus'");
      await db.customStatement("UPDATE accounts SET code = '$code-x' WHERE code = '$code'");
      final r = await run(data.postInventoryBond(req('POST', '/api/inventory/bonds',
          bond('in', [
            {'productId': other, 'quantity': 5.0, 'unitCost': 8.0}
          ], h: {'totalValue': 40.0}))));
      expect(r.$1, isNot(200), reason: 'كان يُحفظ السند بلا قيد: ${r.$2}');
      expect(await bonds(), 0);
      expect(await stock(other), 0);
      expect(await db.select(db.journalEntries).get().then((l) => l.where((e) => e.referenceType == 'inventory_bond')), isEmpty);
    });

    test('إدخال بقيمة كلّية مُتلاعَب بها أو تكلفة سالبة ⇒ 422 ولا يُخزَّن شيء', () async {
      final bad = await run(data.postInventoryBond(req('POST', '/api/inventory/bonds',
          bond('in', [
            {'productId': other, 'quantity': 5.0, 'unitCost': 8.0}
          ], h: {'totalValue': 41.0}))));
      expectMismatch(bad, 'totalValue');
      final neg = await run(data.postInventoryBond(req('POST', '/api/inventory/bonds',
          bond('in', [
            {'productId': other, 'quantity': 5.0, 'unitCost': -8.0}
          ]))));
      expectMismatch(neg, 'items[0].unitCost');
      expect(await bonds(), 0);
      expect(await stock(other), 0);
    });

    test('إخراج: تكلفة العميل لا تدخل أبداً — التكلفة من المتوسّط المرجّح cost_price', () async {
      await db.adjustStock(
          productId: other, warehouseId: warehouseId, quantity: 10, type: 'in', unitCost: 6);
      final r = await run(data.postInventoryBond(req('POST', '/api/inventory/bonds',
          bond('out', [
            {'productId': other, 'quantity': 2.0, 'unitCost': 9999.0}
          ], h: {'totalValue': 99999.0}))));
      expect(r.$1, 200, reason: '${r.$2}');
      final item = (await db.select(db.inventoryBondItems).get()).single;
      expect(item.unitCost, isNot(9999.0));
      // DEFECT-028 (قرار المحاسب): المتوسّط المرجّح للمنشأة هو products.cost_price
      // (= 20.000 في التجهيز)؛ متوسّط المستودع (6.000 هنا) حارسٌ لـcost_price=0
      // فقط، فلم يعد أساس السند. كان التوقّع القديم 6.000 (متوسّط المخزن).
      // القيمة المخزَّنة سالبة بإشارة سند الإخراج، فنقارن بالقيمة المطلقة.
      expect(item.unitCost.abs(), closeTo(20.000, 0.001));
      expect(await stock(other), 8);
    });

    test('إخراج: اختلاف التكلفة المرسلة لا يغيّر القيد حين تختلف عن cost_price', () async {
      await db.adjustStock(
          productId: other, warehouseId: warehouseId, quantity: 10, type: 'in', unitCost: 6);
      Future<double> issue(double sentCost, double sentTotal) async {
        final r = await run(data.postInventoryBond(req('POST', '/api/inventory/bonds',
            bond('out', [
              {'productId': other, 'quantity': 1.0, 'unitCost': sentCost}
            ], h: {'totalValue': sentTotal}))));
        expect(r.$1, 200, reason: '${r.$2}');
        final je = await (db.select(db.journalEntries)
              ..where((e) => e.referenceType.equals('inventory_bond'))
              ..orderBy([(e) => OrderingTerm.desc(e.id)])
              ..limit(1))
            .getSingle();
        final lines = await (db.select(db.journalEntryLines)
              ..where((l) => l.entryId.equals(je.id)))
            .get();
        return lines.fold<double>(0, (s, l) => s + l.debit);
      }

      final a = await issue(0.010, 0.010);
      final b = await issue(777.000, 777.000);
      // cost_price = 20.000 ≠ المرسَل (0.010 / 777.000) ≠ متوسط المستودع (6.000)
      expect(a, closeTo(20.000, 0.001));
      expect(b, closeTo(20.000, 0.001));
      expect(await stock(other), 8);
    });
  });

  group('[DEFECT-068] مرتجع مشتريات — التكلفة والإجمالي من الخادم', () {
    test('السطران للصنف نفسه يأخذان تكلفة كل سطر أصلي', () async {
      final invoiceId = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        items: [
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0, productId: taxed, quantity: 2, unitCost: 10, total: 22,
            taxRate: const Value(10), taxAmount: const Value(2),
          ),
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0, productId: taxed, quantity: 2, unitCost: 20, total: 44,
            taxRate: const Value(10), taxAmount: const Value(4),
          ),
        ],
      );
      final result = await run(purchases.postPurchaseReturn(req(
        'POST', '/api/purchases/return', {
          'purchaseId': invoiceId,
          'items': [
            {'productId': taxed, 'returnQuantity': 1, 'unitCost': 10},
            {'productId': taxed, 'returnQuantity': 1, 'unitCost': 20},
          ],
          'totalReturn': 30,
        },
      )));
      expect(result.$1, 200, reason: '${result.$2}');
      final edited = await run(purchases.postPurchaseReturnEdit(req(
        'POST', '/api/purchases/return/edit', {
          'purchaseId': invoiceId,
          'items': [
            {'productId': taxed, 'returnQuantity': 0.5, 'unitCost': 10},
            {'productId': taxed, 'returnQuantity': 0.5, 'unitCost': 20},
          ],
          'totalReturn': 15,
        },
      )));
      expect(edited.$1, 200, reason: '${edited.$2}');
      expect(await stock(taxed), closeTo(3, 0.001));
      final movements = await (db.select(db.stockMovements)
        ..where((m) => m.referenceType.equals('purchase_return'))).get();
      expect(movements.map((m) => m.unitCost).toSet(), {10.0, 20.0});
    });

    test('يرفض تكلفة/إجمالي العميل دون تعديل المخزون، ويقبل الحقول الغائبة محسوبة', () async {
      final invoiceId = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        items: [PurchaseInvoiceItemsCompanion.insert(
          invoiceId: 0, productId: taxed, quantity: 5, unitCost: 10, total: 55,
          taxRate: const Value(10), taxAmount: const Value(5),
        )],
      );
      final beforeStock = await stock(taxed);
      final beforeMovementCount = (await db.select(db.stockMovements).get()).length;
      final tampered = await run(purchases.postPurchaseReturn(req(
        'POST', '/api/purchases/return', {
          'purchaseId': invoiceId,
          'items': [{'productId': taxed, 'returnQuantity': 1, 'unitCost': 900}],
          'totalReturn': 900,
        },
      )));
      expectMismatch(tampered, 'items[0].unitCost');
      expect(await stock(taxed), beforeStock);
      expect((await db.select(db.stockMovements).get()).length, beforeMovementCount);
      final tamperedTotal = await run(purchases.postPurchaseReturn(req(
        'POST', '/api/purchases/return', {
          'purchaseId': invoiceId,
          'items': [{'productId': taxed, 'returnQuantity': 1, 'unitCost': 10}],
          'totalReturn': 900,
        },
      )));
      expectMismatch(tamperedTotal, 'totalReturn');
      expect(await stock(taxed), beforeStock);
      final tamperedEdit = await run(purchases.postPurchaseReturnEdit(req(
        'POST', '/api/purchases/return/edit', {
          'purchaseId': invoiceId,
          'items': [{'productId': taxed, 'returnQuantity': 1, 'unitCost': 900}],
          'totalReturn': 900,
        },
      )));
      expectMismatch(tamperedEdit, 'items[0].unitCost');
      expect(await stock(taxed), beforeStock);
      expect((await db.select(db.stockMovements).get()).length, beforeMovementCount);

      final accepted = await run(purchases.postPurchaseReturn(req(
        'POST', '/api/purchases/return', {
          'purchaseId': invoiceId,
          'items': [{'productId': taxed, 'returnQuantity': 1}],
        },
      )));
      expect(accepted.$1, 200, reason: '${accepted.$2}');
      expect(await stock(taxed), closeTo(beforeStock - 1, 0.001));

      final acceptedSupplied = await run(purchases.postPurchaseReturn(req(
        'POST', '/api/purchases/return', {
          'purchaseId': invoiceId,
          'items': [{'productId': taxed, 'returnQuantity': 1, 'unitCost': 10}],
          'totalReturn': 10,
        },
      )));
      expect(acceptedSupplied.$1, 200, reason: '${acceptedSupplied.$2}');

      final bonusInvoiceId = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        items: [PurchaseInvoiceItemsCompanion.insert(
          invoiceId: 0, productId: other, quantity: 2, unitCost: 0, total: 0,
        )],
      );
      final bonusReturn = await run(purchases.postPurchaseReturn(req(
        'POST', '/api/purchases/return', {
          'purchaseId': bonusInvoiceId,
          'items': [{'productId': other, 'returnQuantity': 1, 'unitCost': 0}],
          'totalReturn': 0,
        },
      )));
      expect(bonusReturn.$1, 200, reason: '${bonusReturn.$2}');
    });
  });

  group('[DEFECT-069] رصيد الطرف لا يُكتب من API', () {
    test('رفض رصيد افتتاحي عند الإنشاء وتجاهل اختلافه عند التعديل', () async {
      final rejected = await run(parties.postParty(req('POST', '/api/parties', {
        'name': 'API opening balance', 'isCustomer': true, 'balance': 45.0,
      })));
      expect(rejected.$1, 422, reason: '${rejected.$2}');
      expect(rejected.$2['code'], 'party_balance_not_writable');
      expect(await (db.select(db.parties)
          ..where((p) => p.name.equals('API opening balance'))).get(), isEmpty);
      final created = await run(parties.postParty(req('POST', '/api/parties', {
        'name': 'API zero balance', 'isCustomer': true,
      })));
      expect(created.$1, 200, reason: '${created.$2}');
      final createdParty = await db.getPartyById(created.$2['serverId'] as int);
      expect(createdParty!.balance, 0);

      await db.adjustPartyBalance(supplierId, 37);
      final updated = await run(parties.putParty(req('PUT', '/api/parties/$supplierId', {
        'name': 'Trust supplier updated', 'balance': 999.0,
      }), '$supplierId'));
      expect(updated.$1, 200, reason: '${updated.$2}');
      final supplier = await db.getPartyById(supplierId);
      expect(supplier!.balance, closeTo(37, 0.001));
      expect(await db.select(db.journalEntries).get(), isEmpty);
    });
  });
}
