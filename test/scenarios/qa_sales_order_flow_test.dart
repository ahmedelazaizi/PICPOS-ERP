// QA بند ٢ — تسلسل طلب البيع المبسَّط: مسودة → مؤكد → مفوتر/ملغي،
// مع بقاء الحالات القديمة (sent) تعمل، وبلا حجز مخزون (قرار الشركة 24/11/2026).
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/sales_order_flow.dart';

import 'scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int product;
  late int soCustomer; // DEFECT-010: التحويل إلى فاتورة آجلة يتطلّب عميلاً

  setUp(() async {
    w = await ScenarioWorld.create();
    product = await w.addProduct('SO1', price: 100, cost: 60, stock: 50);
    soCustomer = await w.addCustomer('عميل أمر بيع');
  });
  tearDown(() => w.dispose());

  Future<int> newOrder({double qty = 5}) => w.db.createSalesOrder(
        customerId: soCustomer,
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

  Future<double> reserved() async => (await (w.db.select(w.db.inventoryBalances)
            ..where((b) => b.productId.equals(product)))
          .getSingle())
      .reservedQuantity;

  Future<String> status(int id) async =>
      (await w.db.getSalesOrderById(id))!.status;

  Future<int> invoices() async => (await w.db
          .customSelect('select count(*) c from sales_invoices')
          .getSingle())
      .data['c'] as int;

  group('خريطة المراحل', () {
    test('الحالات القديمة تُعرَض بالمراحل الجديدة', () {
      expect(salesOrderStageOf('draft'), SalesOrderStage.draft);
      expect(salesOrderStageOf('sent'), SalesOrderStage.draft);
      expect(salesOrderStageOf('confirmed'), SalesOrderStage.confirmed);
      expect(salesOrderStageOf('delivered'), SalesOrderStage.invoiced);
      expect(salesOrderStageOf('cancelled'), SalesOrderStage.cancelled);
      expect(salesOrderStageOf('weird'), SalesOrderStage.draft);
    });
    test('جدول الانتقالات', () {
      expect(salesOrderTransitionAllowed('draft', 'confirmed'), isTrue);
      expect(salesOrderTransitionAllowed('sent', 'confirmed'), isTrue);
      expect(salesOrderTransitionAllowed('confirmed', 'cancelled'), isTrue);
      expect(salesOrderTransitionAllowed('cancelled', 'draft'), isTrue);
      expect(salesOrderTransitionAllowed('delivered', 'confirmed'), isFalse);
      expect(salesOrderTransitionAllowed('delivered', 'cancelled'), isFalse);
      expect(salesOrderTransitionAllowed('draft', 'delivered'), isFalse);
      // P3-ج3: التحويلُ الكلي يشترط الاعتماد ⇒ لا زرَّ للمسودة/المرسَل.
      expect(salesOrderCanConvert('draft', null), isFalse);
      expect(salesOrderCanConvert('sent', null), isFalse);
      expect(salesOrderCanConvert('confirmed', null), isTrue);
      expect(salesOrderCanConvert('delivered', 5), isFalse);
      expect(salesOrderCanConvert('cancelled', null), isFalse);
    });
  });

  group('الانتقالات على القاعدة الحقيقية', () {
    test('مسودة → مؤكد لا يحجز؛ مؤكد → ملغي لا يمسّ شيئاً؛ ملغي → مسودة', () async {
      final id = await newOrder();
      expect(await reserved(), 0);
      await w.db.updateSalesOrderStatus(id, 'confirmed');
      expect(await status(id), 'confirmed');
      expect(await reserved(), 0);
      expect(await w.stock(product), closeTo(50, kEps));
      await w.db.updateSalesOrderStatus(id, 'cancelled', reason: 'سبب اختبار');
      expect(await reserved(), 0);
      expect(await w.stock(product), closeTo(50, kEps));
      await w.db.updateSalesOrderStatus(id, 'draft');
      expect(await status(id), 'draft');
    });

    test('مؤكد → فاتورة: يخصم المخزون (بلا حجز) ويربط ويصير مفوتراً', () async {
      final id = await newOrder();
      await w.db.updateSalesOrderStatus(id, 'confirmed');
      final inv = await w.db.convertSOToInvoice(id);
      final so = (await w.db.getSalesOrderById(id))!;
      expect(so.status, 'delivered');
      expect(so.convertedToInvoiceId, inv);
      expect(await reserved(), 0);
      expect(await w.stock(product), closeTo(45, kEps));
    });

    // P3-ج3 (قرار المالك 2026-11-26): كان «تحويل بضغطة من مسودة»؛ صار الكليُّ
    // يشترط الاعتماد كالجزئي ⇒ المسودةُ تُرفض ولا أثر، وبعد الاعتماد ينجح.
    test('تحويل كلي من مسودة يُرفض بلا أثر؛ وبعد الاعتماد يُحوَّل', () async {
      final id = await newOrder(qty: 2);
      await expectLater(
          w.db.convertSOToInvoice(id),
          throwsA(predicate((e) => e.toString().contains('لا يُحوَّل إلا طلب بيع معتمد'))));
      expect(await status(id), 'draft');
      expect(await invoices(), 0);
      expect(await w.stock(product), closeTo(50, kEps));
      await w.db.updateSalesOrderStatus(id, 'confirmed');
      final inv = await w.db.convertSOToInvoice(id);
      expect(inv, greaterThan(0));
      expect(await status(id), 'delivered');
      expect(await w.stock(product), closeTo(48, kEps));
    });

    test('الحالة القديمة sent تتأكد وتتحوّل', () async {
      final id = await newOrder();
      await w.db.updateSalesOrderStatus(id, 'sent');
      await w.db.updateSalesOrderStatus(id, 'confirmed');
      expect(await w.db.convertSOToInvoice(id), greaterThan(0));
    });

    test('تحويل مكرَّر يعيد الفاتورة نفسها بلا خصم مخزون ثانٍ', () async {
      final id = await newOrder();
      await w.db.updateSalesOrderStatus(id, 'confirmed');
      final a = await w.db.convertSOToInvoice(id);
      final b = await w.db.convertSOToInvoice(id);
      expect(b, a);
      expect(await invoices(), 1);
      expect(await w.stock(product), closeTo(45, kEps));
    });

    test('مفوتر: لا تأكيد ولا إلغاء؛ ملغي: لا تحويل؛ الحذف للمسودة فقط', () async {
      final id = await newOrder();
      await w.db.updateSalesOrderStatus(id, 'confirmed');
      await w.db.convertSOToInvoice(id);
      await expectLater(
          w.db.updateSalesOrderStatus(id, 'cancelled', reason: 'سبب اختبار'), throwsException);
      await expectLater(
          w.db.updateSalesOrderStatus(id, 'confirmed'), throwsException);
      await expectLater(w.db.deleteSalesOrder(id), throwsException);
      expect(await w.stock(product), closeTo(45, kEps));

      final c = await newOrder();
      await w.db.updateSalesOrderStatus(c, 'cancelled', reason: 'سبب اختبار');
      await expectLater(w.db.convertSOToInvoice(c), throwsException);
      final d = await newOrder();
      await w.db.deleteSalesOrder(d);
      expect(await w.db.getSalesOrderById(d), isNull);
      expect(const Value(1).present, isTrue);
    });
  });
}
