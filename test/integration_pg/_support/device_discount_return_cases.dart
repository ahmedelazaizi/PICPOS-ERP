// ن1 (مراجعة إصلاحات int45، 2026-12-29): بيعٌ من جهازٍ بخصم سطر 10% على 5.000، ثم
// سحبٌ، ثم مرتجعٌ من الجهاز. جهازٌ حقيقي عبر HTTP؛ الرئيسي SQLite، أو PostgreSQL
// بـ[mainDb]. الرئيسي يحفظ خصم السطر نسبةً، والسحبُ ينزلها كما هي.
import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/exchange_repository_impl.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';

import '../../helpers/fleet_harness.dart';
import '../../helpers/shift_drawer_fixture.dart';

/// Submitting to the main posts nothing on the device: any call here is a bug.
class _NoAccounting extends Fake implements AccountingService {}

void deviceDiscountReturnCases({AppDatabase? Function()? mainDb}) {
  setUpAll(() => HttpOverrides.global = null);

  late Fleet fleet;
  late int productId, warehouseId, signedIn;
  late String productGid;

  /// أسطرُ المرتجع كما خرجت من الجهاز.
  late List<Map<String, dynamic>> sent;

  AppDatabase main() => fleet.main.db;
  AppDatabase device() => fleet.accountant.db;

  setUp(() async {
    sent = [];
    fleet = await Fleet.startMain(
        mainDb: mainDb?.call(),
        extraShim: (inner) => (req) async {
              if (req.method != 'POST' ||
                  !const ['api/sales/return', 'api/sales/exchange']
                      .contains(req.url.path)) {
                return inner(req);
              }
              final text = await req.readAsString();
              final body = jsonDecode(text) as Map<String, dynamic>;
              for (final leg in body['returnLegs'] as List? ?? [body]) {
                for (final item in (leg as Map)['items'] as List) {
                  sent.add((item as Map).cast<String, dynamic>());
                }
              }
              return inner(req.change(body: text));
            });
    await fleet.useMain();
    await Fleet.grantPermissions(main(), 'محاسب', const [
      PermissionCodes.salesCreate,
      PermissionCodes.salesReturnCreate,
      PermissionCodes.posDiscount,
      PermissionCodes.posReturn,
      PermissionCodes.posExchange,
      PermissionCodes.posShiftOpen,
    ]);
    warehouseId = (await main().select(main().warehouses).get()).first.id;
    productId = await main().insertProduct(ProductsCompanion.insert(
        code: 'N1-P',
        name: 'صنف خصم',
        salePrice: const Value(5),
        costPrice: const Value(3),
        trackInventory: const Value(true)));
    await main().setProductTaxExempt(productId, true);
    productGid = (await main().getProductById(productId))!.globalId!;
    await main().adjustStock(
        productId: productId,
        warehouseId: warehouseId,
        quantity: 100,
        type: 'in',
        unitCost: 3);
    final ready =
        await fleet.installClient(fleet.accountant, 'accountant', kAcctPw);
    expect(ready.ok, isTrue, reason: '${fleet.accountant.report}');
    await fleet.login(fleet.accountant, 'accountant', kAcctPw);
    signedIn = SyncInterceptor.currentUserId!;
    await giveTill(device(), signedIn);
    await device().openShift(signedIn, 0, branchId: fleet.branch1);
  });
  tearDown(() => fleet.dispose());

  /// Until [done], and until the main has answered: it is served in this
  /// process and holds the process-wide mode while it serves.
  Future<void> waitFor(Future<bool> Function() done) async {
    var ready = false;
    for (var i = 0; i < 600 && !ready; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 50));
      ready = await done() && SyncInterceptor.isClientMode;
    }
    expect(ready, isTrue, reason: 'nothing reached the main');
    await fleet.settle();
  }

  /// [units] sold at 5.000 less 10%, and the invoice as the device pulls it.
  Future<SalesInvoiceData> sold(double units) async {
    final gross = units * 5, net = units * 4.5;
    expect(
        await ClientWriteInterceptor.submitSale({
          'invoiceNumber': 'N1-S',
          'globalId': 'n1-sale',
          'subtotal': gross,
          'discount': gross - net,
          'tax': 0.0,
          'total': net,
          'paid': net,
          'paymentMethod': 'cash',
          'cashAmount': net,
          'warehouseId': warehouseId,
          'branchId': fleet.branch1,
          'userId': signedIn,
          'items': [
            {
              'productId': productId,
              'productGlobalId': productGid,
              'quantity': units,
              'unitPrice': 5.0,
              'discount': 10.0,
              'taxRate': 0.0,
              'taxAmount': 0.0,
              'total': net,
            },
          ],
        }),
        isNotNull);
    await fleet.deltaPull(fleet.accountant,
        ['products', 'sales_invoices', 'sales_invoice_items']);
    await fleet.settle();
    final sale = await (device().select(device().salesInvoices)
          ..where((s) => s.globalId.equals('n1-sale')))
        .getSingle();
    final line = (await device().getSalesInvoiceItems(sale.id)).single;
    expect((line.discount, line.total), (10.0, net));
    return sale;
  }

  Future<void> giveBack(SalesInvoiceData sale, double units,
      {bool full = false}) async {
    final line = (await device().getSalesInvoiceItems(sale.id)).single;
    expect(
        await ReturnsRepositoryImpl(device(), _NoAccounting())
            .processSalesReturn(
          invoice: sale,
          returnQuantities: {line.id: units},
          productCache: const {},
          userId: signedIn,
          userName: 'accountant',
          isFullReturn: full,
        ),
        isTrue);
  }

  Future<List<SalesInvoiceData>> returnsOnMain() =>
      (main().select(main().salesInvoices)
            ..where((s) => s.saleType.equals('return')))
          .get();

  Future<void> expectReturned(double value) async {
    expect(sent.map((l) => (l['total'], l['discount'])), [(value, 10.0)],
        reason: 'ما أرسله الجهاز');
    final back = (await returnsOnMain()).single;
    expect((back.total, back.paid), (value, value));
    expect((await main().getSalesInvoiceItems(back.id)).single.total, value);
  }

  test('متصلاً: يُقبل بـ4.500', () async {
    final sale = await sold(1);
    await giveBack(sale, 1, full: true);
    await waitFor(() async => (await returnsOnMain()).isNotEmpty);
    await expectReturned(4.5);
  });

  test('مقطوعاً: يصل بعد عودة الرئيسي ولا يصير مرفوضاً؛ واحدةٌ من ثلاث',
      () async {
    final sale = await sold(3);
    await fleet.mainDown();
    await fleet.login(fleet.accountant, 'accountant', kAcctPw);
    await giveBack(sale, 1);
    await fleet.mainUp();
    await fleet.startWorker(fleet.accountant);
    await fleet.drain(fleet.accountant);
    final row = (await device().getAllSyncItems())
        .singleWhere((o) => o.targetTable == 'sales_returns');
    expect(row.status, 'synced', reason: '${row.lastError}');
    await expectReturned(4.5);
  });

  test('الاستبدال: المردودُ 4.500 والبديلُ 10.000', () async {
    final sale = await sold(1);
    final line = (await device().getSalesInvoiceItems(sale.id)).single;
    final accounting = _NoAccounting();
    await ExchangeRepositoryImpl(
      device(),
      ReturnsRepositoryImpl(device(), accounting),
      SalesTransactionOrchestrator(device(), accounting),
    ).processExchange(
      originalInvoice: sale,
      returnQuantities: {line.id: 1},
      returnProductCache: {
        productId: ProductEntity(
            id: productId,
            name: 'صنف خصم',
            code: 'N1-P',
            salePrice: 5,
            costPrice: 3,
            currentStock: 0,
            minStock: 0),
      },
      replacementItems: [
        CartItemEntity(
            productId: productId,
            productName: 'صنف خصم',
            productCode: 'N1-P',
            quantity: 2,
            unitPrice: 5),
      ],
      warehouseId: warehouseId,
      userId: signedIn,
      userName: 'accountant',
      taxEnabled: false,
    );
    await waitFor(() async => (await returnsOnMain()).isNotEmpty);
    await expectReturned(4.5);
    expect(
        (await main().select(main().salesInvoices).get()).map((s) => s.total),
        containsAll([4.5, 10.0]));
  });
}
