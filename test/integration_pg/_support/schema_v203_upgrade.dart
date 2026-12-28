// «ب0-ب» من مخطط 203: أرصدة وميزان مراجعة قبل الترقية وبعدها، بالفلس.
//
// البيانات من الخدمات التي تناديها الشاشات (شراء آجل، بيع آجل ومرتجع جزئي،
// سندان، بيع نقدي بـ15.110)، لا صفوف مزروعة. يعمل على SQLite (test/integration)
// وPostgreSQL.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/data/repositories/treasury_repository_impl.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';

import 'pay1_voucher_flow.dart';

int fils(Object? v) => ((v as num? ?? 0) * 1000).round();

typedef UpgradeSeed = ({
  int userId,
  int warehouseId,
  int safeId,
  int productId,
  int secondProductId,
});

Future<UpgradeSeed> seedBusiness(AppDatabase db) async {
  final v = await VoucherFlow.create(db);
  await db.ensureModifierTables();
  final purchase = await v.buy('مورد الترقية');
  final sale = await v.f.sell('عميل الترقية', paid: 250);
  await v.f.sell('عميل بلا سداد');
  await v.returnUnits(sale, 2);
  await v.pay(sale, 123.456);
  await v.pay(purchase, 300.5);
  // صنفا بيع الـ15.110 بسعريهما في البطاقة: المستخدم بلا `pos_price_edit`.
  Future<int> priced(String code, double price) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
        code: code,
        name: code,
        salePrice: Value(price),
        costPrice: const Value(1),
        trackInventory: const Value(true)));
    await db.adjustStock(
        productId: id,
        warehouseId: v.f.warehouseId,
        quantity: 100,
        type: 'in',
        unitCost: 1,
        notes: 'opening');
    return id;
  }

  final seed = (
    userId: v.f.userId,
    warehouseId: v.f.warehouseId,
    safeId: v.f.safeId,
    productId: await priced('V203-A', 2.5),
    secondProductId: await priced('V203-B', 7.61),
  );
  await sellPicture(db, seed);
  return seed;
}

/// بيع نقدي من سطرين: 3 × 2.500 + 1 × 7.610 = 15.110. يعيد إجمالي الفاتورة
/// المحفوظة بالفلس.
Future<int> sellPicture(AppDatabase db, UpgradeSeed s) async {
  final container = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(db),
    accountingServiceProvider.overrideWith((ref) => AccountingService(
          ref.watch(accountingRepositoryProvider),
          ref.watch(partiesRepositoryProvider),
          TreasuryRepositoryImpl(db, ref),
          ref.watch(productRepositoryProvider),
          ref.watch(inventoryRepositoryProvider),
          ref.watch(settingsRepositoryProvider),
          ref.watch(auditRepositoryProvider),
        )),
  ]);
  try {
    CartItemEntity line(int productId, double quantity, double price) =>
        CartItemEntity(
        productId: productId,
        productName: 'P',
        productCode: 'P',
        quantity: quantity,
        unitPrice: price);
    final result = await SalesTransactionOrchestrator(
            db, container.read(accountingServiceProvider))
        .completeSalesTransaction(SaleRequest(
      items: [line(s.productId, 3, 2.5), line(s.secondProductId, 1, 7.61)],
      warehouseId: s.warehouseId,
      userId: s.userId,
      paymentMethod: 'cash',
      paidAmount: 15.11,
      taxEnabled: false,
      cashSafeId: s.safeId,
    ));
    expect(result.isSuccess, isTrue, reason: result.errorMessage);
    return fils((await db.getSalesInvoiceById(result.invoiceId!))!.total);
  } finally {
    container.dispose();
  }
}

/// كل ما اشترط المالك بقاءه: ميزان المراجعة لكل حساب، مجموع المبيعات، رصيد كل
/// طرف وخزنة، كمية كل صنف في كل مخزن، وعدد الفواتير والقيود وسطورها.
Future<Map<String, Object?>> booksInFils(AppDatabase db) async {
  final trial = await db.getTrialBalance(DateTime(2020), DateTime(2035));
  Future<Map<String, int>> perRow(String sql, {bool amounts = true}) async => {
        for (final r in await db.customSelect(sql).get())
          '${r.data['k']}':
              amounts ? fils(r.data['v']) : (r.data['v'] as num).toInt(),
      };
  return {
    'trial balance': [
      for (final row in trial)
        {
          for (final e in row.entries)
            if (e.value is num && !e.key.toLowerCase().endsWith('id'))
              e.key: fils(e.value)
            else if (e.value is String)
              e.key: e.value,
        }.toString(),
    ],
    'ledger': await perRow('SELECT account_id AS k, SUM(debit - credit) AS v '
        'FROM journal_entry_lines GROUP BY account_id ORDER BY account_id'),
    'sales': await perRow("SELECT 'total' AS k, SUM(total) AS v "
        'FROM sales_invoices'),
    'parties': await perRow('SELECT id AS k, balance AS v FROM parties '
        'ORDER BY id'),
    'safes': await perRow('SELECT id AS k, balance AS v FROM safes ORDER BY id'),
    'stock': await perRow('SELECT id AS k, current_stock AS v FROM products '
        'ORDER BY id'),
    'movements': await perRow('SELECT product_id AS k, SUM(quantity) AS v '
        'FROM stock_movements GROUP BY product_id ORDER BY product_id'),
    'counts': {
      for (final t in const [
        'sales_invoices',
        'sales_invoice_items',
        'purchase_invoices',
        'journal_entries',
        'journal_entry_lines',
        'safe_transactions',
        'stock_movements',
      ])
        t: (await db.customSelect('SELECT COUNT(*) AS c FROM $t').getSingle())
            .data['c'],
    },
  };
}

/// البيانات ليست فارغة ولا متوازنة بالصدفة على الصفر.
void expectRealBooks(Map<String, Object?> books) {
  final ledger = (books['ledger']! as Map<String, int>).values;
  expect(ledger.where((v) => v != 0).length, greaterThan(3));
  expect(ledger.fold<int>(0, (a, b) => a + b), 0, reason: 'الميزان متوازن');
  expect((books['sales']! as Map<String, int>)['total'], greaterThan(2000000));
}

/// بعد الترقية: الأرصدة كما هي، ولا قائمة قناة، والبيع يعمل بالمبلغ نفسه
/// ويزيد مجموع المبيعات به وحده.
Future<void> expectUpgradedAndSelling(
  AppDatabase db,
  UpgradeSeed seed,
  Map<String, Object?> before,
) async {
  final after = await booksInFils(db);
  for (final key in before.keys) {
    expect(after[key], before[key], reason: key);
  }
  final channels = await db
      .customSelect('SELECT COUNT(*) AS c FROM price_lists '
          'WHERE channel IS NOT NULL')
      .getSingle();
  expect(channels.data['c'], 0);

  expect(await sellPicture(db, seed), 15110);
  final sold = await booksInFils(db);
  int total(Map<String, Object?> b) => (b['sales']! as Map<String, int>)['total']!;
  expect(total(sold) - total(before), 15110);
  expect(
      (sold['ledger']! as Map<String, int>).values.fold<int>(0, (a, b) => a + b),
      0);
}
