// ح-5 (ج-2): المسارات الشقيقة لإعادة الترحيل/التعديل بمدفوعٍ يتجاوز الإجمالي.
// المشتريات: القيد مشتقٌّ من الإجمالي وحده والدفع سندٌ مستقلٌّ متّزن؛ تُثبَّت
// بقيم عدائية. الدفع المقسَّم في المبيعات: الفكّة تُخصم من حصّة النقد.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart'
    show salesRepositoryProvider;
import '../../audit_repro/financial_statements/_fs_world.dart';

PurchaseInvoiceItemsCompanion _pLine(int p, double qty, double cost) =>
    PurchaseInvoiceItemsCompanion.insert(
      invoiceId: 0,
      productId: p,
      quantity: qty,
      unitCost: cost,
      total: qty * cost,
    );

void main() {
  late ScenarioWorld w;
  setUp(() async {
    w = await ScenarioWorld.create();
  });
  tearDown(() async => w.dispose());

  group('مشتريات: دفعٌ يتجاوز الإجمالي (100) بقيم عدائية', () {
    for (final extra in [0.001, 0.010, 0.011, 0.5]) {
      final paid = 100 + extra;
      test('تعديل بـ paid=$paid: القيود متّزنة والرصيد = −$extra', () async {
        final supplier = await w.addSupplier('مورد $extra');
        final p = await w.addProduct('PUR-$extra');
        final id = await w.db.createPurchaseInvoice(
          supplierId: supplier,
          warehouseId: w.warehouseId,
          paid: 0,
          paymentMethod: 'credit',
          items: [_pLine(p, 1, 100)],
        );
        await w.grant(PermissionCodes.purchasesEdit);
        await w.db.updatePurchaseInvoice(
          invoiceId: id,
          supplierId: supplier,
          warehouseId: w.warehouseId,
          paid: paid,
          paymentMethod: 'cash',
          discount: 0,
          userId: w.userId,
          items: [_pLine(p, 1, 100)],
        );
        expect(await w.unbalancedEntries(), isEmpty);
        expect(await w.partyBalance(supplier), closeTo(-extra, 0.0005));
      });

      test('إنشاء بـ paid=$paid: القيود متّزنة', () async {
        final supplier = await w.addSupplier('مورد إنشاء $extra');
        final p = await w.addProduct('PURC-$extra');
        await w.db.createPurchaseInvoice(
          supplierId: supplier,
          warehouseId: w.warehouseId,
          paid: paid,
          paymentMethod: 'cash',
          items: [_pLine(p, 1, 100)],
        );
        expect(await w.unbalancedEntries(), isEmpty);
        expect(await w.partyBalance(supplier), closeTo(-extra, 0.0005));
      });
    }
  });

  group('مبيعات: دفعٌ مقسَّم (نقد + بنك) يتجاوز الإجمالي 16', () {
    Future<int> sellSplit(double cash, double bank, int p) async {
      final bankSafe = (await w.db.getDefaultSafeByType('bank'))!.id;
      final r = await w.sales.completeSalesTransaction(SaleRequest(
        items: [w.line(p, 2, 8)],
        warehouseId: w.warehouseId,
        userId: w.userId,
        paymentMethod: 'multiple',
        paidAmount: cash + bank,
        cashAmount: cash,
        bankAmount: bank,
        taxEnabled: false,
        cashSafeId: w.cashSafeId,
        bankSafeId: bankSafe,
      ));
      expect(r.isSuccess, isTrue, reason: r.errorMessage);
      return r.invoiceId!;
    }

    for (final extra in [0.001, 0.010, 0.011, 0.5]) {
      test('نقد ${10 + extra} + بنك 6: الفكّة من النقد ⇒ paid=16 وcash=10', () async {
        final p = await w.addProduct('SPLIT-$extra', price: 8, cost: 5, stock: 10);
        final id = await sellSplit(10 + extra, 6, p);
        final inv = (await w.db.getSalesInvoiceById(id))!;
        expect(inv.paid, 16.0);
        expect(inv.cashPaid, 10.0);
        expect(inv.bankPaid, 6.0);
        expect(await w.unbalancedEntries(), isEmpty);
      });
    }

    test('زيادةٌ في البنك (فوق حصّة النقد) ليست فكّة: مرفوضة ولا فاتورة', () async {
      final p = await w.addProduct('SPLIT-BANK', price: 8, cost: 5, stock: 10);
      final bankSafe = (await w.db.getDefaultSafeByType('bank'))!.id;
      try {
        final r = await w.sales.completeSalesTransaction(SaleRequest(
          items: [w.line(p, 2, 8)],
          warehouseId: w.warehouseId,
          userId: w.userId,
          paymentMethod: 'multiple',
          paidAmount: 16.5,
          cashAmount: 0,
          bankAmount: 16.5,
          taxEnabled: false,
          cashSafeId: w.cashSafeId,
          bankSafeId: bankSafe,
        ));
        expect(r.isFailure, isTrue);
      } on Object {
        // رفضٌ باستثناء مقبول.
      }
      final n = (await w.db.customSelect('SELECT COUNT(*) n FROM sales_invoices').getSingle())
          .read<int>('n');
      expect(n, 0);
    });
  });

  test('تعديل فاتورة مقسَّمة (نقد+بنك) بنقد زائد لا يترك paid ≠ مجموع الأرجل', () async {
    final p = await w.addProduct('SPLIT-EDIT', price: 8, cost: 5, stock: 10);
    final bankSafe = (await w.db.getDefaultSafeByType('bank'))!.id;
    final r = await w.sales.completeSalesTransaction(SaleRequest(
      items: [w.line(p, 2, 8)],
      warehouseId: w.warehouseId,
      userId: w.userId,
      paymentMethod: 'multiple',
      paidAmount: 16,
      cashAmount: 10,
      bankAmount: 6,
      taxEnabled: false,
      cashSafeId: w.cashSafeId,
      bankSafeId: bankSafe,
    ));
    final id = r.invoiceId!;
    await w.container.read(salesRepositoryProvider).updateFullSalesInvoice(
          invoiceId: id,
          userId: w.userId,
          warehouseId: w.warehouseId,
          paid: 16.01,
          paymentMethod: 'multiple',
          items: [w.line(p, 2, 8)],
        );
    final inv = (await w.db.getSalesInvoiceById(id))!;
    expect(inv.paid, 16.0);
    expect(await w.unbalancedEntries(), isEmpty);
    expect(inv.cashPaid + inv.bankPaid, closeTo(inv.paid, 0.0005));
  });

  test('تعديل فاتورة مقسَّمة بتغيير المدفوع (15 من 16) — يجب أن يُرحَّل متّزناً',
      () async {
    final p = await w.addProduct('SPLIT-EDIT2', price: 8, cost: 5, stock: 10);
    final bankSafe = (await w.db.getDefaultSafeByType('bank'))!.id;
    final customer = await w.addCustomer('split edit');
    final r = await w.sales.completeSalesTransaction(SaleRequest(
      items: [w.line(p, 2, 8)],
      customerId: customer,
      warehouseId: w.warehouseId,
      userId: w.userId,
      paymentMethod: 'multiple',
      paidAmount: 16,
      cashAmount: 10,
      bankAmount: 6,
      taxEnabled: false,
      cashSafeId: w.cashSafeId,
      bankSafeId: bankSafe,
    ));
    await w.container.read(salesRepositoryProvider).updateFullSalesInvoice(
          invoiceId: r.invoiceId!,
          userId: w.userId,
          customerId: customer,
          warehouseId: w.warehouseId,
          paid: 15,
          paymentMethod: 'multiple',
          items: [w.line(p, 2, 8)],
        );
    expect(await w.unbalancedEntries(), isEmpty);
  });
}
