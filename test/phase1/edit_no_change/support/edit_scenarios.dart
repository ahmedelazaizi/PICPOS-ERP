// السيناريوهاتُ نفسُها على المحرّكين: يستدعيها ملفُّ SQLite وملفُّ PostgreSQL.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';

import 'edit_world.dart';

/// سطورُ مشترياتٍ وخصمُ ترويسةٍ؛ والصعبُ منها ما لا تُقسَم قيمتُه على كمّيّته.
typedef PurchaseShape = ({
  String name,
  List<({double qty, double cost, double tax, double discount})> lines,
  double header,
});

const purchaseShapes = <PurchaseShape>[
  (
    name: 'سطر بلا ضريبة ولا خصم',
    lines: [(qty: 10, cost: 5, tax: 0, discount: 0)],
    header: 0,
  ),
  (
    name: 'ضريبة 16% وخصم سطر وخصم ترويسة',
    lines: [
      (qty: 10, cost: 10, tax: 16, discount: 7.5),
      (qty: 4, cost: 2.25, tax: 0, discount: 0),
    ],
    header: 3.333,
  ),
  (
    name: 'قيمة لا تُقسَم: 3 وحدات بخصم 1 من 11 (10/3)',
    lines: [(qty: 3, cost: 11 / 3, tax: 16, discount: 1)],
    header: 0,
  ),
  (
    name: 'كسور وخصم ترويسة يترك باقي توزيع',
    lines: [
      (qty: 2.5, cost: 7.777, tax: 16, discount: 0.333),
      (qty: 7, cost: 1.111, tax: 16, discount: 0),
      (qty: 3, cost: 3.333, tax: 4, discount: 0),
    ],
    header: 1.111,
  ),
];

/// طريقةُ الدفع ونسبةُ المدفوع من الصافي.
const payments = <(String, double)>[
  ('cash', 1),
  ('credit', 0),
  ('cash', 0.4),
  ('card', 1),
];

