// DUP-1 · إعادةُ إرسال البيعة بالـ`globalId` نفسه: نجاحٌ بمعرّف الأصل بلا أثرٍ
// ثانٍ. السيناريوهاتُ واحدةٌ على SQLite وPostgreSQL.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';

import '../../helpers/shift_drawer_fixture.dart';

const _gid = '01900000-0000-7000-8000-00000000d001';

/// [second] — اتصالٌ مستقلٌّ بالقاعدة نفسها (PostgreSQL فقط).
void saleReplayScenarios({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
  AppDatabase Function()? second,
}) {
  late AppDatabase db;
  late ProviderContainer container;
  late SalesTransactionOrchestrator sales;
  late int userId, warehouseId, safeId;

  SalesTransactionOrchestrator orchestratorFor(
      AppDatabase target, ProviderContainer scope) {
    return SalesTransactionOrchestrator(
        target, scope.read(accountingServiceProvider));
  }

  ProviderContainer scopeFor(AppDatabase target) =>
      ProviderContainer(overrides: [databaseProvider.overrideWithValue(target)]);

  setUp(() async {
    StockShortagePolicyService.resetCacheForTest();
    db = await open();
    await db.syncDefaultAccounts();
    container = scopeFor(db);
    sales = orchestratorFor(db, container);
    final roleId = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'dup-replay', isSystemRole: const Value(false)));
    final credit = await (db.select(db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.posPaymentCredit))
          ..limit(1))
        .getSingle();
    await db.addPermissionToRole(roleId, credit.id);
    userId = await db.createUser(
        username: 'dup_replay',
        password: 'dup-replay-pw-1',
        displayName: 'dup',
        roleId: roleId);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    safeId = (await db.getDefaultSafeByType('cash'))!.id;
    await giveTill(db, userId);
    await db.openShift(userId, 0);
    await db.setSetting('enable_negative_sales', 'false');
  });

  tearDown(() async {
    StockShortagePolicyService.resetCacheForTest();
    container.dispose();
    await close();
  });

  Future<int> product(String code, {double stock = 10}) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
        code: code,
        name: 'صنف $code',
        salePrice: const Value(100),
        costPrice: const Value(60),
        trackInventory: const Value(true)));
    await db.adjustStock(
        productId: id,
        warehouseId: warehouseId,
        quantity: stock,
        type: 'in',
        unitCost: 60,
        notes: 'opening');
    return id;
  }

  Future<int> customer(String name, {double creditLimit = 0}) =>
      db.insertParty(PartiesCompanion.insert(
          name: name,
          isCustomer: const Value(true),
          creditLimit: Value(creditLimit)));

  SaleRequest request(int productId,
          {double quantity = 2, int? customerId, bool credit = false}) =>
      SaleRequest(
          items: [
            CartItemEntity(
                productId: productId,
                productName: 'p',
                productCode: 'p',
                quantity: quantity,
                unitPrice: 100)
          ],
          customerId: customerId,
          warehouseId: warehouseId,
          userId: userId,
          paymentMethod: credit ? 'credit' : 'cash',
          paidAmount: credit ? 0 : quantity * 100,
          taxEnabled: false,
          cashSafeId: safeId,
          globalId: _gid);

  /// كلُّ أثرٍ ماليٍّ أو مخزنيٍّ لبيعة.
  Future<Map<String, Object?>> effects() async => {
        'invoices': (await db.select(db.salesInvoices).get()).length,
        'lines': (await db.select(db.salesInvoiceItems).get()).length,
        'movements': (await db.select(db.stockMovements).get()).length,
        'safeTx': (await db.select(db.safeTransactions).get()).length,
        'journals': (await db.select(db.journalEntries).get()).length,
        'safe': (await db.getSafeById(safeId))!.balance,
        'stock': [
          for (final p in await db.select(db.products).get()) p.currentStock
        ],
        'balances': [
          for (final p in await db.select(db.parties).get()) p.balance
        ],
      };

  void expectOriginal(SaleResult replay, SaleResult original) {
    expect(replay.isSuccess, isTrue, reason: replay.errorMessage);
    expect(replay.invoiceId, original.invoiceId);
    expect((replay as SaleSuccess).invoiceNumber,
        (original as SaleSuccess).invoiceNumber);
  }

  test('إعادةُ الإرسال ترجع الأصل بلا أثرٍ ثانٍ، ولو أُغلقت الوردية', () async {
    final p = await product('SEQ');
    final first = await sales.completeSalesTransaction(request(p));
    expect(first.isSuccess, isTrue, reason: first.errorMessage);
    final before = await effects();
    await db.update(db.shifts).write(const ShiftsCompanion(
        status: Value('closed')));
    expectOriginal(await sales.completeSalesTransaction(request(p)), first);
    expect(await effects(), before);
    expect(before['invoices'], 1);
    expect((await db.getProductById(p))!.currentStock, 8);
  });

  test('بيعةٌ آجلة استنفدت المخزونَ والحدَّ الائتمانيّ: إعادتُها تنجح', () async {
    final p = await product('LIM', stock: 2);
    final c = await customer('dup-limit', creditLimit: 200);
    final first = await sales
        .completeSalesTransaction(request(p, customerId: c, credit: true));
    expect(first.isSuccess, isTrue, reason: first.errorMessage);
    final before = await effects();
    expectOriginal(
        await sales
            .completeSalesTransaction(request(p, customerId: c, credit: true)),
        first);
    expect(await effects(), before);
    expect((await db.getPartyById(c))!.balance, 200);
  });

  test('طلبان متزامنان ⇒ نجاحان بفاتورةٍ واحدة والمخزونُ مرّة', () async {
    final p = await product('CON');
    final results = await Future.wait([
      sales.completeSalesTransaction(request(p)),
      sales.completeSalesTransaction(request(p)),
    ]);
    expect(results[0].isSuccess, isTrue, reason: results[0].errorMessage);
    expectOriginal(results[1], results[0]);
    expect((await effects())['invoices'], 1);
    expect((await db.getProductById(p))!.currentStock, 8);
    expect((await db.getSafeById(safeId))!.balance, 200);
  });

  test('المعرّفُ نفسُه لبيعةٍ مختلفة ⇒ خطأٌ صريح بلا أثر', () async {
    final p = await product('MIS');
    final other = await product('MIS2');
    final c = await customer('dup-other');
    final first = await sales.completeSalesTransaction(request(p));
    expect(first.isSuccess, isTrue, reason: first.errorMessage);
    final before = await effects();
    for (final different in [
      request(p, quantity: 3), // إجمالي وكمية
      request(other), // صنف بالإجمالي نفسه
      request(p, customerId: c), // طرف
    ]) {
      final result = await sales.completeSalesTransaction(different);
      expect(result.errorMessage, contains('globalId_conflict'));
    }
    expect(await effects(), before);
  });

  if (second != null) {
    test('اتصالان مستقلّان متزامنان ⇒ فاتورةٌ واحدة', () async {
      final p = await product('TWO', stock: 2);
      final db2 = second();
      final scope2 = scopeFor(db2);
      addTearDown(() async {
        scope2.dispose();
        await db2.close();
      });
      await db2.customSelect('SELECT 1').get();
      final results = await Future.wait([
        sales.completeSalesTransaction(request(p)),
        orchestratorFor(db2, scope2).completeSalesTransaction(request(p)),
      ]);
      expect(results[0].isSuccess, isTrue, reason: results[0].errorMessage);
      expectOriginal(results[1], results[0]);
      expect((await effects())['invoices'], 1);
      expect((await db.getProductById(p))!.currentStock, 0);
      expect((await db.getSafeById(safeId))!.balance, 200);
    });
  }
}
