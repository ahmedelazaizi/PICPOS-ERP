import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/table_session_service.dart';

/// بلاغ المالك: «مشكلة الدفع بعد دمج الطاولات».
///
/// الدمجُ لا يجمع الكمّيات (يُبقي بندَ كلِّ طاولةٍ بمصدره)، فيصير للصنف
/// الواحد صفّان على الطلب الهدف. و`addOrUpdateTableOrderItem` كانت تبحث عن
/// «الصفّ الوحيد» بـ`getSingleOrNull` فترمي `Too many elements` عند أوّل
/// إضافةٍ لصنفٍ موجودٍ على الطاولتين.
void main() {
  late AppDatabase db;
  late TableSessionService session;

  setUp(() {
    db = AppDatabase.forTesting();
    session = TableSessionService(db);
  });
  tearDown(() => db.close());

  Future<int> product(String code) => db
      .into(db.products)
      .insert(ProductsCompanion.insert(code: code, name: 'P-$code'));

  Future<int> openWith(String name, Map<int, double> lines) async {
    final tableId = await db.createTable(name: name);
    final orderId = await session.openTable(
        tableId: tableId, guestCount: 2, userId: null, userName: 'u');
    for (final e in lines.entries) {
      await db.addOrUpdateTableOrderItem(
          orderId: orderId,
          productId: e.key,
          quantity: e.value,
          unitPrice: 10,
          taxRate: 0);
    }
    return tableId;
  }

  test('إضافةُ صنفٍ موجودٍ على الطاولتين بعد الدمج لا ترمي ولا تُضاعف', () async {
    final shawarma = await product('S');
    final cola = await product('C');
    final a = await openWith('A', {shawarma: 2, cola: 1});
    final b = await openWith('B', {shawarma: 1});

    await session.mergeOrders(
        sourceTableId: a, targetTableId: b, userId: null, userName: 'u');

    final target = (await db.getActiveOrderForTable(b))!;
    await db.addOrUpdateTableOrderItem(
        orderId: target.id,
        productId: shawarma,
        quantity: 1,
        unitPrice: 10,
        taxRate: 0);

    final items = await db.getTableOrderItems(target.id);
    final shawarmaQty = items
        .where((i) => i.productId == shawarma)
        .fold<double>(0, (s, i) => s + i.quantity);
    expect(shawarmaQty, 4, reason: '2 من A + 1 من B + 1 مضاف');
    expect(items.fold<double>(0, (s, i) => s + i.total), 50);
    expect((await db.getActiveOrderForTable(b))!.total, 50);
  });
}
