part of '../purchase_returns_screen.dart';

extension _ReturnLogicSectionsX on _PurchaseReturnLogicMixin {
  /// طباعة فاتورة مرتجع المشتريات A4
  Future<void> _printReturnInvoice({
    required PurchaseInvoiceData invoice,
    required List<PurchaseInvoiceItemWithProduct> invoiceItems,
    required Map<int, double> returnQuantities,
    required double returnTotal,
  }) async {
    try {
      // ISS-06: Route party lookup through partiesRepositoryProvider
      final partiesRepo = ref.read(partiesRepositoryProvider);
      final supplier = await partiesRepo.getPartyById(invoice.supplierId);
      final supplierName = supplier?.name ?? tr('مورد غير محدد');

      // Get company name from settings
      final settingsRepo = ref.read(settingsRepositoryProvider);
      final companyName = await settingsRepo.getSetting('company_name');

      // Build return items list (only items with returnQty > 0)
      final printItems = invoiceItems
          .where((i) => (returnQuantities[i.item.id] ?? 0) > 0)
          .map((i) {
            final qty  = returnQuantities[i.item.id]!;
            final cost = i.item.unitCost;
            // الخصمُ والضريبةُ مقسَّطان بنسبة المرتجَع — نظيرُ ما في
            // `returns_repository_impl` و`getPurchaseReturnItemDetails`.
            // ونقلُهما كاملَين في مرتجعٍ جزئيٍّ يطبع رقماً أكبرَ من المرتجَع.
            final ratio =
                i.item.quantity > 0 ? qty / i.item.quantity : 0.0;
            return InvoiceItem(
              name: i.product.name,
              quantity: qty,
              price: cost,
              total: qty * cost,
              note: i.item.unitName,
              barcode: i.product.barcode,
              code: i.product.code,
              unit: i.item.unitName,
              discount: i.item.discount * ratio,
              tax: i.item.taxAmount * ratio,
            );
          })
          .toList();

      await InvoiceGenerator.printPurchaseInvoice(
        invoiceNumber: 'PRET-${invoice.invoiceNumber}',
        date: DateTime.now(),
        supplierName: supplierName,
        items: printItems,
        total: returnTotal,
        paid: returnTotal, // Return = fully settled
        companyName: companyName,
        // ISS-06: Raw DB access retained — printing utilities require the
        // database instance to resolve printer settings and receipt templates.
        db: ref.read(databaseProvider),
        isReturn: true,
      );

      if (mounted) {
        AppToast.show(
          context,
          tr('تم طباعة فاتورة مرتجع {p0}', {'p0': invoice.invoiceNumber}),
          type: ToastType.success,
        );
      }
    } catch (e, stack) {
      if (mounted) {
        AppErrorHandler.handle(context, e, stack);
      }
    }
  }
}
