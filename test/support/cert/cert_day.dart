// أداة الثوابت المالية (ت-1): يوم عمل مصغّر بخدمات البرنامج نفسها على أي محرك. لا مستند بـSQL.
//
// 16% شاملة في السعر. الأرقام المتوقعة محسوبة خارج البرنامج (كما في plan.md 3.4):
//   افتتاحي 440.000؛ شراء آجل 153.120؛ أربع فواتير 116.000 ضريبتها 16.000؛ مرتجعات 25.520 ضريبتها 3.520.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/usecases/treasury/create_voucher_usecase.dart';

import '../../helpers/shift_drawer_fixture.dart';
import '../../pg_e2e/pg_world.dart';
import 'cert_plants.dart';

class CertDay {
  CertDay._(this.db, this.services);

  final AppDatabase db;
  final ProviderContainer services;
  late final int user, warehouse, till, bank;
  late final int itemA, itemC, itemW, customer, supplier, shift, creditSale;
  late final PlantTargets targets;

  static Future<CertDay> run(AppDatabase db) async {
    final day = CertDay._(db, PgWorld.services(db));
    await day._setUp();
    await day._trade();
    return day;
  }

  void dispose() => services.dispose();

  Future<void> _setUp() async {
    await db.syncDefaultAccounts();
    final role = await db.into(db.roles).insert(RolesCompanion.insert(name: 'كاشير الاعتماد'));
    for (final p in await db.select(db.permissions).get()) {
      // بلا `treasury_manage`: من يملكها يفتح وردية بلا صندوق مخصَّص، فلا يُعاد حساب متوقعها (C15).
      if (p.code != PermissionCodes.treasuryManage) await db.addPermissionToRole(role, p.id);
    }
    user = await db.createUser(
        username: 'cert_cashier', password: 'cert-only-password', displayName: 'كاشير الاعتماد', roleId: role);
    warehouse = (await db.getDefaultWarehouse())!.id;
    bank = (await db.getDefaultSafeByType('bank'))!.id;
    itemA = await _product('CERT-A', 11.600, 6.000);
    itemC = await _product('CERT-C', 2.320, 1.200);
    itemW = await _product('CERT-W', 9.280, 4.000);
    customer = await db.insertParty(PartiesCompanion.insert(name: 'عميل الاعتماد', isCustomer: const Value(true)));
    supplier = await db.insertParty(PartiesCompanion.insert(
        name: 'مورد الاعتماد', isCustomer: const Value(false), isSupplier: const Value(true)));
    await services.read(inventoryServiceProvider).createOpeningBalanceBond(
      warehouseId: warehouse,
      userId: user,
      items: [
        for (final (p, q, c) in [(itemA, 40.0, 6.000), (itemC, 100.0, 1.200), (itemW, 20.0, 4.000)])
          InventoryBondItemsCompanion.insert(bondId: 0, productId: p, quantity: q, unitCost: Value(c)),
      ],
    );
    till = (await giveTill(db, user))!;
    shift = await db.openShift(user, 0);
  }

  Future<int> _product(String code, double price, double cost) => db.insertProduct(ProductsCompanion.insert(
      code: code, name: 'صنف $code', salePrice: Value(price), costPrice: Value(cost), trackInventory: const Value(true)));

  Future<void> _trade() async {
    final purchase = await buy([
      PurchaseItemParams(
          productId: itemA, quantity: 10, unitCost: 7.200, salePrice: 11.600, taxRate: 16, taxAmount: 11.520),
      PurchaseItemParams(
          productId: itemC, quantity: 50, unitCost: 1.200, salePrice: 2.320, taxRate: 16, taxAmount: 9.600),
    ]);

    final cash = await _sold([line(itemA, 2, 11.600), line(itemC, 3, 2.320)], 30.160);
    creditSale = await _sold([line(itemA, 5, 11.600)], 0, method: 'credit', customerId: customer);
    await _sold([line(itemA, 1, 11.600), line(itemC, 5, 2.320)], 20.880,
        method: 'mixed', cash: 10.880, bank: 10.000, discountPercent: 10);
    final weighed = await _sold([line(itemW, 0.750, 9.280)], 6.960);

    await returnItem(cash, itemA, 1);
    await returnItem(creditSale, itemA, 1);
    final returnDocument = await _returnWithoutInvoice(itemC);

    final vouchers = CreateVoucherUseCase(services.read(treasuryRepositoryProvider));
    final receipt = await vouchers.createReceipt(
        amount: 40, category: 'customers', safeId: till, partyId: customer, userId: user);
    await vouchers.createPayment(amount: 10, category: 'suppliers', safeId: till, partyId: supplier, userId: user);
    await _purchaseReturn(purchase, itemC, 5);

    // المتوقع 30.160 + 10.880 + 6.960 − 11.600 − 2.320 + 40 − 10 = 64.080، والمعدود ناقص 0.440.
    await db.closeShiftWithAudit(shift, 63.640, notes: 'عجز 0.440');

    targets = PlantTargets(
      saleWithReturn: cash,
      returnedProduct: itemA,
      returnedTotal: 11.600,
      returnedTax: 1.600,
      plainSale: weighed,
      plainSaleTotal: 6.960,
      returnDocument: returnDocument,
      customer: customer,
      customerReceipt: receipt,
      shift: shift,
    );
  }

