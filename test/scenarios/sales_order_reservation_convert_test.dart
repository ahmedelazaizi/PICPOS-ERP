// قرار الشركة 24/11/2026 (ب-1): «طلب البيع لا يحجز الكميات مطلقاً ولا ينتج
// قيداً أو إخراجاً أو تكلفة مبيعات، ولا أثر على الرصيد المتاح أو الفعلي؛
// التحقق من المخزون عند إصدار الفاتورة». هذا الملف كان يثبت «التحرير قبل الخصم»
// (DEFECT-110) وصار يثبت القاعدة الجديدة: اعتماد/إلغاء الطلب لا يمسّان شيئاً،
// والتحويل إلى فاتورة يتحقق من الكمية **الفعلية** وحدها.
// الأرقام بثلاث خانات (toStringAsFixed(3)) لتُقرأ كما هي لا بتسامحٍ عشري.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

import 'scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int customer;

  setUp(() async {
    w = await ScenarioWorld.create();
    customer = await w.addCustomer('عميل طلب');
  });
  tearDown(() => w.dispose());

  Future<int> newOrder(int product, double qty) => w.db.createSalesOrder(
        customerId: customer,
        warehouseId: w.warehouseId,
        orderDate: DateTime.now(),
        userId: w.userId,
        items: [
          SalesOrderItemsCompanion.insert(
            orderId: 0,
            productId: product,
            quantity: qty,
            unitPrice: 100,
            total: qty * 100,
          ),
        ],
      );

  Future<({String qty, String reserved})> bal(int product) async {
    final b = await (w.db.select(w.db.inventoryBalances)
          ..where((t) =>
              t.productId.equals(product) &
              t.warehouseId.equals(w.warehouseId)))
        .getSingle();
    return (
      qty: b.quantity.toStringAsFixed(3),
      reserved: b.reservedQuantity.toStringAsFixed(3),
    );
  }

  Future<int> count(String table) async => (await w.db
          .customSelect('select count(*) c from $table')
          .getSingle())
      .data['c'] as int;

  /// لقطة الأثر الجانبي: عدد القيود وحركات المخزون والفواتير.
  Future<({int je, int mv, int inv})> footprint() async => (
        je: await count('journal_entries'),
        mv: await count('stock_movements'),
        inv: await count('sales_invoices'),
      );

  double dr(List<Map<String, Object?>> lines, String c) => lines
      .where((l) => l['code'] == c)
      .fold(0.0, (s, l) => s + (l['debit'] as num));
  double cr(List<Map<String, Object?>> lines, String c) => lines
      .where((l) => l['code'] == c)
      .fold(0.0, (s, l) => s + (l['credit'] as num));

  group('اعتماد الطلب لا يحجز ولا يمسّ المخزون ولا القيود', () {
    test('(1) اعتماد 10.000 من 10.000 ⇒ مخزون 10.000 ومحجوز 0.000 ولا قيد ولا حركة',
        () async {
      final p = await w.addProduct('R1', cost: 60, stock: 10);
      final so = await newOrder(p, 10);
      final before = await footprint();

      await w.db.updateSalesOrderStatus(so, 'confirmed');

      expect((await w.db.getSalesOrderById(so))!.status, 'confirmed');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
      expect(await footprint(), before, reason: 'لا قيد ولا حركة ولا فاتورة');
    });

    test('(2) إلغاء المعتمد لا يغيّر شيئاً', () async {
      final p = await w.addProduct('R2', cost: 60, stock: 10);
      final so = await newOrder(p, 6);
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      final before = await footprint();

      await w.db.updateSalesOrderStatus(so, 'cancelled', reason: 'سبب اختبار');

      expect((await w.db.getSalesOrderById(so))!.status, 'cancelled');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
      expect(await footprint(), before);
    });

    test('(3) اعتماد ثم إلغاء ثم اعتماد (وتكراره) ⇒ لا يتغيّر شيء', () async {
      final p = await w.addProduct('R3', cost: 60, stock: 10);
      final so = await newOrder(p, 10);
      final before = await footprint();

      await w.db.updateSalesOrderStatus(so, 'confirmed');
      await w.db.updateSalesOrderStatus(so, 'cancelled', reason: 'سبب اختبار');
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      await w.db.updateSalesOrderStatus(so, 'confirmed'); // تكرار: لا أثر

      expect((await w.db.getSalesOrderById(so))!.status, 'confirmed');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
      expect(await footprint(), before);
    });

    test('(3ب) مؤكد → مرسل (قديمة) → مؤكد لا يمسّ المخزون', () async {
      final p = await w.addProduct('R3B', cost: 60, stock: 10);
      final so = await newOrder(p, 6);
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      await w.db.updateSalesOrderStatus(so, 'sent');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
    });

    test('(3ج) اعتماد طلب بكمية أكبر من المتاح لا يُرفض (التحقق عند الفاتورة)',
        () async {
      final p = await w.addProduct('R3C', cost: 60, stock: 5);
      final so = await newOrder(p, 6);

      await w.db.updateSalesOrderStatus(so, 'confirmed');

      expect((await w.db.getSalesOrderById(so))!.status, 'confirmed');
      expect(await bal(p), (qty: '5.000', reserved: '0.000'));
    });
  });

  group('تحويل المعتمد إلى فاتورة: التحقق من الكمية الفعلية', () {
    test('(4) متاح 10.000 وطلب 6.000 ⇒ ينجح؛ مخزون 4.000 وقيد COGS صحيح',
        () async {
      final p = await w.addProduct('R4', cost: 60, stock: 10);
      final so = await newOrder(p, 6);
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));

      final inv = await w.db.convertSOToInvoice(so);

      expect(await bal(p), (qty: '4.000', reserved: '0.000'));
      expect((await w.stock(p)).toStringAsFixed(3), '4.000');
      final order = (await w.db.getSalesOrderById(so))!;
      expect(order.status, 'delivered');
      expect(order.convertedToInvoiceId, inv);
      final lines = await w.linesOf('sale', inv);
      expect(dr(lines, '5211').toStringAsFixed(3), '360.000',
          reason: 'تكلفة المبيعات = 6.000 × 60');
      expect(cr(lines, '1136').toStringAsFixed(3), '360.000');
      expect(cr(lines, '4121').toStringAsFixed(3), '600.000');
      expect(await w.unbalancedEntries(), isEmpty);
    });

    test('(5) متاح 5.000 والمطلوب 6.000 ⇒ يفشل بـ«غير كافية» بلا أثر جانبي',
        () async {
      final p = await w.addProduct('R5', cost: 60, stock: 5);
      final so = await newOrder(p, 6);
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      final before = await footprint();

      await expectLater(
        w.db.convertSOToInvoice(so),
        throwsA(predicate((e) => e.toString().contains('غير كافية'))),
      );

      expect(await bal(p), (qty: '5.000', reserved: '0.000'));
      expect((await w.db.getSalesOrderById(so))!.status, 'confirmed');
      expect((await w.db.getSalesOrderById(so))!.convertedToInvoiceId, isNull);
      expect(await footprint(), before);
    });

    test('(6) طلبان معتمدان على 10.000 (8.000 + 8.000): الأول ينجح والثاني يفشل عند الفاتورة',
        () async {
      final p = await w.addProduct('R6', cost: 60, stock: 10);
      final first = await newOrder(p, 8);
      final second = await newOrder(p, 8);
      await w.db.updateSalesOrderStatus(first, 'confirmed');
      await w.db.updateSalesOrderStatus(second, 'confirmed');
      expect((await w.db.getSalesOrderById(first))!.status, 'confirmed');
      expect((await w.db.getSalesOrderById(second))!.status, 'confirmed',
          reason: 'لا حجز ⇒ كلاهما يُعتمد');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));

      await w.db.convertSOToInvoice(first);
      expect(await bal(p), (qty: '2.000', reserved: '0.000'));
      final before = await footprint();

      await expectLater(
        w.db.convertSOToInvoice(second),
        throwsA(predicate((e) => e.toString().contains('غير كافية'))),
      );

      expect(await bal(p), (qty: '2.000', reserved: '0.000'));
      expect((await w.db.getSalesOrderById(second))!.status, 'confirmed');
      expect(await footprint(), before, reason: 'لا قيد ولا حركة ولا فاتورة');
    });

    test('(7) تحويل مرتين ⇒ لا فاتورة ثانية ولا خصم ثانٍ؛ والإلغاء بعد التحويل مرفوض',
        () async {
      final p = await w.addProduct('R7', cost: 60, stock: 10);
      final so = await newOrder(p, 6);
      await w.db.updateSalesOrderStatus(so, 'confirmed');

      final first = await w.db.convertSOToInvoice(so);
      final second = await w.db.convertSOToInvoice(so);

      expect(second, first, reason: 'السلوك القائم: تعيد الفاتورة نفسها');
      expect(await count('sales_invoices'), 1);
      expect(await bal(p), (qty: '4.000', reserved: '0.000'),
          reason: 'لا خصم مزدوج');
      await expectLater(
          w.db.updateSalesOrderStatus(so, 'cancelled', reason: 'سبب اختبار'), throwsException);
      expect(await bal(p), (qty: '4.000', reserved: '0.000'));
    });

    test('(8) كميات كسرية 1.400 متر ⇒ ينجح بقيد COGS 35.000', () async {
      final p = await w.addProduct('R8', cost: 25, stock: 1.4);
      final so = await newOrder(p, 1.4);
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      expect(await bal(p), (qty: '1.400', reserved: '0.000'));

      final inv = await w.db.convertSOToInvoice(so);

      expect(await bal(p), (qty: '0.000', reserved: '0.000'));
      final lines = await w.linesOf('sale', inv);
      expect(dr(lines, '5211').toStringAsFixed(3), '35.000',
          reason: '1.400 × 25');
    });

    test('(9) كسري مع طلب آخر معتمد 0.600 ⇒ يبقى 0.600 بلا سالب ولا حجز',
        () async {
      final p = await w.addProduct('R9', cost: 25, stock: 2);
      final other = await newOrder(p, 0.6);
      final mine = await newOrder(p, 1.4);
      await w.db.updateSalesOrderStatus(other, 'confirmed');
      await w.db.updateSalesOrderStatus(mine, 'confirmed');

      await w.db.convertSOToInvoice(mine);

      expect(await bal(p), (qty: '0.600', reserved: '0.000'));
    });

    // P3-ج3 (قرار المالك 2026-11-26): كان «تحويل مسودة»؛ التحويل الكلي يشترط
    // الاعتماد الآن ⇒ المسودةُ تُرفض بلا أثر، وبعد اعتمادها لا يتأثر بالآخر.
    test('(10) تحويل مسودة يُرفض؛ وبعد اعتمادها لا يتأثر بطلب آخر معتمد', () async {
      final p = await w.addProduct('R10', cost: 60, stock: 10);
      final other = await newOrder(p, 4);
      final draft = await newOrder(p, 3);
      await w.db.updateSalesOrderStatus(other, 'confirmed');
      final before = await footprint();
      await expectLater(w.db.convertSOToInvoice(draft),
          throwsA(predicate((e) => e.toString().contains('معتمد'))));
      expect(await footprint(), before);
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
      await w.db.updateSalesOrderStatus(draft, 'confirmed');

      await w.db.convertSOToInvoice(draft);

      expect(await bal(p), (qty: '7.000', reserved: '0.000'));
    });
  });
}
