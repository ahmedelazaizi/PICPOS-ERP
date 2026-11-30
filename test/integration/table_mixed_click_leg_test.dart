// P-1 بند ١: ساق «كليك» في دفع الطاولة المختلط.
//
// الشاشةُ (`table_pos_operations.dart`) لا تُركَّب في اختبارات الويدجت، فيُثبَّت
// الأمران معاً: (أ) مسارُ `processPayment` بمبالغ الحوار نفسِها يحفظ ساقَ كليك
// ويتوازن القيد، (ب) نداءُ الشاشة يمرِّر `result.clickAmount` فعلاً.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/quick_sale_policy_providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/checkout_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ProviderContainer container;
  late ProductEntity pa;

  setUp(() async {
    SyncInterceptor.instance = null;
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final warehouseId = (await db.getDefaultWarehouse())!.id;
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: 'A',
      name: 'صنف A',
      salePrice: const Value(175),
      costPrice: const Value(40),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
      productId: id,
      warehouseId: warehouseId,
      quantity: 100,
      type: 'purchase',
      unitCost: 40,
      notes: 'رصيد',
    );
    pa = ProductEntity(
      id: id,
      code: 'A',
      name: 'صنف A',
      salePrice: 175,
      costPrice: 40,
      currentStock: 100,
      minStock: 0,
      trackInventory: true,
    );
    await db.openShift(1, 0);
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWith((ref) => db),
      branchScopeProvider
          .overrideWith((ref) async => const BranchScope.fullAccess()),
      posDefaultTaxRateProvider.overrideWith((ref) async => 0.16),
    ]);
  });

  tearDown(() async {
    SyncInterceptor.instance = null;
    container.dispose();
    await db.close();
  });

  test('نقد 100 + بطاقة 50 + كليك 25 على 175: الفاتورة بساق كليك 25 ومدفوعها 175',
      () async {
    final cart = container.read(cartControllerProvider.notifier);
    cart.addItem(pa, quantity: 1);
    cart.toggleTax(false);
    final due = container.read(cartControllerProvider).total;
    expect(due, 175);

    final ok = await container
        .read(checkoutControllerProvider.notifier)
        .processPayment(
          method: 'mixed',
          total: due,
          cashAmount: 100,
          bankAmount: 50,
          clickAmount: 25,
        );
    expect(ok, isTrue, reason: container.read(checkoutControllerProvider).error);

    final inv = (await db.select(db.salesInvoices).get()).single;
    expect(inv.cashPaid, 100);
    expect(inv.bankPaid, 50);
    expect(inv.clickPaid, 25);
    expect(inv.paid, 175);

    final lines = await db.select(db.journalEntryLines).get();
    final debit = lines.fold<double>(0, (s, l) => s + l.debit);
    final credit = lines.fold<double>(0, (s, l) => s + l.credit);
    expect((debit - credit).abs() < 0.0005, isTrue,
        reason: 'القيد متوازن: $debit مقابل $credit');
  });

  test('دفع الطاولة يكتب saleType=table عند الإنشاء (بلا updateSaleType لاحق)',
      () async {
    final cart = container.read(cartControllerProvider.notifier);
    cart.addItem(pa, quantity: 1);
    cart.toggleTax(false);
    final due = container.read(cartControllerProvider).total;
    final ok = await container
        .read(checkoutControllerProvider.notifier)
        .processPayment(method: 'cash', total: due, saleType: 'table');
    expect(ok, isTrue, reason: container.read(checkoutControllerProvider).error);
    final inv = (await db.select(db.salesInvoices).get()).single;
    expect(inv.saleType, 'table');
    final src =
        File('lib/presentation/pos/screens/table_pos_operations.dart')
            .readAsStringSync();
    expect(src, isNot(contains('.updateSaleType(')));
  });

  test('نداءُ الشاشة يمرِّر result.clickAmount إلى processPayment', () {
    final src =
        File('lib/presentation/pos/screens/table_pos_operations.dart')
            .readAsStringSync();
    final start = src.indexOf('checkoutCtrl.processPayment(');
    expect(start, greaterThan(0));
    final call = src.substring(start, src.indexOf(');', start));
    expect(call, contains('clickAmount: result.clickAmount'),
        reason: 'ساقُ كليك يسقط من دفع الطاولة المختلط');
  });
}
