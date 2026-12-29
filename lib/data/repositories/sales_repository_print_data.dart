// Print-data assembly for SalesRepositoryImpl.getSalesPrintData, split out of
// sales_repository_impl.dart (file-size ratchet). Pure extraction: the
// @override entry point stays in the class and delegates here.
part of 'sales_repository_impl.dart';

extension _SalesPrintDataLoader on SalesRepositoryImpl {
  Future<SalesPrintData?> _loadSalesPrintData(int invoiceId) async {
    final invoice = await (db.select(
      db.salesInvoices,
    )..where((s) => s.id.equals(invoiceId))).getSingleOrNull();
    if (invoice == null) return null;

    // PIR P0-02: Integrity verification before printing — only on locked invoices
    if (invoice.isLocked && invoice.integrityHash != null) {
      try {
        final isValid = InvoiceIntegrityService.verifySalesInvoiceHash(
          storedHash: invoice.integrityHash!,
          invoiceNumber: invoice.invoiceNumber,
          invoiceDate: invoice.invoiceDate,
          total: invoice.total,
          subtotal: invoice.subtotal,
          discount: invoice.discount,
          tax: invoice.tax,
          paid: invoice.paid,
          customerId: invoice.customerId,
          userId: invoice.userId,
          paymentMethod: invoice.paymentMethod,
        );

        if (!isValid) {
          debugPrint(
            '[INTEGRITY] WARNING: Sales invoice #${invoice.invoiceNumber} '
            '(id=$invoiceId) hash mismatch detected during print — possible tampering!',
          );
          // Log to field_audit_logs for auditor visibility
          await db.logFieldChange(
            entityType: 'sales_invoice',
            entityId: invoiceId,
            fieldName: 'INTEGRITY_VIOLATION',
            fieldKey: 'integrity_hash',
            oldValue: invoice.integrityHash,
            newValue: 'MISMATCH_DETECTED_ON_PRINT',
            changedBy: 0,
            changedByName: 'SYSTEM',
            changeReason:
                'Integrity hash mismatch detected during print — possible data tampering',
            transactionId:
                'integrity-print-${DateTime.now().millisecondsSinceEpoch}',
          );
        }
      } catch (e) {
        debugPrint(
          '[INTEGRITY] Verification error for invoice $invoiceId during print: $e',
        );
      }
    }

    final items = await db.getSalesInvoiceItems(invoiceId);
    final receiptSettings = await db.getReceiptSettings();

    String? customerName;
    String? customerPhone;
    String? customerAddress;
    String? customerTaxNumber;
    if (invoice.customerId != null) {
      final customer = await db.getPartyById(invoice.customerId!);
      customerName = customer?.name;
      customerPhone = customer?.phone;
      customerAddress = customer?.address;
      customerTaxNumber = partyTaxNumber(customer?.taxId, customer?.tin);
    }

    String? courierName;
    if (invoice.courierId != null) {
      final courier = await db.getUserByIdRaw(invoice.courierId!);
      courierName = courier?.displayName;
    }

    final cashier = await db.getUserByIdRaw(invoice.userId);
    final displayName = cashier?.displayName.trim();
    final cashierName = displayName != null && displayName.isNotEmpty
        ? displayName
        : cashier?.username;

    final products = {
      for (final id in {for (final i in items) i.productId})
        id: await db.getProductById(id),
    };
    String nameOf(SalesInvoiceItem i) =>
        products[i.productId]?.name ?? 'منتج #${i.productId}';
    final printableItems = <InvoiceItem>[];
    for (final line in invoiceLinesShown(
        [for (final i in items) savedInvoiceLine(i, nameOf(i))])) {
      final item = items[line.index];
      final product = products[item.productId];
      // الكودُ والباركودُ من المنتج، والوحدةُ والخصمُ والضريبةُ من **السطر**
      // لا من المنتج: الوحدةُ تُختار عند البيع (`unitName`)، والخصمُ والضريبةُ
      // خاصّان بهذا السطر. وبدونها كان عمودُ «الخصم» — وهو مُشعَلٌ
      // افتراضيّاً — يطبع `0.00` على كلِّ فاتورة.
      printableItems.add(
        InvoiceItem(
          name: nameOf(item),
          quantity: item.quantity,
          price: line.unitPrice,
          total: line.total,
          note: line.note,
          parts: line.parts,
          code: product?.code,
          barcode: product?.barcode,
          unit: item.unitName,
          discount: line.discount,
          tax: line.tax,
        ),
      );
    }

    // ISS-FIN-05: adhoc customer data now stored in dedicated columns.
    // Fallback: legacy rows may still have data embedded in notes — parse if new columns are empty.
    String? adhocName = invoice.adhocCustomerName;
    String? adhocPhone = invoice.adhocCustomerPhone;
    String? cleanNotes = invoice.notes;
    if ((adhocName == null || adhocName.isEmpty) &&
        invoice.notes != null &&
        invoice.notes!.isNotEmpty) {
      final parts = invoice.notes!.split(' | ');
      final remainingParts = <String>[];
      for (final part in parts) {
        if (part.startsWith('العميل: ') && adhocName == null) {
          adhocName = part.substring(7).trim();
        } else if (part.startsWith('هاتف: ') && adhocPhone == null) {
          adhocPhone = part.substring(5).trim();
        } else if (part.trim().isNotEmpty) {
          remainingParts.add(part.trim());
        }
      }
      cleanNotes = remainingParts.isNotEmpty
          ? remainingParts.join(' | ')
          : null;
    }

    // J3 — «عميل نقدي» باسمٍ لمرّةٍ واحدة: الاسمُ (والهاتف) المخزَّن على
    // الفاتورة يُطبَع **بدل** اسم الطرف النظاميّ.
    if (adhocName != null &&
        adhocName.trim().isNotEmpty &&
        (invoice.customerId == null ||
            await db.isCashCustomer(invoice.customerId))) {
      customerName = adhocName.trim();
      customerPhone = (adhocPhone != null && adhocPhone.trim().isNotEmpty)
          ? adhocPhone.trim()
          : null;
      customerAddress = null;
      customerTaxNumber = null;
    }

    // قرارُ المحاسب ن-6: بلا عميلٍ مسجَّل ولا اسمٍ لمرّةٍ واحدة ⇒ الاسمُ
    // الافتراضيّ «عميل نقدي» (فواتيرُ الرجوع الاحتياطيّ بلا عميل كذلك).
    if (invoice.customerId == null &&
        (customerName == null || customerName.trim().isEmpty)) {
      customerName = kCashCustomerDefaultName;
    }

    final branchId = invoice.branchId;
    final branchName = branchId == null
        ? null
        : (await db.getBranchById(branchId))?.name;

    // المرتجعُ يحمل رابطَ فاتورته الأصليّة في `notes` (`return_original_link`).
    String? originalInvoiceNumber;
    if (invoice.saleType == 'return') {
      final originalId = returnOriginalIdFromNote(invoice.notes);
      if (originalId != null) {
        originalInvoiceNumber = (await db.getSalesInvoiceById(
          originalId,
        ))?.invoiceNumber;
      }
    }

    return SalesPrintData(
      invoiceNumber: invoice.invoiceNumber,
      date: invoice.invoiceDate,
      customerName: customerName,
      customerPhone: customerPhone,
      customerAddress: customerAddress,
      items: printableItems,
      subtotal: invoice.subtotal,
      discount: invoice.discount,
      tax: invoice.tax,
      deliveryFee: invoice.deliveryFee,
      total: invoice.total,
      paid: invoice.paid,
      cashPaid: invoice.cashPaid,
      bankPaid: invoice.bankPaid,
      clickPaid: invoice.clickPaid,
      paymentMethod: invoice.paymentMethod,
      cashierName: cashierName,
      orderNumber: invoice.orderNumber,
      courierName: courierName,
      isDelivery:
          invoice.deliveryStatus != null ||
          const [
            'delivery',
            'talabat',
            'careem',
            'ashyae',
          ].contains(invoice.saleType),
      salesTypeText: switch (invoice.saleType) {
        'return' => 'مرتجع',
        'delivery' => 'توصيل',
        'talabat' => 'طلبات',
        'careem' => 'كريم',
        'ashyae' => 'أشيائي',
        'internal' => 'محلي',
        'takeaway' => 'سفري',
        'dine_in' => 'صالة',
        _ => 'مبيعات',
      },
      saleType: invoice.saleType,
      receiptSettings: receiptSettings,
      notes: cleanNotes,
      adhocCustomerName: adhocName,
      adhocCustomerPhone: adhocPhone,
      platformOrderNumber: invoice.platformOrderNumber,
      customerTaxNumber: customerTaxNumber,
      originalInvoiceNumber: originalInvoiceNumber,
      branchName: branchName,
      salesEmployeeName: await db.salesEmployeeNameOf(invoiceId),
      taxBreakdown: buildTaxBreakdown([
        for (final item in items)
          (
            ratePercent: item.taxRate,
            taxAmount: item.taxAmount,
            lineTotal: item.total,
          ),
      ]),
    );
  }
}
