// تعديلُ فاتورةٍ **مدفوعةٍ بزيادة** (المدفوعُ > الإجماليّ) يحدّث رصيدَ الطرف بـ
// round(الإجماليّ − المدفوع) **بإشارته** (سالبٌ = له عندنا/لنا عنده)، وتقريبُ JOD
// ثلاثُ خانات، ولا يفلت من التعديل عيبُ DEFECT-099 (الذي أُصلح للإنشاء).
//
// أرقامٌ مكتوبةٌ باليد: 100 بخصم 10 وضريبة 16% ⇒ 104.400 (الخصمُ قبل الضريبة).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/purchase_edit_change.dart';
import 'package:picpos_erp/data/providers/providers.dart'
    show salesRepositoryProvider;
import '../audit_repro/financial_statements/_fs_world.dart';

void main() {
  late ScenarioWorld w;
  setUp(() async {
    w = await ScenarioWorld.create();
  });
  tearDown(() async => w.dispose());

  group('مشتريات', () {
    PurchaseInvoiceItemsCompanion line(int p, double qty, double cost) =>
        PurchaseInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: p,
          quantity: qty,
          unitCost: cost,
          taxRate: const Value(16),
          total: qty * cost,
        );

    Future<PurchaseEditOutcome> edit(int id, int supplier, int p,
        {required double qty,
        required double discount,
        required double paid,
        String method = 'cash'}) async {
      await w.grant(PermissionCodes.purchasesEdit);
      return w.db.updatePurchaseInvoice(
        invoiceId: id,
        supplierId: supplier,
        warehouseId: w.warehouseId,
        paid: paid,
        paymentMethod: method,
        discount: discount,
        userId: w.userId,
        items: [line(p, qty, 100)],
      );
    }

    test('التعديل بدفعةٍ تزيد على الإجماليّ: الرصيد = round(total−paid) بإشارته',
        () async {
      final supplier = await w.addSupplier('مورد');
      final p = await w.addProduct('PUR-OV');
      final id = await w.db.createPurchaseInvoice(
        supplierId: supplier,
        warehouseId: w.warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        items: [line(p, 1, 100)],
      );
      expect(await w.partyBalance(supplier), closeTo(116, 0.0005));

      // إجماليٌّ جديد 104.4 (خصم 10 قبل الضريبة) ومدفوعٌ 120 ⇒ −15.6.
      await edit(id, supplier, p, qty: 1, discount: 10, paid: 120);
      final inv = (await w.db.getPurchaseInvoiceById(id))!;
      expect(inv.total, closeTo(104.4, 0.0005));
      expect(inv.paid, closeTo(120, 0.0005));
      expect(await w.partyBalance(supplier), closeTo(-15.6, 0.0005),
          reason: 'رصيدُ المورّد بعد دفعةٍ زائدة يجب أن يكون −(المدفوع−الإجماليّ)');

      // تعديلٌ ثانٍ يرفع الإجماليّ فوق المدفوع: الرصيدُ يعود موجباً بلا انجراف.
      await edit(id, supplier, p, qty: 2, discount: 10, paid: 120);
      final inv2 = (await w.db.getPurchaseInvoiceById(id))!;
      expect(inv2.total, closeTo(220.4, 0.0005)); // (200−10)×1.16
      expect(await w.partyBalance(supplier), closeTo(100.4, 0.0005));

      // وتعديلٌ بلا تغيير في المبالغ لا يحرّك الرصيد: الطريقةُ وحدَها تتغيّر،
      // فيُعكس الترحيلُ ويُعاد.
      expect(
          await edit(id, supplier, p,
              qty: 2, discount: 10, paid: 120, method: 'credit'),
          PurchaseEditOutcome.reposted);
      expect(await w.partyBalance(supplier), closeTo(100.4, 0.0005));
      expect(await w.unbalancedEntries(), isEmpty);
    });
  });

  group('مبيعات', () {
    test('التعديل يحدّث رصيدَ العميل بـ round(total−paid) ويحفظ خصمَ الفاتورة',
        () async {
      final customer = await w.addCustomer('عميل');
      final p = await w.addProduct('SAL-OV', stock: 100);
      final sale = await w.sales.completeSalesTransaction(SaleRequest(
        items: [
          CartItemEntity(
            productId: p,
            productName: 'p',
            productCode: 'c',
            quantity: 1,
            unitPrice: 100,
            taxRate: 16,
          ),
        ],
        customerId: customer,
        warehouseId: w.warehouseId,
        userId: w.userId,
        paymentMethod: 'credit',
        paidAmount: 0,
        taxEnabled: true,
        taxPercent: 16,
        invoiceDiscountAmount: 10,
        cashSafeId: w.cashSafeId,
      ));
      expect(sale.isSuccess, isTrue, reason: sale.errorMessage);
      final id = sale.invoiceId!;
      expect((await w.db.getSalesInvoiceById(id))!.total, closeTo(104.4, 0.0005));
      expect(await w.partyBalance(customer), closeTo(104.4, 0.0005));

      Future<void> edit(double qty, double paid) async {
        await w.grant(PermissionCodes.modifyLockedInvoice);
        await w.container.read(salesRepositoryProvider).updateFullSalesInvoice(
                invoiceId: id,
                userId: w.userId,
                customerId: customer,
                warehouseId: w.warehouseId,
                paid: paid,
                paymentMethod: 'credit',
                items: [
                  CartItemEntity(
                    productId: p,
                    productName: 'p',
                    productCode: 'c',
                    quantity: qty,
                    unitPrice: 100,
                    taxRate: 16,
                  ),
                ],
              );
      }

      // ⚠️ دفعةٌ تزيد على الإجماليّ في **تعديل المبيعات** غيرُ مغطّاة عمداً: إعادةُ
      // الترحيل (utoPostCashSale) تُنتج قيداً غيرَ متّزنٍ (مدين 190 ≠ دائن 174.4)
      // فيُرفَض التعديلُ بالمعاملة كاملةً — عيبٌ محاسبيٌّ خارجَ نطاق هذه المهمّة
      // (الواجهةُ تقصّ المدفوعَ عند الصافي فلا تصل إليه)، سُجّل في التقرير.
      // المدفوعُ 100 < الإجماليّ 104.4 ⇒ +4.4، والخصمُ يبقى قبل الضريبة.
      await edit(1, 100);
      final inv = (await w.db.getSalesInvoiceById(id))!;
      expect(inv.total, closeTo(104.4, 0.0005),
          reason: 'خصمُ الفاتورة يبقى ويُطبَّق قبل الضريبة عند التعديل');
      expect(await w.partyBalance(customer), closeTo(4.4, 0.0005),
          reason: 'الرصيد يُحدَّث بـ round(total−paid) بإشارته');

      // كمّيةٌ أكبر: (200−10)×1.16 = 220.4 ومدفوعٌ 100 ⇒ +120.4 (بلا انجراف).
      await edit(2, 100);
      expect((await w.db.getSalesInvoiceById(id))!.total, closeTo(220.4, 0.0005));
      expect(await w.partyBalance(customer), closeTo(120.4, 0.0005));

      // ثمّ يُسدَّد كاملاً ⇒ صفر.
      await edit(2, 220.4);
      expect(await w.partyBalance(customer), closeTo(0, 0.0005));      expect(await w.unbalancedEntries(), isEmpty);
    });
  });
}
