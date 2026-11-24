// عيب «تحويل طلب البيع يخصم المخزون قبل تحرير الحجز» (مراجعة Fable §2-ح،
// الملحق أ-2): طلبٌ معتمَدٌ حجز كلَّ المتاح كان تحويله يفشل بـ«غير كافية» رغم
// أنّ الكمية موجودة ومحجوزة له. المطلوب: تحرير حجز هذا الطلب وحده قبل الخصم في
// المعاملة نفسها؛ وتفشل المعاملة كلُّها (بما فيها التحرير) إن لم تكفِ الكمية.
// الأرقام بثلاث خانات (toStringAsFixed(3)) لتُقرأ كما هي لا بتسامحٍ عشري.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

import 'scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int customer;

  setUp(() async {
    w = await ScenarioWorld.create();
    customer = await w.addCustomer('عميل حجز');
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

  Future<int> invoiceCount() async => (await w.db
          .customSelect('select count(*) c from sales_invoices')
          .getSingle())
      .data['c'] as int;

  group('تحويل طلب معتمَد: التحرير قبل الخصم', () {
    test('(1) حجز 10.000 من 10.000 ⇒ ينجح؛ مخزون 0.000 وحجز 0.000 وقيد COGS صحيح',
        () async {
      final p = await w.addProduct('R1', cost: 60, stock: 10);
      final so = await newOrder(p, 10);
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      expect(await bal(p), (qty: '10.000', reserved: '10.000'));

      final inv = await w.db.convertSOToInvoice(so);

      expect(await bal(p), (qty: '0.000', reserved: '0.000'));
      expect((await w.stock(p)).toStringAsFixed(3), '0.000');
      final order = (await w.db.getSalesOrderById(so))!;
      expect(order.status, 'delivered');
      expect(order.convertedToInvoiceId, inv);
      final lines = await w.linesOf('sale', inv);
      double dr(String c) => lines
          .where((l) => l['code'] == c)
          .fold(0.0, (s, l) => s + (l['debit'] as num));
      double cr(String c) => lines
          .where((l) => l['code'] == c)
          .fold(0.0, (s, l) => s + (l['credit'] as num));
      expect(dr('5211').toStringAsFixed(3), '600.000',
          reason: 'تكلفة المبيعات = 10.000 × 60');
      expect(cr('1136').toStringAsFixed(3), '600.000');
      expect(cr('4121').toStringAsFixed(3), '1000.000');
      expect(await w.unbalancedEntries(), isEmpty);
    });

    test('(2) حجز آخر 4.000 + حجز هذا 6.000 ⇒ ينجح ويبقى حجز الآخر 4.000',
        () async {
      final p = await w.addProduct('R2', cost: 60, stock: 10);
      final other = await newOrder(p, 4);
      final mine = await newOrder(p, 6);
      await w.db.updateSalesOrderStatus(other, 'confirmed');
      await w.db.updateSalesOrderStatus(mine, 'confirmed');
      expect(await bal(p), (qty: '10.000', reserved: '10.000'));

      await w.db.convertSOToInvoice(mine);

      expect(await bal(p), (qty: '4.000', reserved: '4.000'),
          reason: 'خرج 6.000 وحُرّر 6.000 فقط؛ حجز الطلب الآخر كما هو');
      expect((await w.db.getSalesOrderById(other))!.status, 'confirmed');
    });

    test('(3) الكمية الفعلية لا تكفي ⇒ يفشل ويبقى كل شيء كما كان (رجوع التحرير)',
        () async {
      final p = await w.addProduct('R3', cost: 60, stock: 10);
      final other = await newOrder(p, 4);
      final mine = await newOrder(p, 6);
      await w.db.updateSalesOrderStatus(other, 'confirmed');
      await w.db.updateSalesOrderStatus(mine, 'confirmed');
      // نقصٌ فعلي بعد الاعتماد (جرد/تلف): الموجود 5.000 والمطلوب 6.000.
      await w.db.customStatement(
          'update inventory_balances set quantity = 5 where product_id = $p');

      await expectLater(
        w.db.convertSOToInvoice(mine),
        throwsA(predicate((e) => e.toString().contains('غير كافية'))),
      );

      expect(await bal(p), (qty: '5.000', reserved: '10.000'),
          reason: 'التحرير داخل المعاملة نفسها فيرجع معها');
      expect((await w.db.getSalesOrderById(mine))!.status, 'confirmed');
      expect((await w.db.getSalesOrderById(mine))!.convertedToInvoiceId,
          isNull);
      expect(await invoiceCount(), 0);
    });

    test('(4) تحويل مرتين ⇒ لا فاتورة ثانية ولا خصم ثانٍ ولا تحرير ثانٍ',
        () async {
      final p = await w.addProduct('R4', cost: 60, stock: 10);
      final other = await newOrder(p, 4);
      final mine = await newOrder(p, 6);
      await w.db.updateSalesOrderStatus(other, 'confirmed');
      await w.db.updateSalesOrderStatus(mine, 'confirmed');

      final first = await w.db.convertSOToInvoice(mine);
      final second = await w.db.convertSOToInvoice(mine);

      expect(second, first, reason: 'السلوك القائم: تعيد الفاتورة نفسها');
      expect(await invoiceCount(), 1);
      expect(await bal(p), (qty: '4.000', reserved: '4.000'),
          reason: 'لا خصم مزدوج ولا تحرير مزدوج لحجز الآخر');
    });

    test('(4ب) إلغاء الطلب بعد التحويل مرفوض ولا يحرّر حجز غيره', () async {
      final p = await w.addProduct('R4B', cost: 60, stock: 10);
      final other = await newOrder(p, 4);
      final mine = await newOrder(p, 6);
      await w.db.updateSalesOrderStatus(other, 'confirmed');
      await w.db.updateSalesOrderStatus(mine, 'confirmed');
      await w.db.convertSOToInvoice(mine);

      await expectLater(
          w.db.updateSalesOrderStatus(mine, 'cancelled'), throwsException);

      expect(await bal(p), (qty: '4.000', reserved: '4.000'));
    });

    test('(5) كميات كسرية 1.400 متر محجوزة كلُّها ⇒ ينجح', () async {
      final p = await w.addProduct('R5', cost: 25, stock: 1.4);
      final so = await newOrder(p, 1.4);
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      expect(await bal(p), (qty: '1.400', reserved: '1.400'));

      final inv = await w.db.convertSOToInvoice(so);

      expect(await bal(p), (qty: '0.000', reserved: '0.000'));
      final lines = await w.linesOf('sale', inv);
      final cogs = lines
          .where((l) => l['code'] == '5211')
          .fold(0.0, (s, l) => s + (l['debit'] as num));
      expect(cogs.toStringAsFixed(3), '35.000', reason: '1.400 × 25');
    });

    test('(5ب) كسري مع حجز آخر 0.600 ⇒ يبقى 0.600 بلا سالب', () async {
      final p = await w.addProduct('R5B', cost: 25, stock: 2);
      final other = await newOrder(p, 0.6);
      final mine = await newOrder(p, 1.4);
      await w.db.updateSalesOrderStatus(other, 'confirmed');
      await w.db.updateSalesOrderStatus(mine, 'confirmed');

      await w.db.convertSOToInvoice(mine);

      expect(await bal(p), (qty: '0.600', reserved: '0.600'));
    });

    test('(7) اعتماد ثم إلغاء ثم اعتماد ⇒ لا حجز مضاعف؛ ثم تحويل ينجح', () async {
      final p = await w.addProduct('R7', cost: 60, stock: 10);
      final so = await newOrder(p, 10);
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      await w.db.updateSalesOrderStatus(so, 'cancelled');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      expect(await bal(p), (qty: '10.000', reserved: '10.000'),
          reason: 'لو ضوعف لفشل الحجز الثاني أو بلغ 20.000');
      await w.db.updateSalesOrderStatus(so, 'confirmed'); // تكرار: لا أثر
      expect(await bal(p), (qty: '10.000', reserved: '10.000'));

      await w.db.convertSOToInvoice(so);
      expect(await bal(p), (qty: '0.000', reserved: '0.000'));
    });

    test('(7ب) مؤكد → مرسل (قديمة) يحرّر الحجز فلا يتضاعف عند إعادة الاعتماد',
        () async {
      final p = await w.addProduct('R7B', cost: 60, stock: 10);
      final so = await newOrder(p, 6);
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      await w.db.updateSalesOrderStatus(so, 'sent');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
      await w.db.updateSalesOrderStatus(so, 'confirmed');
      expect(await bal(p), (qty: '10.000', reserved: '6.000'));
    });

    test('تحويل مسودة (غير معتمدة) لا يمسّ حجز غيرها', () async {
      final p = await w.addProduct('R8', cost: 60, stock: 10);
      final other = await newOrder(p, 4);
      final draft = await newOrder(p, 3);
      await w.db.updateSalesOrderStatus(other, 'confirmed');

      await w.db.convertSOToInvoice(draft);

      expect(await bal(p), (qty: '7.000', reserved: '4.000'));
    });
  });
}
