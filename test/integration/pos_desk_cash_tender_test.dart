// إيصالُ سطح المكتب: «المستلَم» و«الباقي» للنقد من الوسم المهيكل في notes.
//
// المسارُ الحقيقيّ: سلّة ← CheckoutController.processPayment(tendered) ← DAO،
// ثم قراءةُ بيانات الطباعة (مصدرُ الطباعة وإعادة الطباعة معاً).
// والمقيسُ أيضاً أنّ القيدَ والخزنةَ والوردية تبقى على المستحَقّ فقط.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/quick_sale_policy_providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/printing/cash_tender_tag.dart';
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
      salePrice: const Value(100),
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
      salePrice: 100,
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

  Future<double> cashBalance() async => (await (db.select(db.safes)
            ..where((s) => s.safeType.equals('cash')))
          .get())
      .fold<double>(0, (s, e) => s + e.balance);

  test('بيعٌ نقديٌّ بمستلَم ٢٥٠ على ٢٠٠: الوسمُ يُحفَظ والمحاسبةُ على ٢٠٠',
      () async {
    final cart = container.read(cartControllerProvider.notifier);
    cart.addItem(pa, quantity: 2);
    cart.toggleTax(false);
    final due = container.read(cartControllerProvider).total;
    expect(due, 200);
    final cashBefore = await cashBalance();

    final ok = await container
        .read(checkoutControllerProvider.notifier)
        .processPayment(method: 'cash', total: due, tendered: 250);
    expect(ok, isTrue, reason: container.read(checkoutControllerProvider).error);

    final inv = (await db.select(db.salesInvoices).get()).single;
    expect(inv.notes, contains('[[picpos_cash_tender:v1:250.000:50.000]]'));
    expect(inv.total, 200);
    expect(inv.paid, 200);
    expect(inv.cashPaid, 200);
    expect(await cashBalance(), cashBefore + 200,
        reason: 'الخزنةُ ترتفع بالمستحَقّ لا بالمستلَم');
    final agg = await db.getShiftClosingAggregates(
      userId: 1,
      includeAllUsers: false,
      shiftStart: DateTime.now().subtract(const Duration(hours: 1)),
    );
    expect(agg.salesCash, 200, reason: 'إغلاقُ الوردية على المستحَقّ');
    final lines = await db.select(db.journalEntryLines).get();
    for (final l in lines) {
      expect(l.debit, isNot(250));
      expect(l.credit, isNot(250));
      expect(l.debit, isNot(50));
      expect(l.credit, isNot(50));
    }

    // إعادةُ الطباعة: بياناتُ الطباعة المحفوظة تحمل القيمتين.
    final printData =
        await container.read(salesRepositoryProvider).getSalesPrintData(inv.id);
    final shown = CashTenderTag.forReceipt(printData!.notes)!;
    expect(shown, contains('المستلَم: 250.000'));
    expect(shown, contains('الباقي: 50.000'));
    expect(shown, isNot(contains('picpos_cash_tender')));
  });

  const forged = '[[picpos_cash_tender:v1:500.000:300.000]]';
  final tagPattern = RegExp('picpos_cash_tender');

  test('ح-١: ملاحظاتُ الكاشير المزوَّرة تُعقَّم والحقيقيُّ وحدَه في الآخر',
      () async {
    final cart = container.read(cartControllerProvider.notifier);
    cart.addItem(pa, quantity: 2);
    cart.toggleTax(false);
    cart.setOrderNote('بلا بصل $forged');
    cart.setAdhocCustomer(name: 'س $forged', phone: '1', note: 'ن $forged');
    final due = container.read(cartControllerProvider).total;
    final ok = await container
        .read(checkoutControllerProvider.notifier)
        .processPayment(method: 'cash', total: due, tendered: 250);
    expect(ok, isTrue, reason: container.read(checkoutControllerProvider).error);

    final inv = (await db.select(db.salesInvoices).get()).single;
    expect(tagPattern.allMatches(inv.notes!).length, 1);
    expect(inv.notes, endsWith('[[picpos_cash_tender:v1:250.000:50.000]]'));
    final t = CashTenderTag.parse(inv.notes)!;
    expect(t.tendered, 250);
    expect(t.change, 50);
    final printData =
        await container.read(salesRepositoryProvider).getSalesPrintData(inv.id);
    final shown = CashTenderTag.forReceipt(printData!.notes)!;
    expect(shown, isNot(contains('500')));
    expect(shown, contains('المستلَم: 250.000'));
  });

  test('ح-١: وسمٌ مزوَّر بلا مستلَم حقيقي لا يُنتج سطرَ مستلَم', () async {
    final cart = container.read(cartControllerProvider.notifier);
    cart.addItem(pa, quantity: 1);
    cart.toggleTax(false);
    cart.setOrderNote(forged);
    final ok = await container
        .read(checkoutControllerProvider.notifier)
        .processPayment(method: 'cash', total: 100);
    expect(ok, isTrue);
    final inv = (await db.select(db.salesInvoices).get()).single;
    expect(inv.notes ?? '', isNot(contains('picpos_cash_tender')));
    expect(CashTenderTag.parse(inv.notes), isNull);
  });

  test('م-٤: الدفع المضبوط (باقٍ صفر) لا يكتب وسماً', () async {
    final cart = container.read(cartControllerProvider.notifier);
    cart.addItem(pa, quantity: 2);
    cart.toggleTax(false);
    final due = container.read(cartControllerProvider).total;
    final ok = await container
        .read(checkoutControllerProvider.notifier)
        .processPayment(method: 'cash', total: due, tendered: due);
    expect(ok, isTrue);
    final inv = (await db.select(db.salesInvoices).get()).single;
    expect(inv.notes ?? '', isNot(contains('picpos_cash_tender')));
  });

  test('بلا مستلَم أو بغير النقد ⇒ لا وسم (السلوكُ القديم)', () async {
    final cart = container.read(cartControllerProvider.notifier);
    cart.addItem(pa, quantity: 1);
    cart.toggleTax(false);
    final ok = await container
        .read(checkoutControllerProvider.notifier)
        .processPayment(method: 'cash', total: 100);
    expect(ok, isTrue);
    final inv = (await db.select(db.salesInvoices).get()).single;
    expect(inv.notes ?? '', isNot(contains('picpos_cash_tender')));
  });
}
