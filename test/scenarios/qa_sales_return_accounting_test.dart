// QA بند ٥ — «يظهر مرتجع البيع ضمن المصروفات».
// المعالجة الصحيحة (.agents/qa/sales_return_accounting.md): المرتجع تخفيضٌ
// للإيراد (مردودات المبيعات 4211) لا مصروفٌ تشغيليّ. تُثبَّت هنا أسطرُ التقارير.
import 'package:flutter_test/flutter_test.dart';

import 'scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int product;

  setUp(() async {
    w = await ScenarioWorld.create();
    product = await w.addProduct('QR1', price: 100, cost: 60, stock: 50);
  });
  tearDown(() => w.dispose());

  DateTime from() => DateTime.now().subtract(const Duration(days: 1));
  DateTime to() => DateTime.now().add(const Duration(days: 1));

  test('المرتجع النقديّ لا يظهر في ملخّص المصروفات ولا في تفصيلها', () async {
    final r = await w.sell([w.line(product, 5, 100)]);
    expect(await w.returnItems(r.invoiceId!, product, 2), isTrue);

    // الحركةُ في الخزينة خروجُ نقدٍ بتصنيفٍ مستقلّ `sales_return`.
    final tx = await w.db.customSelect(
      "SELECT transaction_type t, category c, amount a FROM safe_transactions "
      "WHERE reference_type = 'sales_return'",
    ).get();
    expect(tx, isNotEmpty, reason: 'المرتجع النقديّ يسجّل حركة خزينة');
    expect(tx.first.data['t'], 'payment');
    expect(tx.first.data['c'], 'sales_return');

    final summary =
        await w.db.getMonthlyExpenseSummary(from: from(), to: to());
    final total = summary.fold<double>(
        0, (s, r) => s + ((r['total_amount'] as num?)?.toDouble() ?? 0));
    expect(total, closeTo(0, 0.001),
        reason: 'مردودات المبيعات ليست مصروفاً تشغيلياً');
    expect(
      summary.where((r) => '${r['name']}'.contains('مرتجع')),
      isEmpty,
    );

    final detail = await w.db.getExpensesForReport(from: from(), to: to());
    expect(detail.where((r) => r['source'] == 'safe_tx'), isEmpty);
  });

  test('قيد المرتجع يدين مردودات المبيعات (4211) ويُنقِص صافي المبيعات', () async {
    final r = await w.sell([w.line(product, 5, 100)]);
    await w.returnItems(r.invoiceId!, product, 2);
    expect(await w.accountNet('4211'), closeTo(200, 0.001));
    final is_ = await w.db.getIncomeStatement(from(), to());
    expect(is_['salesReturns'], closeTo(200, 0.001),
        reason: 'قائمة الدخل تُظهر المردودات سطراً مستقلاً');
    expect(is_['totalRevenue'], closeTo(300, 0.001),
        reason: 'صافي الإيراد = 500 − 200');
    expect(is_['totalExpenses'], closeTo(0, 0.001),
        reason: 'المرتجع ليس ضمن مصروفات قائمة الدخل');
  });

  test('مصروفٌ تشغيليّ حقيقيّ لا يتأثّر بالاستبعاد (لا انحدار)', () async {
    await w.db.into(w.db.safeTransactions).insert(
          SafeTransactionsCompanion.insert(
            voucherNumber: 'PV-QA-1',
            safeId: w.cashSafeId,
            transactionType: 'payment',
            category: 'expense',
            amount: 40,
            balanceAfter: 0,
          ),
        );
    final summary =
        await w.db.getMonthlyExpenseSummary(from: from(), to: to());
    final total = summary.fold<double>(
        0, (s, r) => s + ((r['total_amount'] as num?)?.toDouble() ?? 0));
    expect(total, closeTo(40, 0.001));
  });
}
