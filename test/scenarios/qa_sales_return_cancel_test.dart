// QA بند ٤ — إلغاء مرتجع المبيعات: سببٌ مسجَّل، عكسٌ دقيقٌ للمخزون والخزينة
// والقيد، ولا إلغاء مرّتين، والتكلفة لا تتأثّر.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';

import 'scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int product;

  setUp(() async {
    w = await ScenarioWorld.create();
    product = await w.addProduct('RC1', price: 100, cost: 60, stock: 50);
  });
  tearDown(() => w.dispose());

  Future<SalesInvoiceData> row(int id) => (w.db.select(w.db.salesInvoices)
        ..where((i) => i.id.equals(id)))
      .getSingle();

  test('إلغاء مرتجع بسبب: يعكس المخزون والخزينة والقيد ويسجّل السبب ولا يمسّ التكلفة',
      () async {
    final r = await w.sell([w.line(product, 5, 100)]);
    final costBefore = (await w.db.getProductById(product))!.costPrice;
    expect(await w.returnItems(r.invoiceId!, product, 2), isTrue);
    expect(await w.stock(product), closeTo(47, kEps));
    expect(await w.safeBalance(), closeTo(300, kEps));

    await w.container.read(returnsRepositoryProvider).cancelSalesReturn(
          invoice: await row(r.invoiceId!),
          userId: w.userId,
          userName: 'اختبار',
          reason: 'خطأ في الإدخال',
        );

    expect(await w.stock(product), closeTo(45, kEps));
    expect(await w.safeBalance(), closeTo(500, kEps));
    expect(await w.accountNet('4211'), closeTo(0, kEps));
    expect(await w.unbalancedEntries(), isEmpty);
    expect((await w.db.getProductById(product))!.costPrice, costBefore,
        reason: 'قرار المالك: المرتجع/الإلغاء لا يغيّر التكلفة');
    final log = await w.db
        .customSelect("select description d from activity_logs where action = 'cancel_return'")
        .get();
    expect(log.single.data['d'], contains('خطأ في الإدخال'));
  });

  test('لا إلغاء ثانٍ لنفس المرتجع ولا أثر عند الرفض', () async {
    final r = await w.sell([w.line(product, 5, 100)]);
    await w.returnItems(r.invoiceId!, product, 2);
    final repo = w.container.read(returnsRepositoryProvider);
    await repo.cancelSalesReturn(
        invoice: await row(r.invoiceId!),
        userId: w.userId,
        userName: 'اختبار',
        reason: 'س');
    final stock = await w.stock(product);
    final safe = await w.safeBalance();
    await expectLater(
      repo.cancelSalesReturn(
          invoice: await row(r.invoiceId!),
          userId: w.userId,
          userName: 'اختبار',
          reason: 'س'),
      throwsA(anything),
    );
    expect(await w.stock(product), closeTo(stock, kEps));
    expect(await w.safeBalance(), closeTo(safe, kEps));
  });
}
