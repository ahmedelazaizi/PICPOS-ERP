// ح12: مرتجع شراء بطلبين متزامنين. ر2: فاتورةٌ تُباع أثناء نسخة الصيانة.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/admin/data_wipe_service.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';

void defineRev3OpsCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late int warehouseId;
  late int userId;
  late int product;

  setUp(() async {
    db = await open();
    await db.syncDefaultAccounts();
    final warehouse = (await db.getDefaultWarehouse())!;
    warehouseId = warehouse.id;
    userId = (await db.select(db.users).get())
        .firstWhere((u) => u.username == 'admin')
        .id;
    await (db.update(db.safes)..where((s) => s.safeType.equals('cash'))).write(
        SafesCompanion(
            branchId: Value(warehouse.branchId), balance: const Value(1000)));
    await db.into(db.shifts).insert(ShiftsCompanion.insert(
        startTime: DateTime.now(),
        userId: userId,
        branchId: Value(warehouse.branchId),
        status: 'open'));
    product = await db.insertProduct(ProductsCompanion.insert(
        code: 'REV3-OPS',
        name: 'rev3 ops',
        salePrice: const Value(20),
        costPrice: const Value(10),
        trackInventory: const Value(true)));
  });
  tearDown(() => close());

  Future<double> stock() async =>
      (await db.getProductById(product))!.currentStock;
  Future<double> cashBalance() async => FinancialUtils.round(
      (await db.getDefaultSafeByType('cash'))!.balance);
  Future<int> buy(double qty) async {
    final supplier = await db.insertParty(PartiesCompanion.insert(
        name: 'rev3 مورد',
        isCustomer: const Value(false),
        isSupplier: const Value(true)));
    return db.createPurchaseInvoice(
      supplierId: supplier,
      warehouseId: warehouseId,
      userId: userId,
      paid: qty * 10,
      paymentMethod: 'cash',
      items: [
        PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: product,
            quantity: qty,
            unitCost: 10,
            total: qty * 10),
      ],
    );
  }

  test('ح12: طلبان متزامنان بالمعرّف نفسه يخرجان وحدةً واحدة', () async {
    final purchase = await buy(5);
    final api = ApiPurchaseHandler(db, {});
    final stockBefore = await stock();
    final cashBefore = await cashBalance();
    Future<(int, String)> send() async {
      final res = await api.postPurchaseReturn(Request(
          'POST', Uri.parse('http://host/api/purchases/return'),
          body: jsonEncode({
            'purchaseId': purchase,
            'globalId': 'rev3-pret-1',
            'returnGlobalId': 'rev3-pret-1',
            'items': [
              {'productId': product, 'returnQuantity': 1},
            ],
          }),
          context: {ApiUserCtx.userIdKey: userId}));
      return (res.statusCode, await res.readAsString());
    }

    final answers = await Future.wait([send(), send()]);

    for (final (status, body) in answers) {
      expect(status, 200, reason: body);
    }
    expect(await stock(), closeTo(stockBefore - 1, 0.0005));
    expect(await cashBalance(), closeTo(cashBefore + 10, 0.0005));
  });

  test('ر2: فاتورةٌ تُباع أثناء النسخة ⇒ لا حذف', () async {
    var sold = 0;
    final service = DataWipeService(
      db,
      userId: userId,
      userName: 'admin',
      backup: (_) async {
        // The host keeps serving devices while the copy is written.
        sold = await db.createSalesInvoice(
          invoiceNumber: 'REV3-DURING-BACKUP',
          warehouseId: warehouseId,
          userId: userId,
          subtotal: 20,
          discount: 0,
          tax: 0,
          total: 20,
          paid: 20,
          paymentMethod: 'cash',
          items: [
            SalesInvoiceItemsCompanion.insert(
                invoiceId: 0,
                productId: product,
                quantity: 1,
                unitPrice: 20,
                total: 20),
          ],
        );
        return 'backup-path';
      },
    );
    await buy(5);

    final result =
        await service.runMaintenance(MaintenanceOperation.deleteSales);

    expect(result.ok, isFalse);
    expect(await db.getSalesInvoiceById(sold), isNotNull);
  });
}
