// ACC-1: مخالفات محاسبية كشفتها أداة الثوابت. الحالاتُ نفسُها على SQLite
// (`test/integration/acc1_accounting_findings_test.dart`) وPostgreSQL
// (`test/integration_pg/acc1_accounting_findings_pg_test.dart`).
//
//  (1) لكلِّ مرتجعٍ تالفٍ قيدُ إتلافه، وإعادةُ الحدثِ نفسِه لا تُضاعف.
//  (2) قيمةُ المخزون الداخل بفاتورة شراء = مدينُ المخزون في قيدها بالفلس،
//      ويبقى التساوي بعد البيع والمرتجع والإلغاء والتعديل.
//  (4) فاتورةُ الشراء على الرئيسي أو المستقل لا تترك صفاً في الصندوق الصادر.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/purchases_repository_impl.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/purchase_return_cancel_service.dart';
import 'package:shelf/shelf.dart';

import '../../helpers/rounding_inventory_stubs.dart';

typedef Line = ({int product, double qty, double unitCost});

void defineAcc1Cases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late int warehouseId;
  late int userId;
  late int supplierId;
  late PurchasesRepositoryImpl purchases;
  late ApiPurchaseHandler api;
  var seq = 0;

  setUp(() async {
    DiagnosticLogger.enableTestMode();
    db = await open();
    await db.syncDefaultAccounts();
    final warehouse = (await db.getDefaultWarehouse())!;
    warehouseId = warehouse.id;
    userId = (await db.select(db.users).get())
        .firstWhere((u) => u.username == 'admin')
        .id;
    await (db.update(db.safes)..where((s) => s.safeType.equals('cash')))
        .write(const SafesCompanion(isDefault: Value(false)));
    await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'ACC1 drawer',
        safeType: const Value('cash'),
        isDefault: const Value(true),
        branchId: Value(warehouse.branchId),
        balance: const Value(1000)));
    await db.into(db.shifts).insert(ShiftsCompanion.insert(
        startTime: DateTime.now(),
        userId: userId,
        branchId: Value(warehouse.branchId),
        status: 'open'));
    supplierId = await db.insertParty(PartiesCompanion.insert(
        name: 'مورد ACC1',
        isCustomer: const Value(false),
        isSupplier: const Value(true)));
    purchases = PurchasesRepositoryImpl(db, buildRoundingAccountingService(db));
    api = ApiPurchaseHandler(db, {});
  });

  tearDown(() => close());

  Future<int> product() => db.insertProduct(ProductsCompanion.insert(
      code: 'ACC1-${++seq}',
      name: 'صنف $seq',
      salePrice: const Value(20),
      costPrice: const Value(0),
      trackInventory: const Value(true)));

  PurchaseInvoiceItemsCompanion item(Line l) =>
      PurchaseInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: l.product,
          quantity: l.qty,
          unitCost: l.unitCost,
          total: FinancialUtils.round(l.qty * l.unitCost));

  Future<int> buy(List<Line> lines, {double discount = 0}) =>
      db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        userId: userId,
        paid: 0,
        paymentMethod: 'credit',
        discount: discount,
        items: [for (final l in lines) item(l)],
      );

  Future<int> sell(int productId, double qty) => db.createSalesInvoice(
        invoiceNumber: 'ACC1-S-${++seq}',
        warehouseId: warehouseId,
        userId: userId,
        subtotal: qty * 20,
        discount: 0,
        tax: 0,
        total: qty * 20,
        paid: qty * 20,
        paymentMethod: 'cash',
        items: [
          SalesInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: productId,
              quantity: qty,
              unitPrice: 20,
              total: qty * 20),
        ],
      );

  Future<void> damagedReturn(int invoiceId, double qty) async {
    final it = (await db.getSalesInvoiceItems(invoiceId)).single;
    final p = (await db.getProductById(it.productId))!;
    final ok = await ReturnsRepositoryImpl(db, buildRoundingAccountingService(db))
        .processSalesReturn(
      invoice: (await db.getSalesInvoiceById(invoiceId))!,
      returnQuantities: {it.id: qty},
      productCache: {
        p.id: ProductEntity(
            id: p.id,
            name: p.name,
            code: p.code,
            salePrice: p.salePrice,
            costPrice: p.costPrice,
            currentStock: p.currentStock,
            minStock: p.minStock,
            trackInventory: p.trackInventory),
      },
      reason: 'تالف',
      userId: userId,
      userName: 'admin',
      isDamaged: true,
    );
    expect(ok, isTrue);
  }

  /// مدينُ كلِّ قيدِ إتلافٍ على [invoiceId]، بترتيب ترحيلها.
  Future<List<double>> damageEntries(int invoiceId) async {
    final entries = (await db.select(db.journalEntries).get())
        .where((e) =>
            e.referenceType == 'sales_return_damaged' &&
            e.referenceId == invoiceId)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final lines = await db.select(db.journalEntryLines).get();
    return [
      for (final e in entries)
        FinancialUtils.round(lines
            .where((l) => l.entryId == e.id)
            .fold<double>(0, (s, l) => s + l.debit)),
    ];
  }

  /// قيمةُ دفتر الحركات = حسابات المخزون، وكلتاهما [value]، بالفلس.
  Future<void> expectBooks(double value, String when,
      {bool valuation = true}) async {
    final r = (await db.getInventoryGlReconciliation())!;
    final figures = '$when: ledger=${r.glBalance} movements='
        '${r.movementBookValue} valuation=${r.reportValue}';
    expect(FinancialUtils.round(r.glBalance), value, reason: figures);
    expect(r.movementVsGlDeltaMinor, 0, reason: figures);
    if (valuation) expect(r.ledgerVsValuationDeltaMinor, 0, reason: figures);
  }

  Future<double> supplierBalance() async =>
      FinancialUtils.round((await db.getPartyById(supplierId))!.balance);

  Future<double> supplierReturn(int purchaseId, Map<int, double> qty) async =>
      purchases.processPurchaseReturn(
        invoice: (await db.getPurchaseInvoiceById(purchaseId))!,
        reason: 'ACC1',
        returnItems: [
          for (final pi in await db.getPurchaseInvoiceItemsWithProduct(purchaseId))
            if (qty.containsKey(pi.item.productId))
              PurchaseReturnItem(
                itemId: pi.item.id,
                productId: pi.item.productId,
                returnQuantity: qty[pi.item.productId]!,
                unitCost: pi.item.unitCost,
                taxAmount: pi.item.taxAmount,
                originalQuantity: pi.item.quantity,
              ),
        ],
      );

  Future<int> hostReturn(String path, int purchaseId, List<Map<String, dynamic>> items,
      {double? total}) async {
    final request = Request('POST', Uri.parse('http://localhost/api/purchases/$path'),
        body: jsonEncode({
          'purchaseId': purchaseId,
          'items': items,
          if (total != null) 'totalReturn': total,
        }),
        headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: userId});
    final response = await (path == 'return'
        ? api.postPurchaseReturn(request)
        : api.postPurchaseReturnEdit(request));
    if (response.statusCode != 200) {
      // ignore: avoid_print
      print('[ACC1] $path ${response.statusCode}: ${await response.readAsString()}');
    }
    return response.statusCode;
  }

  group('(1) المرتجع التالف', () {
    test('مرتجعان تالفان من الفاتورة نفسها: قيدا إتلاف، والمخزون = الأستاذ',
        () async {
      final p = await product();
      await buy([(product: p, qty: 10, unitCost: 6.24)]);
      final sale = await sell(p, 4);
      await damagedReturn(sale, 1);
      expect(await damageEntries(sale), [6.24]);
      await damagedReturn(sale, 2);

      expect(await damageEntries(sale), [6.24, 12.48]);
      expect((await db.getProductById(p))!.currentStock, 6);
      await expectBooks(37.44, 'بعد التالف الثاني');
    });

    test('إعادة الحدث نفسه لا تُضاعف قيد الإتلاف', () async {
      final p = await product();
      await buy([(product: p, qty: 10, unitCost: 6.24)]);
      final sale = await sell(p, 4);
      final invoice = (await db.getSalesInvoiceById(sale))!;
      Future<void> post(String voucher) => db.postSalesReturnDamagedJournal(
          invoice, 6.24, returnEventId: voucher);

      await post('SRET-1');
      await post('SRET-1');
      expect(await damageEntries(sale), [6.24]);
      await post('SRET-2');
      await post('SRET-1');
      expect(await damageEntries(sale), [6.24, 6.24]);
    });

    test('تغيّرت تكلفة الصنف بين البيع والمرتجع: الحركة بقيمة القيد', () async {
      final p = await product();
      await buy([(product: p, qty: 10, unitCost: 10)]);
      final sale = await sell(p, 2);
      await buy([(product: p, qty: 8, unitCost: 20)]);
      await damagedReturn(sale, 1);

      expect(await damageEntries(sale), [10]);
      await expectBooks(240, 'تالف بعد شراء أغلى');
    });
  });

  group('(2) تكلفة وحدة الشراء', () {
    const carton = 10 / 12;

    test('كرتونة 12 بـ10.000 تدخل 10.000 وتخرج 10.000', () async {
      final p = await product();
      final id = await buy([(product: p, qty: 12, unitCost: carton)]);
      await expectBooks(10, 'بعد الشراء');
      expect((await db.getPurchaseInvoiceItems(id)).single.total, 10);
      final bin = (await db.select(db.inventoryBalances).get())
          .singleWhere((b) => b.productId == p);
      expect(FinancialUtils.round(bin.quantity * bin.averageCost), 10);
      expect((await db.getProductById(p))!.salePrice, 20);

      await sell(p, 12);
      await expectBooks(0, 'بعد بيعها كلها');
    });

    test('سطور بخصم مستند لا يقبل القسمة', () async {
      final a = await product(), b = await product(), c = await product();
      await buy([
        (product: a, qty: 7, unitCost: 3.333),
        (product: b, qty: 11, unitCost: 1.117),
        (product: c, qty: 10000, unitCost: 0.0124),
      ], discount: 5.001);
      // 23.331 + 12.287 + 124.000 − 5.001
      await expectBooks(154.617, 'شراء بخصم');
    });

    test('إلغاء الفاتورة يصفّر المخزون والأستاذ', () async {
      final p = await product();
      final id = await buy([(product: p, qty: 12, unitCost: carton)]);
      await db.voidPurchaseInvoice(id, deletedBy: userId);
      await expectBooks(0, 'بعد الإلغاء', valuation: false);
      expect(await supplierBalance(), 0);
    });

    // مع مخزونٍ سابقٍ بتكلفةٍ أخرى يبقى DEFECT-181 (ت0-4) كما هو: ينتظر ت-1.
    test('تعديل فاتورة لا تقبل القسمة', () async {
      final p = await product();
      final id = await buy([(product: p, qty: 7, unitCost: 20 / 7)]);
      await expectBooks(20, 'قبل التعديل');
      await db.updatePurchaseInvoice(
        invoiceId: id,
        supplierId: supplierId,
        warehouseId: warehouseId,
        items: [item((product: p, qty: 7, unitCost: 25 / 7))],
        paid: 0,
        paymentMethod: 'credit',
        userId: userId,
      );
      await expectBooks(25, 'بعد التعديل');
      expect(await supplierBalance(), 25);
    });

    test('مرتجع الكرتونة قطعةً قطعة يردّ 10.000 كاملة', () async {
      final p = await product();
      final id = await buy([(product: p, qty: 12, unitCost: carton)]);
      var refunded = 0.0;
      for (var i = 1; i <= 12; i++) {
        refunded += await supplierReturn(id, {p: 1});
        await expectBooks(FinancialUtils.round(10 - refunded), 'مرتجع $i',
            valuation: false);
      }
      expect(FinancialUtils.round(refunded), 10);
      expect(await supplierBalance(), 0);
    });

    test('إلغاء مرتجع الشراء يعيد القيمة نفسها ولو تغيّر المتوسط', () async {
      final p = await product();
      await buy([(product: p, qty: 5, unitCost: 4)]);
      final id = await buy([(product: p, qty: 12, unitCost: carton)]);
      await supplierReturn(id, {p: 5});
      await expectBooks(25.833, 'بعد المرتجع');
      await PurchaseReturnCancelService(db, purchases)
          .cancel(invoiceId: id, reason: 'ACC1', userId: userId);
      await expectBooks(30, 'بعد إلغاء المرتجع');
      expect(await supplierBalance(), 30);
    });

    test('على الرئيسي: مرتجع جهاز فرعي ثم تعديله ثم إلغاؤه', () async {
      final p = await product();
      final id = await buy([(product: p, qty: 12, unitCost: carton)]);
      Map<String, dynamic> line(double qty) =>
          {'productId': p, 'returnQuantity': qty, 'unitCost': 0.833};

      expect(await hostReturn('return', id, [line(1)], total: 0.833), 200);
      expect(await hostReturn('return', id, [line(1)], total: 0.833), 200);
      await expectBooks(8.333, 'مرتجعان', valuation: false);
      expect(await supplierBalance(), 8.333);

      expect(await hostReturn('return/edit', id, [line(5)], total: 4.167), 200);
      await expectBooks(5.833, 'بعد التعديل', valuation: false);
      expect(await supplierBalance(), 5.833);

      expect(await hostReturn('return/edit', id, [line(0)], total: 0), 200);
      await expectBooks(10, 'بعد الإلغاء');
      expect(await supplierBalance(), 10);
    });

    test('على الرئيسي: مجموع عميل قديم غير مقرَّب لسطور كثيرة لا يُرفض', () async {
      final products = [for (var i = 0; i < 20; i++) await product()];
      final id = await buy(
          [for (final p in products) (product: p, qty: 3, unitCost: 0.1 / 3)]);
      final status = await hostReturn('return', id, [
        for (final p in products)
          {'productId': p, 'returnQuantity': 1, 'unitCost': 0.1 / 3},
      ], total: 20 * 0.1 / 3);
      expect(status, 200);
      await expectBooks(1.34, 'عشرون سطراً', valuation: false);
    });

    test('سطران للصنف نفسه: مرتجع الأول لا يغيّر حصة الثاني', () async {
      final p = await product();
      final id = await buy([
        (product: p, qty: 3, unitCost: 10 / 3),
        (product: p, qty: 3, unitCost: 20 / 3),
      ]);
      Map<String, dynamic> line(double qty) => {'productId': p, 'returnQuantity': qty};
      expect(await hostReturn('return', id, [line(3), line(1)]), 200);
      await expectBooks(13.333, 'الأول كاملاً وواحدة من الثاني', valuation: false);
      expect(await hostReturn('return', id, [line(0), line(2)]), 200);
      await expectBooks(0, 'الباقي', valuation: false);
      expect(await supplierBalance(), 0);
    });

    test('سطران للصنف نفسه بتكلفتين متقاربتين: إلغاء المرتجع يعيد كل ما رُدّ',
        () async {
      final p = await product();
      final id = await buy([
        (product: p, qty: 3, unitCost: 10 / 3),
        (product: p, qty: 1, unitCost: 3.333),
      ]);
      Map<String, dynamic> line(double qty) => {'productId': p, 'returnQuantity': qty};
      expect(await hostReturn('return', id, [line(1)]), 200);
      expect(await hostReturn('return', id, [line(1)]), 200);
      await expectBooks(6.667, 'قطعتان', valuation: false);

      expect(await hostReturn('return/edit', id, [line(0), line(0)]), 200);
      await expectBooks(13.333, 'بعد الإلغاء');
      expect((await db.getProductById(p))!.currentStock, 4);
      expect(await supplierBalance(), 13.333);
    });

    test('على الرئيسي: مجموع مرتجع بالتكلفة المعروضة يُقبل والقيد بالدقيقة',
        () async {
      final p = await product();
      final id = await buy([(product: p, qty: 3000, unitCost: 10 / 3)]);
      Map<String, dynamic> line(double cost) =>
          {'productId': p, 'returnQuantity': 1000, 'unitCost': cost};
      expect(await hostReturn('return', id, [line(3.333)], total: 3330), 422);
      expect(await hostReturn('return', id, [line(3.333)], total: 3333), 200);
      await expectBooks(6666.667, 'بعد المرتجع', valuation: false);
      expect(await supplierBalance(), 6666.667);
    });

    test('على الرئيسي: تعديل الكمية مع ردّ التكلفة المعروضة', () async {
      final p = await product();
      final id = await buy([(product: p, qty: 3, unitCost: 10 / 3)]);
      final response = await api.putPurchase(
          Request('PUT', Uri.parse('http://localhost/api/purchases/$id'),
              body: jsonEncode({
                'supplierId': supplierId,
                'warehouseId': warehouseId,
                'paid': 0,
                'paymentMethod': 'credit',
                'items': [
                  {'productId': p, 'quantity': 6, 'unitCost': 3.333, 'taxRate': 0},
                ],
              }),
              context: {ApiUserCtx.userIdKey: userId}),
          '$id');
      expect(response.statusCode, 200);
      await expectBooks(20, 'بعد التعديل');
      expect(await supplierBalance(), 20);
    });
  });

  group('(4) الصندوق الصادر', () {
    test('فاتورة الشراء على الرئيسي أو المستقل لا تترك صفاً', () async {
      final p = await product();
      await buy([(product: p, qty: 2, unitCost: 3)]);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });
  });
}
