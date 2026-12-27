// OFFERS-1 — من السلّة إلى القيد: عرضٌ يُطبَّق في `CartController` ثمّ يُباع عبر
// المنسّق الإنتاجيّ: الإجماليّ (ضريبةٌ مضافةٌ وشاملة، خصمُ رأس، ثلاثُ خانات)،
// توازنُ القيد وتكلفةُ البضاعة، ما يُطبَع، المرتجعُ، عدّادُ الاستخدام، وحمولةُ
// جهاز العميل.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/mappers/product_mapper.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/api/server_invoice_math.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';

import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/shift_drawer_fixture.dart';

Future<void> _settle() async {
  for (var i = 0; i < 80; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late AppDatabase db;
  late SalesTransactionOrchestrator orch;
  late AccountingService accounting;
  late ProviderContainer container;
  late CartController cart;
  late int userId;
  late int warehouseId;

  setUp(() async {
    SyncInterceptor.instance = null;
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    accounting = AccountingService(
      DriftAccountingRepository(db),
      _StubParties(),
      _StubTreasury(),
      _StubProducts(),
      _StubInventory(),
      _StubSettings(),
      _StubAudit(),
    );
    orch = SalesTransactionOrchestrator(db, accounting);
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'كاشير', isSystemRole: const Value(false)));
    await grantSalesFlowPermissions(db, roleId);
    userId = await db.createUser(
      username: 'offers1',
      password: 'pw123456',
      displayName: 'كاشير',
      roleId: roleId,
    );
    warehouseId = (await db.getDefaultWarehouse())!.id;
    await giveTill(db, userId);
    await db.openShift(userId, 0);
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      posDefaultTaxRateProvider.overrideWith((ref) async => 0.0),
      enableNegativeSalesProvider.overrideWith((ref) async => true),
    ]);
    cart = container.read(cartControllerProvider.notifier);
  });

  tearDown(() async {
    SyncInterceptor.instance = null;
    container.dispose();
    await db.close();
  });

  Future<int> product(String code, double price, double cost) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: code,
      name: code,
      salePrice: Value(price),
      costPrice: Value(cost),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
        productId: id,
        warehouseId: warehouseId,
        quantity: 100,
        type: 'purchase',
        unitCost: cost);
    return id;
  }

  Future<int> offer(
    String type,
    List<(int, double)> items, {
    double price = 1,
    double? discount,
    int? buy,
    int? get,
    int? maxUses,
    String? barcode,
  }) async {
    final id = await db.into(db.offers).insert(OffersCompanion.insert(
          name: 'O-$type',
          barcode: Value(barcode),
          offerPrice: price,
          offerType: Value(type),
          discountValue: Value(discount),
          buyQuantity: Value(buy),
          getQuantity: Value(get),
          maxUses: Value(maxUses),
        ));
    for (final (p, q) in items) {
      await db.into(db.offerItems).insert(OfferItemsCompanion.insert(
          offerId: id, productId: p, quantity: q));
    }
    return id;
  }

  Future<void> add(int productId, [double quantity = 1]) async {
    cart.addItem((await db.getProductById(productId))!.toEntity(),
        quantity: quantity);
    await _settle();
  }

  CartState state() => container.read(cartControllerProvider);

  Future<SaleResult> sell({
    bool tax = false,
    bool inclusive = false,
    double headerPercent = 0,
    required double paid,
  }) =>
      orch.completeSalesTransaction(SaleRequest(
        items: state().items,
        warehouseId: warehouseId,
        userId: userId,
        paymentMethod: 'cash',
        paidAmount: paid,
        cashAmount: paid,
        discountPercent: headerPercent,
        taxEnabled: tax,
        taxPercent: 16,
        pricesIncludeTax: inclusive,
      ));

  Future<SalesInvoiceData> invoice(int id) =>
      (db.select(db.salesInvoices)..where((s) => s.id.equals(id))).getSingle();

  Future<List<JournalEntryLine>> journal(int invoiceId) async {
    final entries = await (db.select(db.journalEntries)
          ..where((e) => e.referenceId.equals(invoiceId)))
        .get();
    expect(entries, isNotEmpty);
    return (db.select(db.journalEntryLines)
          ..where((l) => l.entryId.isIn([for (final e in entries) e.id])))
        .get();
  }

  double imbalance(List<JournalEntryLine> lines) =>
      lines.fold(0.0, (s, l) => s + l.debit - l.credit);

  Future<double> cogs(List<JournalEntryLine> lines) async {
    final account = (await db.getLeafAccountByPurpose('cogs'))!.id;
    return lines
        .where((l) => l.accountId == account)
        .fold<double>(0, (s, l) => s + l.debit);
  }

  for (final (label, inclusive, total, tax) in [
    ('ضريبة مضافة', false, 11.139, 1.536),
    ('ضريبة شاملة', true, 9.603, 1.325),
  ]) {
    test('نسبة ١٥٪ + خصم رأس ١٠٪ ($label): الإجماليُّ والقيدُ والمطبوع',
        () async {
      final a = await product('A', 1.255, 0.4);
      await offer('percentage', [(a, 1)], discount: 15);
      await add(a, 10);
      // ضريبةُ السطر تأتي من الإعداد العامّ للبيعة.
      final r = await sell(
          tax: true, inclusive: inclusive, headerPercent: 10, paid: total);
      expect(r.isSuccess, isTrue, reason: r.errorMessage);

      final inv = await invoice(r.invoiceId!);
      expect(inv.discount, closeTo(1.067, 1e-9));
      expect(inv.tax, closeTo(tax, 1e-9));
      expect(inv.total, closeTo(total, 1e-9));
      final lines = await journal(r.invoiceId!);
      expect(imbalance(lines), closeTo(0, 1e-9));
      expect(await cogs(lines), closeTo(4.0, 1e-9));

      final printed = (await db.getSalesInvoiceItems(r.invoiceId!)).single;
      expect(printed.unitPrice, 1.067, reason: 'المطبوعُ سعرُ العرض');
      expect(printed.note, contains('O-percentage'));
    });
  }

  test('«اشترِ ٢ واحصل ١»: المخزونُ والتكلفةُ لثلاثٍ والإيرادُ لاثنتين', () async {
    final a = await product('A', 10, 4);
    final offerId = await offer('buy_x_get_y', [(a, 1)], buy: 2, get: 1);
    await add(a, 2);

    final r = await sell(paid: 20);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    final lines = await journal(r.invoiceId!);
    expect(imbalance(lines), closeTo(0, 1e-9));
    expect(await cogs(lines), closeTo(12, 1e-9));
    expect((await invoice(r.invoiceId!)).total, 20);
    expect((await db.getProductById(a))!.currentStock, 97);
    expect((await db.getOfferById(offerId))!.currentUses, 1,
        reason: 'طقمٌ واحدٌ ⇒ استخدامٌ واحد');
  });

  test('بلوغُ حدّ الاستخدام بالبيع يوقف العرضَ تلقائياً وبالباركود', () async {
    final a = await product('A', 10, 4);
    final offerId =
        await offer('percentage', [(a, 1)], discount: 10, maxUses: 1);
    await add(a);
    expect((await sell(paid: 9)).isSuccess, isTrue);
    cart.clearCart();

    await add(a);
    expect(state().items.single.effectivePrice, 10);
    expect(await cart.applyOffer((await db.getOfferById(offerId))!),
        ApplyOfferOutcome.exhausted);
  });

  test('مرتجعٌ جزئيٌّ ثمّ كاملٌ لباقةٍ بخصم رأس لا يردّ أكثر ممّا دُفع', () async {
    final a = await product('A', 10, 4);
    final b = await product('B', 5, 2);
    final offerId = await offer('bundle', [(a, 1), (b, 1)], price: 12);
    expect(await cart.applyOffer((await db.getOfferById(offerId))!),
        ApplyOfferOutcome.added);
    final r = await sell(headerPercent: 10, paid: 10.8);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);

    final returns = ReturnsRepositoryImpl(db, accounting);
    Future<double> refunded() async {
      final rows = await (db.select(db.safeTransactions)
            ..where((t) => t.category.equals('sales_return')))
          .get();
      return rows.fold<double>(0, (s, t) => s + t.amount);
    }

    Future<void> giveBack(int productId) async {
      final item = (await db.getSalesInvoiceItems(r.invoiceId!))
          .firstWhere((i) => i.productId == productId);
      expect(
        await returns.processSalesReturn(
          invoice: await invoice(r.invoiceId!),
          returnQuantities: {item.id: 1},
          productCache: {
            productId: (await db.getProductById(productId))!.toEntity()
          },
          userId: userId,
          userName: 'كاشير',
        ),
        isTrue,
      );
    }

    await giveBack(a); // حصّةُ A من الباقة (٨) ناقصَ ١٠٪
    expect(await refunded(), closeTo(7.2, 1e-9));
    await giveBack(b);
    expect(await refunded(), closeTo(10.8, 1e-9));
  });

  test('جهازُ عميل: حمولةُ بيعةِ العرض تطابق حسابَ الخادم وتحمل معرّفَ العرض',
      () async {
    final a = await product('A', 10, 4);
    final offerId = await offer('percentage', [(a, 1)], discount: 10);
    await add(a, 2);
    // منفذٌ مغلق: الإرسالُ يفشل فتبقى الحمولةُ في صندوق الصادر لتُفحَص.
    NetworkService.instance.setServerAddress('127.0.0.1', port: 1);
    SyncInterceptor.instance = _ClientMode();
    ClientWriteInterceptor.initialize(db);

    final r = await sell(paid: 18);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    var rows = <QueryRow>[];
    for (var i = 0; i < 120 && rows.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      rows = await db.customSelect('select payload from sync_outbox').get();
    }
    final sale = [
      for (final row in rows)
        jsonDecode(row.read<String>('payload')) as Map<String, dynamic>
    ].singleWhere((p) => p.containsKey('items'));
    final math = await computeServerInvoiceMath(
      db,
      [
        for (final item in (sale['items'] as List).cast<Map<String, dynamic>>())
          (productId: item['productId'] as int, data: item)
      ],
      (sale['discount'] as num).toDouble(),
    );
    expect(math.totals.total, closeTo((sale['total'] as num).toDouble(), 1e-9));
    expect([for (final i in sale['items'] as List) (i as Map)['offerId']],
        [offerId]);
    expect((await db.getOfferById(offerId))!.currentUses, 1);
  });
}

class _ClientMode implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;
  @override
  bool get isMirrorModeImpl => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubAudit implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _StubParties implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _StubTreasury implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
          String referenceType, int referenceId) async =>
      [];

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _StubProducts implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _StubInventory implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _StubSettings implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