  CartItemEntity line(int product, double quantity, double price) => CartItemEntity(
      productId: product, productName: 'p$product', productCode: 'c$product',
      quantity: quantity, unitPrice: price, taxRate: 16);

  Future<SaleResult> sell(
    List<CartItemEntity> items,
    double paid, {
    String method = 'cash',
    int? customerId,
    double? cash,
    double? bank,
    double discountPercent = 0,
  }) =>
      SalesTransactionOrchestrator(db, services.read(accountingServiceProvider)).completeSalesTransaction(SaleRequest(
        items: items,
        customerId: customerId,
        warehouseId: warehouse,
        userId: user,
        paymentMethod: method,
        paidAmount: paid,
        cashAmount: cash,
        bankAmount: bank,
        cashSafeId: till,
        bankSafeId: this.bank,
        discountPercent: discountPercent,
        taxPercent: 16,
        taxEnabled: true,
        pricesIncludeTax: true,
      ));

  Future<int> _sold(List<CartItemEntity> items, double paid,
      {String method = 'cash', int? customerId, double? cash, double? bank, double discountPercent = 0}) async {
    final r = await sell(items, paid,
        method: method, customerId: customerId, cash: cash, bank: bank, discountPercent: discountPercent);
    return r.invoiceId ?? (throw StateError('رُفض بيع اليوم المصغّر: ${r.errorMessage}'));
  }

  Future<int> buy(List<PurchaseItemParams> items) =>
      services.read(purchasesRepositoryProvider).createInvoice(CreatePurchaseInvoiceParams(
            supplierId: supplier, warehouseId: warehouse, items: items, paid: 0, paymentMethod: 'credit', userId: user));

  Future<void> returnItem(int invoiceId, int product, double quantity, {bool damaged = false}) async {
    final item = (await db.getSalesInvoiceItems(invoiceId)).firstWhere((i) => i.productId == product);
    final p = (await db.getProductById(product))!;
    final done = await services.read(returnsRepositoryProvider).processSalesReturn(
          invoice: (await db.getSalesInvoiceById(invoiceId))!,
          returnQuantities: {item.id: quantity},
          productCache: {
            product: ProductEntity(
                id: p.id, name: p.name, code: p.code, salePrice: p.salePrice, costPrice: p.costPrice,
                currentStock: p.currentStock, minStock: p.minStock, trackInventory: p.trackInventory),
          },
          reason: 'اعتماد',
          isDamaged: damaged,
          userId: user,
          userName: 'كاشير الاعتماد',
        );
    if (!done) throw StateError('رُفض مرتجع الفاتورة $invoiceId');
  }

  /// المرتجع السريع: مستند `sale_type = 'return'` بلا فاتورة أصل، قطعة واحدة بـ2.320.
  Future<int> _returnWithoutInvoice(int product) => db.createSalesInvoice(
        customerId: null,
        warehouseId: warehouse,
        userId: user,
        subtotal: 2.000,
        discount: 0,
        tax: 0.320,
        total: 2.320,
        paid: 2.320,
        paymentMethod: 'cash',
        saleType: 'return',
        cashSafeId: till,
        items: [
          SalesInvoiceItemsCompanion.insert(
              invoiceId: 0, productId: product, quantity: 1, unitPrice: 2.320, total: 2.320,
              taxRate: const Value(16), taxAmount: const Value(0.320), costPrice: const Value(1.200)),
        ],
      );

  Future<void> _purchaseReturn(int purchaseId, int product, double quantity) async {
    final repo = services.read(purchasesRepositoryProvider);
    final it = (await repo.getInvoiceItemsWithProduct(purchaseId)).firstWhere((i) => i.item.productId == product).item;
    await repo.processPurchaseReturn(
      invoice: (await repo.getRawInvoiceById(purchaseId))!,
      reason: 'اعتماد',
      returnItems: [
        PurchaseReturnItem(
            itemId: it.id, productId: product, returnQuantity: quantity, unitCost: it.unitCost,
            taxAmount: it.taxAmount, originalQuantity: it.quantity, quantityInBase: it.quantityInBase),
      ],
    );
  }
}