void editScenarios(Future<AppDatabase> Function() open) {
  late EditWorld w;

  setUp(() async => w = await EditWorld.create(await open()));
  tearDown(() => w.container.dispose());

  Future<List<PicPosInvoiceLine>> linesOf(PurchaseShape shape) async => [
        for (final l in shape.lines)
          PicPosInvoiceLine(
            productId: await w.product(tax: l.tax),
            productName: 'p',
            quantity: l.qty,
            unitPrice: l.cost,
            discount: l.discount,
            taxRate: l.tax,
            taxEnabled: l.tax > 0,
          ),
      ];

  Future<int> buyShape(PurchaseShape shape, (String, double) payment) async {
    final lines = await linesOf(shape);
    final net = PicPosInvoiceTotals.from(lines,
            headerDiscount: shape.header, kind: PicPosInvoiceKind.purchase)
        .net;
    return w.buy(lines,
        headerDiscount: shape.header,
        method: payment.$1,
        paid: double.parse((net * payment.$2).toStringAsFixed(3)));
  }

  /// فاتورةُ 10×5 نقداً — أساسُ اختبارات التعديل الحقيقيّ.
  Future<int> buyTenAtFive({String method = 'cash', double paid = 50}) async =>
      w.buy([
        PicPosInvoiceLine(
            productId: await w.product(),
            productName: 'p',
            quantity: 10,
            unitPrice: 5),
      ], method: method, paid: paid);

  group('مشتريات: حفظٌ بلا تغيير', () {
    for (final shape in purchaseShapes) {
      test('لا قيدَ ولا حركةَ ولا رصيدَ يتغيّر — ${shape.name}', () async {
        for (final payment in payments) {
          final id = await buyShape(shape, payment);
          final before = await w.books();
          for (var i = 0; i < 2; i++) {
            expect(await w.resave(id), PurchaseEditOutcome.unchanged,
                reason: '$payment');
          }
          expect(await w.books(), before, reason: '$payment');
        }
      });
    }

    test('بعد بيع بعض البضاعة وشراءٍ لاحق: متوسّطُ التكلفة لا يتحرّك', () async {
      final productId = await w.product();
      final line = PicPosInvoiceLine(
          productId: productId, productName: 'p', quantity: 10, unitPrice: 5);
      final first = await w.buy([line]);
      await w.buy([line.copyWith(unitPrice: 7)]);
      final sale = await w.sales.completeSalesTransaction(SaleRequest(
        items: [w.saleLine(productId, 15, 20)],
        customerId: w.customerId,
        warehouseId: w.warehouseId,
        userId: w.userId,
        paymentMethod: 'credit',
        paidAmount: 0,
        taxEnabled: false,
      ));
      expect(sale.isSuccess, isTrue, reason: sale.errorMessage);
      final before = await w.books();
      await w.resave(first);
      expect(await w.books(), before);
      expect((await w.db.getProductById(productId))!.costPrice,
          closeTo(6, 0.0005));
    });

    test('دفعةُ صلاحيةٍ استُهلك بعضُها لا تُعاد كاملة', () async {
      final productId = await w.product(expiry: true);
      final id = await w.buy([
        PicPosInvoiceLine(
          productId: productId,
          productName: 'p',
          quantity: 10,
          unitPrice: 5,
          trackExpiry: true,
          batchNumber: 'B1',
          expiryDate: DateTime.now().add(const Duration(days: 200)),
        ),
      ]);
      await w.sales.completeSalesTransaction(SaleRequest(
        items: [w.saleLine(productId, 4, 20)],
        customerId: w.customerId,
        warehouseId: w.warehouseId,
        userId: w.userId,
        paymentMethod: 'credit',
        paidAmount: 0,
        taxEnabled: false,
      ));
      expect(await w.scalar('SELECT SUM(quantity) FROM product_batches'), 6);
      final before = await w.books();
      await w.resave(id);
      expect(await w.books(), before);
    });

    test('بعد مرتجعٍ ودفعةٍ لاحقة: الحالةُ والبنودُ والسندات كما هي', () async {
      final id = await buyTenAtFive(method: 'credit', paid: 0);
      final item = (await w.db.getPurchaseInvoiceItems(id)).single;
      await w.purchases.processPurchaseReturn(
        invoice: (await w.db.getPurchaseInvoiceById(id))!,
        returnItems: [
          PurchaseReturnItem(
            itemId: item.id,
            productId: item.productId,
            returnQuantity: 2,
            unitCost: item.unitCost,
            taxAmount: 0,
            originalQuantity: item.quantity,
          ),
        ],
      );
      await w.db.addPurchasePayment(
          invoiceId: id, amount: 15, userId: w.userId);
      final before = await w.books();
      await w.resave(id);
      expect(await w.books(), before);
    });

    test('الملاحظاتُ وحدَها تُحفَظ بلا أيّ أثرٍ ماليّ', () async {
      final id = await buyTenAtFive();
      final before = await w.books();
      expect(await w.resave(id, notes: 'ملاحظة جديدة'),
          PurchaseEditOutcome.textOnly);
      expect(await w.books(), before);
      expect((await w.db.getPurchaseInvoiceById(id))!.notes, 'ملاحظة جديدة');
    });
  });

  group('مشتريات: تعديلٌ حقيقيّ', () {
    test('الكمّيّة: أثرٌ واحدٌ جديد وقيودٌ متوازنة', () async {
      final id = await buyTenAtFive();
      final safeBefore = await w.scalar('SELECT SUM(balance) FROM safes');
      await w.resave(id,
          editLines: (l) => [l.single.copyWith(quantity: 12)], paid: 60);
      final after = (await w.db.getPurchaseInvoiceById(id))!;
      expect(after.total, closeTo(60, 0.0005));
      expect(
          await w.count('journal_entries',
              "reference_type IN ('purchase','purchase_invoice') AND reference_id = $id"),
          1);
      expect(
          await w.count('safe_transactions',
              "reference_type = 'purchase_invoice' AND reference_id = $id"),
          1);
      expect(await w.scalar('SELECT SUM(balance) FROM safes'),
          closeTo(safeBefore - 10, 0.0005));
      final item = (await w.db.getPurchaseInvoiceItems(id)).single;
      final product = (await w.db.getProductById(item.productId))!;
      expect(product.currentStock, closeTo(12, 0.0005));
      expect(product.costPrice, closeTo(5, 0.0005));
      expect((await w.db.getPartyById(w.supplierId))!.balance,
          closeTo(0, 0.0005));
      await w.expectSoundLedger();
    });

    test('سعرٌ أدقُّ من ثلاث منازل: يُعرَض المخزَّن، وكتابةُ المقرَّب تعديل', () async {
      final id = await w.buy([
        PicPosInvoiceLine(
            productId: await w.product(),
            productName: 'p',
            quantity: 10000,
            unitPrice: 0.0124),
      ]);
      final form = await w.reopen(id);
      expect(form.header.total, 124);
      expect(form.lines.single.lineNet, closeTo(124, 0.0005));
      final before = await w.books();
      expect(await w.resave(id), PurchaseEditOutcome.unchanged);
      expect(await w.books(), before);

      expect(
          await w.resave(id,
              editLines: (l) => [l.single.copyWith(unitPrice: 0.012)]),
          PurchaseEditOutcome.reposted);
      expect((await w.db.getPurchaseInvoiceById(id))!.total, 120);
      expect((await w.db.getPartyById(w.supplierId))!.balance, 120);
      await w.expectSoundLedger();
    });

    test('أصغرُ فرقٍ في السعر (0.001) تعديلٌ لا تقريب', () async {
      final id = await buyTenAtFive(method: 'credit', paid: 0);
      await w.resave(id,
          editLines: (l) => [l.single.copyWith(unitPrice: 5.001)]);
      expect((await w.db.getPurchaseInvoiceById(id))!.total,
          closeTo(50.01, 0.0005));
      await w.expectSoundLedger();
    });

    test('طريقةُ الدفع والمدفوعُ والمورّدُ ومركزُ التكلفة ليست «بلا تغيير»',
        () async {
      final id = await buyTenAtFive();
      final other = await w.db.insertParty(PartiesCompanion.insert(
          name: 'مورد آخر',
          isCustomer: const Value(false),
          isSupplier: const Value(true)));
      final center = await w.db.into(w.db.costCenters).insert(
          CostCentersCompanion.insert(code: 'CC-E1', name: 'مركز'));

      await w.resave(id, method: 'card');
      expect((await w.db.getPurchaseInvoiceById(id))!.paymentMethod, 'card');
      await w.resave(id, method: 'credit', paid: 20);
      expect((await w.db.getPartyById(w.supplierId))!.balance,
          closeTo(30, 0.0005));
      await w.resave(id, supplier: other);
      expect((await w.db.getPartyById(w.supplierId))!.balance,
          closeTo(0, 0.0005));
      expect((await w.db.getPartyById(other))!.balance, closeTo(30, 0.0005));
      await w.resave(id, costCenter: center);
      expect((await w.db.getPurchaseInvoiceById(id))!.costCenterId, center);
      await w.expectSoundLedger();

      final before = await w.books();
      await w.resave(id);
      expect(await w.books(), before);
    });
  });

  group('مبيعات', () {
    Future<int> sell(List<CartItemEntity> items,
        {int? customerId,
        String method = 'cash',
        double paid = 0,
        double? cash,
        double? bank,
        bool tax = false,
        double discount = 0}) async {
      final r = await w.sales.completeSalesTransaction(SaleRequest(
        items: items,
        customerId: customerId,
        warehouseId: w.warehouseId,
        userId: w.userId,
        paymentMethod: method,
        paidAmount: paid,
        cashAmount: cash,
        bankAmount: bank,
        taxEnabled: tax,
        taxPercent: 16,
        invoiceDiscountAmount: discount,
      ));
      expect(r.isSuccess, isTrue, reason: r.errorMessage);
      return r.invoiceId!;
    }

    /// ما يرسله حوارُ التعديل: القيمُ المخزَّنةُ كما قُرئت.
    Future<void> resave(int id,
        {String? notes,
        bool detachCustomer = false,
        double? firstQty,
        bool reversed = false}) async {
      final inv = (await w.db.getSalesInvoiceById(id))!;
      final repo = w.container.read(salesRepositoryProvider);
      final read = await repo.getInvoiceItemsWithProduct(id);
      final rows = reversed ? read.reversed.toList() : read;
      await repo.updateFullSalesInvoice(
        invoiceId: id,
        userId: w.userId,
        customerId: detachCustomer ? null : inv.customerId,
        warehouseId: inv.warehouseId,
        paid: inv.paid,
        paymentMethod: inv.paymentMethod,
        notes: notes ?? inv.notes,
        costCenterId: inv.costCenterId,
        items: [
          for (final (i, r) in rows.indexed)
            CartItemEntity(
              productId: r.item.productId,
              productName: r.displayName,
              productCode: '',
              quantity: i == 0 ? firstQty ?? r.item.quantity : r.item.quantity,
              unitPrice: r.item.unitPrice,
              taxRate: r.item.taxRate,
              taxAmount: r.item.taxAmount,
              selectedUnitName: r.item.unitName,
              quantityInBase: r.item.quantityInBase,
            ),
        ],
      );
    }

    test('حفظٌ بلا تغيير بكلّ طرق الدفع مع ضريبةٍ وخصمٍ وصنفٍ بسعرين',
        () async {
      final a = await w.product(cost: 4, stock: 100, tax: 16);
      final b = await w.product(cost: 2, stock: 100);
      // الصنفُ نفسُه بسعر العرض وبالسعر العاديّ — كما تكتبه العروض.
      final items = [
        w.saleLine(a, 3, 6.99, tax: 16),
        w.saleLine(a, 1, 9.5, tax: 16),
        w.saleLine(b, 2.5, 3.333),
      ];
      final credit = await sell(items,
          customerId: w.customerId, method: 'credit', tax: true, discount: 1.25);
      final total = (await w.db.getSalesInvoiceById(credit))!.total;
      final ids = [
        credit,
        await sell(items, paid: total, tax: true, discount: 1.25),
        await sell(items,
            method: 'card', paid: total, bank: total, tax: true, discount: 1.25),
        await sell(items,
            method: 'mixed',
            paid: total,
            cash: 10,
            bank: total - 10,
            tax: true,
            discount: 1.25),
        await sell(items,
            customerId: w.customerId,
            paid: 5,
            tax: true,
            discount: 1.25),
      ];
      for (final id in ids) {
        final before = await w.books();
        await resave(id);
        await resave(id);
        expect(await w.books(), before, reason: 'فاتورة $id');
        await resave(id, notes: 'ملاحظة');
        expect(await w.books(), before, reason: 'ملاحظة على $id');
        expect((await w.db.getSalesInvoiceById(id))!.notes, 'ملاحظة');
      }
    });

    // قراءتا الشاشة والمحرّك بلا `ORDER BY`، وPostgreSQL يعيدهما بترتيبين.
    test('ترتيبُ البنود ليس تغييراً، وكمّيّةُ بندٍ منها تغيير', () async {
      final a = await w.product(cost: 4, stock: 100);
      final b = await w.product(cost: 2, stock: 100);
      final id = await sell([
        w.saleLine(a, 3, 6),
        w.saleLine(a, 1, 9),
        w.saleLine(b, 2, 3),
      ], paid: 33);
      final before = await w.books();
      await resave(id, reversed: true);
      expect(await w.books(), before);
      final entries = await w.count('journal_entries');
      await resave(id, reversed: true, firstQty: 1);
      expect(await w.count('journal_entries'), greaterThan(entries));
    });

    test('«بلا عميل» على فاتورة «عميل نقدي» ليس تغييراً، وعلى عميلٍ مسجَّل تغيير',
        () async {
      final p = await w.product(cost: 4, stock: 10);
      final walkIn = await sell([w.saleLine(p, 1, 10)], paid: 10);
      expect(
          await w.db.isCashCustomer(
              (await w.db.getSalesInvoiceById(walkIn))!.customerId),
          isTrue);
      final before = await w.books();
      await resave(walkIn, detachCustomer: true);
      expect(await w.books(), before);

      final named =
          await sell([w.saleLine(p, 1, 10)], customerId: w.customerId, paid: 10);
      await resave(named, detachCustomer: true);
      expect((await w.db.getSalesInvoiceById(named))!.customerId, isNull);
    });

    test('تعديلٌ حقيقيٌّ يعكس القديمَ ويثبت الجديدَ مرّةً واحدة', () async {
      final p = await w.product(cost: 4, stock: 10);
      final id = await sell([w.saleLine(p, 2, 10)],
          customerId: w.customerId, method: 'credit');
      final entries = await w.count('journal_entries');
      await resave(id, firstQty: 3);
      expect(await w.count('journal_entries'), entries + 2);
      expect((await w.db.getPartyById(w.customerId))!.balance,
          closeTo(30, 0.0005));
      expect((await w.db.getProductById(p))!.currentStock, closeTo(7, 0.0005));
      await w.expectSoundLedger();
    });
  });
}
