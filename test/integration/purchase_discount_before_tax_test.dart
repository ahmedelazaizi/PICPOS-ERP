// قرارُ المالك 2026-11-20 (أ): خصمُ المستند في المشتريات **قبل** الضريبة كالمبيعات.
//
// كان `createPurchaseInvoice` يحفظ الضريبةَ كما وصلته (على الإجماليّ) ثمّ يطرح
// خصمَ المستند من الإجماليّ: 100 بخصم 10 وضريبة 16% ⇒ 106، والصحيحُ 104.4
// (الضريبةُ 14.4 على الباقي 90). هذا الملفُّ يثبّت بأرقامٍ مكتوبةٍ باليد (لا
// مقارنةً بدالّةٍ تحسب الشيءَ نفسَه) الإجماليَّ المحفوظَ، وأثرَه على القيد
// (متّزنٌ، وضريبةُ المدخلات 14.4) ورصيدِ المورّد، ومرتجعَ الشراء الذي يعكس
// الضريبةَ المحفوظةَ نفسَها، والتعديلَ، وعاملَ وحدةِ الشراء الأقلَّ من 1 (ج).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/purchases_repository_impl.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';

void main() {
  late AppDatabase db;
  late PurchasesRepositoryImpl repo;
  late int warehouseId;
  late int supplierId;
  var seq = 0;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    repo = PurchasesRepositoryImpl(
      db,
      AccountingService(
        DriftAccountingRepository(db),
        _StubParties(),
        _StubTreasury(),
        _StubProducts(),
        _StubInventory(),
        _StubSettings(),
        _StubAudit(),
      ),
    );
    warehouseId = (await db.getDefaultWarehouse())!.id;
    supplierId = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'مورد الخصم', isSupplier: const Value(true)));
  });

  tearDown(() async => db.close());

  Future<int> product({double rate = 0}) => db.insertProduct(
        ProductsCompanion.insert(
          code: 'DBT-${seq++}',
          name: 'صنف $seq',
          salePrice: const Value(1),
          costPrice: const Value(1),
          currentStock: const Value(0),
          trackInventory: const Value(true),
          taxRate: Value(rate),
        ),
      );

  PurchaseInvoiceItemsCompanion line(
    int productId,
    double qty,
    double cost, {
    double rate = 0,
    // `null` ⇒ لم يُمرَّر مبلغ؛ و0 ⇒ سطرٌ معفىً/مُطفأ الحبّة.
    double? taxAmount,
    double discount = 0,
  }) =>
      PurchaseInvoiceItemsCompanion.insert(
        invoiceId: 0,
        productId: productId,
        quantity: qty,
        unitCost: cost,
        taxRate: Value(rate),
        taxAmount:
            taxAmount == null ? const Value.absent() : Value(taxAmount),
        discount: Value(discount),
        total: qty * cost,
      );

  // المديرُ المزروع يملك purchases_edit (تجاوزُ مدير النظام).
  Future<int> adminId() async => (await db
          .customSelect("SELECT id FROM users WHERE username = 'admin' LIMIT 1")
          .getSingle())
      .read<int>('id');

  Future<PurchaseInvoiceData> header(int id) async =>
      (await db.getPurchaseInvoiceById(id))!;

  Future<List<PurchaseInvoiceItem>> itemsOf(int id) => (db
          .select(db.purchaseInvoiceItems)
        ..where((i) => i.invoiceId.equals(id)))
      .get();

  Future<double> supplierBalance() async =>
      (await (db.select(db.parties)..where((p) => p.id.equals(supplierId)))
              .getSingle())
          .balance;

  /// قيدُ الفاتورة: (مدين، دائن، سطوره).
  Future<(double, double, List<JournalEntryLine>)> jeOf(int invoiceId,
      {String ref = 'purchase_invoice'}) async {
    final entry = await (db.select(db.journalEntries)
          ..where((e) =>
              e.referenceType.equals(ref) & e.referenceId.equals(invoiceId)))
        .getSingle();
    final lines = await (db.select(db.journalEntryLines)
          ..where((l) => l.entryId.equals(entry.id)))
        .get();
    return (
      lines.fold<double>(0, (s, l) => s + l.debit),
      lines.fold<double>(0, (s, l) => s + l.credit),
      lines,
    );
  }

  group('الخصمُ قبل الضريبة — المحفوظ', () {
    test('100 بخصم مستند 10 وضريبة 16% ⇒ 104.400 (لا 106)', () async {
      final p = await product(rate: 16);
      final id = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        discount: 10,
        items: [line(p, 1, 100, rate: 16, taxAmount: 16)], // ضريبةٌ على الإجماليّ
      );
      final h = await header(id);
      expect(h.subtotal, closeTo(90.0, 0.0005));
      expect(h.discount, closeTo(10.0, 0.0005));
      expect(h.tax, closeTo(14.4, 0.0005), reason: 'الضريبةُ على الباقي 90');
      expect(h.total, closeTo(104.4, 0.0005), reason: 'كان 106');

      final it = (await itemsOf(id)).single;
      expect(it.unitCost, closeTo(90.0, 0.0005));
      expect(it.taxAmount, closeTo(14.4, 0.0005));
      expect(it.total, closeTo(104.4, 0.0005));

      // أثرُ القيد: مدخلاتٌ 14.4 والذمّةُ 104.4 والقيدُ متّزن.
      final (debit, credit, lines) = await jeOf(id);
      expect(debit, closeTo(credit, 0.0005), reason: 'قيدُ الشراء متّزن');
      expect(credit, closeTo(104.4, 0.0005));
      expect(lines.map((l) => l.debit).where((d) => d > 0).toList()..sort(),
          [closeTo(14.4, 0.0005), closeTo(90.0, 0.0005)]);
      expect(await supplierBalance(), closeTo(h.total, 0.0005),
          reason: 'رصيدُ المورّد = المجموع');
    });

    test('ضريبةٌ مُرسَلةٌ على الإجماليّ لا تتجاوز القاعدة', () async {
      final p = await product(rate: 14);
      final id = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        discount: 10,
        items: [line(p, 2, 50, rate: 14, taxAmount: 14)],
      );
      final h = await header(id);
      expect(h.tax, closeTo(12.6, 0.0005));
      expect(h.total, closeTo(102.6, 0.0005));
    });

    test('بلا مبلغِ ضريبةٍ مُمرَّر تُحسَب من النسبة على الصافي', () async {
      final p = await product(rate: 16);
      final id = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        discount: 10,
        items: [line(p, 1, 100, rate: 16)],
      );
      final h = await header(id);
      expect(h.tax, closeTo(14.4, 0.0005));
      expect(h.total, closeTo(104.4, 0.0005));
    });

    test('سطرٌ معفىً (taxAmount=0) يبقى معفىً بجوار سطرٍ خاضع + خصمُ سطر',
        () async {
      final p1 = await product(rate: 16);
      final p2 = await product();
      // السطر1: 10×10=100 خصمُ سطرٍ 50 ⇒ 50؛ السطر2 معفىً 10×90=900.
      // خصمُ المستند الكلّيّ 70 (سطرٌ 50 + ترويسةٌ 20) ⇒ الباقي 20 على 950.
      // صافي1 = 50×930/950 = 48.947 ⇒ ضريبة 16% = 7.832؛ صافي2 = 881.053.
      final id = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        discount: 70,
        items: [
          line(p1, 10, 10, rate: 16, taxAmount: 8, discount: 50),
          line(p2, 10, 90, taxAmount: 0),
        ],
      );
      final h = await header(id);
      expect(h.subtotal, closeTo(930.0, 0.0005));
      expect(h.tax, closeTo(7.832, 0.0005));
      expect(h.total, closeTo(937.832, 0.0005));
      final its = await itemsOf(id);
      expect(its.map((i) => i.taxAmount).reduce((a, b) => a + b),
          closeTo(h.tax, 0.0005),
          reason: 'مجموعُ ضرائب السطور = ضريبةُ الترويسة');
      expect(its.where((i) => i.taxAmount == 0), hasLength(1));
      final (debit, credit, _) = await jeOf(id);
      expect(debit, closeTo(credit, 0.0005));
      expect(await supplierBalance(), closeTo(937.832, 0.0005));
    });

    test('التعديل يطبّق القاعدةَ نفسَها', () async {
      final p = await product(rate: 16);
      final id = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        items: [line(p, 1, 100, rate: 16, taxAmount: 16)],
      );
      expect((await header(id)).total, closeTo(116.0, 0.0005));

      await db.updatePurchaseInvoice(
        invoiceId: id,
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        discount: 10,
        userId: await adminId(),
        items: [line(p, 1, 100, rate: 16, taxAmount: 16)],
      );
      final h = await header(id);
      expect(h.tax, closeTo(14.4, 0.0005));
      expect(h.total, closeTo(104.4, 0.0005));
      // إعادةُ الترحيل بعد التعديل تختم القيدَ 'purchase' (utoPostPurchase).
      final (debit, credit, _) = await jeOf(id, ref: 'purchase');
      expect(debit, closeTo(credit, 0.0005));
      expect(credit, closeTo(104.4, 0.0005));
      expect(await supplierBalance(), closeTo(104.4, 0.0005));
    });
  });

  group('مرتجعُ الشراء يعكس الضريبةَ المحفوظةَ نفسَها', () {
    test('مرتجعٌ كاملٌ لفاتورةٍ بخصمٍ وضريبة 16%', () async {
      final p = await product(rate: 16);
      final id = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        discount: 10,
        items: [line(p, 1, 100, rate: 16, taxAmount: 16)],
      );
      final invoice = await header(id);
      final stored = (await itemsOf(id)).single;

      final refund = await repo.processPurchaseReturn(
        invoice: invoice,
        returnItems: [
          PurchaseReturnItem(
            itemId: stored.id,
            productId: p,
            returnQuantity: 1,
            unitCost: stored.unitCost,
            taxAmount: stored.taxAmount,
            originalQuantity: stored.quantity,
          ),
        ],
      );
      // القيمةُ المُرجَعة هي الصافي (بلا الضريبة)؛ والضريبةُ في القيد أدناه.
      expect(refund, closeTo(90.0, 0.0005));
      final (debit, credit, lines) = await jeOf(id, ref: 'purchase_return');
      expect(debit, closeTo(credit, 0.0005));
      expect(debit, closeTo(104.4, 0.0005));
      expect(lines.where((l) => l.credit > 0).map((l) => l.credit).toList()
        ..sort(), [closeTo(14.4, 0.0005), closeTo(90.0, 0.0005)]);
      expect(await supplierBalance(), closeTo(0.0, 0.0005),
          reason: 'الذمّةُ تُصفَّر بعد مرتجعٍ كامل');
    });

    test('مرتجعٌ جزئيٌّ يقسّط الضريبةَ المحفوظةَ بنسبة الكمّيّة', () async {
      final p = await product(rate: 16);
      final id = await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        discount: 20,
        items: [line(p, 10, 10, rate: 16, taxAmount: 16)],
      );
      final invoice = await header(id);
      expect(invoice.tax, closeTo(12.8, 0.0005)); // (100−20)×16%
      final stored = (await itemsOf(id)).single;
      await repo.processPurchaseReturn(
        invoice: invoice,
        returnItems: [
          PurchaseReturnItem(
            itemId: stored.id,
            productId: p,
            returnQuantity: 5,
            unitCost: stored.unitCost,
            taxAmount: stored.taxAmount,
            originalQuantity: stored.quantity,
          ),
        ],
      );
      final (debit, credit, lines) = await jeOf(id, ref: 'purchase_return');
      expect(debit, closeTo(credit, 0.0005));
      // نصفُ 80 صافياً + نصفُ 12.8 ضريبةً.
      expect(debit, closeTo(46.4, 0.0005));
      expect(lines.where((l) => l.credit > 0).map((l) => l.credit).toList()
        ..sort(), [closeTo(6.4, 0.0005), closeTo(40.0, 0.0005)]);
    });
  });

  group('عاملُ وحدة الشراء الأقلُّ من 1 (ج)', () {
    test('نصفُ كرتونة: 10 وحدةٍ بـ20 ⇒ 5 وحدات أساسٍ بتكلفة 40 (قيمة 200)',
        () async {
      final p = await product();
      final id = await repo.createInvoice(
        CreatePurchaseInvoiceParams(
          supplierId: supplierId,
          warehouseId: warehouseId,
          paid: 0,
          paymentMethod: 'credit',
          items: [
            PurchaseItemParams(
              productId: p,
              quantity: 10,
              unitCost: 20,
              salePrice: 1,
              taxRate: 0,
              taxAmount: 0,
              quantityInBase: 0.5,
              unitName: 'نصف كرتونة',
            ),
          ],
        ),
      );
      final it = (await itemsOf(id)).single;
      expect(it.quantity, closeTo(5.0, 0.0005));
      expect(it.unitCost, closeTo(40.0, 0.0005),
          reason: 'كانت 20 فتُسجَّل 100 بدل 200');
      expect(it.total, closeTo(200.0, 0.0005));
      expect((await header(id)).total, closeTo(200.0, 0.0005));
      final prod = (await db.getProductById(p))!;
      expect(prod.currentStock, closeTo(5.0, 0.0005));
      expect(prod.costPrice, closeTo(40.0, 0.0005));
    });

    test('معاملٌ 24 يبقى كما كان (كرتونة ⇒ 24 قطعة)', () async {
      final p = await product();
      final id = await repo.createInvoice(
        CreatePurchaseInvoiceParams(
          supplierId: supplierId,
          warehouseId: warehouseId,
          paid: 0,
          paymentMethod: 'credit',
          items: [
            PurchaseItemParams(
              productId: p,
              quantity: 2,
              unitCost: 48,
              salePrice: 1,
              taxRate: 0,
              taxAmount: 0,
              quantityInBase: 24,
              unitName: 'كرتونة',
            ),
          ],
        ),
      );
      final it = (await itemsOf(id)).single;
      expect(it.quantity, closeTo(48.0, 0.0005));
      expect(it.unitCost, closeTo(2.0, 0.0005));
      expect((await header(id)).total, closeTo(96.0, 0.0005));
    });
  });
}

class _StubParties implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}

class _StubTreasury implements ITreasuryRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}

class _StubProducts implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}

class _StubInventory implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}

class _StubSettings implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}

class _StubAudit implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}