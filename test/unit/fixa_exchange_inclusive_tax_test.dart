// FIX-A (ح-4): الاستبدالُ بأسعارٍ شاملةِ الضريبة لا يضيف الضريبةَ مرّةً ثانية.
// المسارُ الحقيقيّ: `exchangeRepositoryProvider` بمزوّدات التطبيق على SQLite.
import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/exchange_repository_impl.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/exchange_settlement.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late ExchangeRepositoryImpl exchange;
  late int productId;
  late int warehouseId;
  late int drawerId;

  setUp(() async {
    DiagnosticLogger.enableTestMode();
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    await db.ensureSystemCashParties();
    final warehouse = (await db.getDefaultWarehouse())!;
    warehouseId = warehouse.id;
    // درجُ الفرع والورديةُ عليه: `resolveRefundSafe` تختار درجَ الفرع، وبلا
    // `branchId` كان الاستبدالُ يصرف من «صندوق الكاشير» المبذور لا من هذا.
    drawerId = await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'FIXA drawer',
        safeType: const Value('cash'),
        isDefault: const Value(true),
        branchId: Value(warehouse.branchId),
        balance: const Value(1000)));
    await db.into(db.shifts).insert(ShiftsCompanion.insert(
        startTime: DateTime.now(),
        userId: 1,
        branchId: Value(warehouse.branchId),
        status: 'open'));
    productId = await db.insertProduct(ProductsCompanion.insert(
        code: 'FIXA-X',
        name: 'صنف',
        salePrice: const Value(100),
        costPrice: const Value(60),
        taxRate: const Value(16),
        trackInventory: const Value(false)));
    container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)]);
    exchange = container.read(exchangeRepositoryProvider);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> inclusive(bool on) =>
      db.setSetting('prices_include_tax', on ? 'true' : 'false');

  CartItemEntity line(double price) => CartItemEntity(
        productId: productId,
        productName: 'صنف',
        productCode: 'FIXA-X',
        quantity: 1,
        unitPrice: price,
        taxRate: 16,
      );

  Future<SalesInvoiceData> invoice(int id) =>
      (db.select(db.salesInvoices)..where((s) => s.id.equals(id))).getSingle();

  Future<double> drawer() async =>
      (await (db.select(db.safes)..where((s) => s.id.equals(drawerId)))
              .getSingle())
          .balance;

  /// بيعةُ 100 الأصلية عبر مسار البيع نفسِه.
  Future<SalesInvoiceData> sell100({required bool pricesIncludeTax}) async {
    final total = pricesIncludeTax ? 100.0 : 116.0;
    final result = await container
        .read(completeSaleUseCaseProvider)
        .execute(SaleRequest(
          items: [line(100)],
          warehouseId: warehouseId,
          userId: 1,
          paymentMethod: 'cash',
          paidAmount: total,
          cashSafeId: drawerId,
          taxPercent: 16,
          pricesIncludeTax: pricesIncludeTax,
        ));
    expect(result.errorMessage, isNull);
    return invoice(result.invoiceId!);
  }

  Future<dynamic> swapInvoiced(SalesInvoiceData original) async {
    final item = (await db.getSalesInvoiceItems(original.id)).single;
    final p = (await db.getProductById(productId))!;
    return exchange.processExchange(
      originalInvoice: original,
      returnQuantities: {item.id: 1},
      returnProductCache: {
        productId: ProductEntity(
            id: p.id,
            name: p.name,
            code: p.code,
            salePrice: p.salePrice,
            costPrice: p.costPrice,
            currentStock: p.currentStock,
            minStock: p.minStock,
            trackInventory: p.trackInventory),
      },
      replacementItems: [line(100)],
      warehouseId: warehouseId,
      userId: 1,
      userName: 'admin',
      taxPercent: 16,
    );
  }

  Future<dynamic> swapNoInvoice() => exchange.processExchange(
        noInvoiceReturnItems: [line(100)],
        replacementItems: [line(50)],
        warehouseId: warehouseId,
        userId: 1,
        userName: 'admin',
        taxPercent: 16,
        managerApproved: true,
      );

  test('شاملة · بفاتورة: إرجاع 100 وأخذ 100 ⇒ الفرق 0.000', () async {
    await inclusive(true);
    final original = await sell100(pricesIncludeTax: true);
    final before = await drawer();
    final r = await swapInvoiced(original);
    final sale = await invoice(r.saleInvoiceId as int);
    expect(sale.total, 100);
    expect(sale.tax, 13.793);
    expect(r.direction, ExchangeCashDirection.none);
    expect(r.difference, 0);
    expect(await drawer(), before);
  });

  test('شاملة · بلا فاتورة: إرجاع 100 وأخذ 50 ⇒ يُردّ 50.000', () async {
    await inclusive(true);
    await sell100(pricesIncludeTax: true);
    final before = await drawer();
    final r = await swapNoInvoice();
    expect(r.returnTotal, 100);
    expect(r.saleTotal, 50);
    expect(r.direction, ExchangeCashDirection.refund);
    expect(r.difference, 50);
    expect(r.drawerSafeId, drawerId);
    expect(await drawer(), before - 50);
    final docs = await (db.select(db.salesInvoices)
          ..orderBy([(s) => OrderingTerm.asc(s.id)]))
        .get();
    expect([for (final d in docs) d.tax], [13.793, 13.793, 6.897]);
  });

  test('غير شاملة: لا يتغيّر رقم (بفاتورة 0 · بلا فاتورة يُردّ 58)', () async {
    await inclusive(false);
    final original = await sell100(pricesIncludeTax: false);
    final invoiced = await swapInvoiced(original);
    expect(invoiced.saleTotal, 116);
    expect(invoiced.difference, 0);
    final noInvoice = await swapNoInvoice();
    expect(noInvoice.returnTotal, 116);
    expect(noInvoice.saleTotal, 58);
    expect(noInvoice.difference, 58);
  });

  test('م-6 في الاستبدال: بديلٌ بـ14.045 مع تقريب 0.05 يُقبل', () async {
    final original = await sell100(pricesIncludeTax: false);
    await db.setSetting('pos_total_rounding', '1');
    final item = (await db.getSalesInvoiceItems(original.id)).single;
    final r = await exchange.processExchange(
      originalInvoice: original,
      returnQuantities: {item.id: 1},
      replacementItems: [line(14.045)],
      warehouseId: warehouseId,
      userId: 1,
      userName: 'admin',
      taxEnabled: false,
    );
    final sale = await invoice(r.saleInvoiceId);
    expect(sale.total, 14.045);
    expect(sale.paid, 14.045);
    expect(sale.roundingAdjustment, 0);
  });
}
