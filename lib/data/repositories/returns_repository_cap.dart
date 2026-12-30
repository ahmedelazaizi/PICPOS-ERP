part of 'returns_repository_impl.dart';

extension _ReturnsRepositoryCap on ReturnsRepositoryImpl {
  /// قفلٌ **واحدٌ** مع معالج الـAPI (`ReturnInvoiceLock`): الطلبان المتزامنان
  /// من المسارين على الفاتورة نفسها يتسلسلان.
  Future<T> _withInvoiceReturnLock<T>(
    int invoiceId,
    Future<T> Function() action,
  ) =>
      ReturnInvoiceLock.run(invoiceId, action);

  /// تقسيمُ مرتجعٍ بقيمة [totalReturn] على [invoice] — المصدرُ الوحيد.
  ///
  /// يستدعيه الحارسُ قبل المعاملة، والتنفيذُ داخلها (فالمتبقي يتغيّر بكلّ
  /// مرتجع)، وإيصالُ الطباعة حين لا صفوفَ مرحَّلةً يقرأ منها.
  Future<SalesReturnRefundSplit> _refundSplitFor(
    SalesInvoiceData invoice,
    double totalReturn, [
    ReturnRefundMode refundMode = ReturnRefundMode.immediate,
  ]) async =>
      SalesReturnRefundSplit.from(
        refundMode: refundMode,
        invoiceTotal: invoice.total,
        openRemaining: await _db.getInvoiceOpenRemaining(invoice.id,
            supplier: false, anyStatus: true),
        paymentMethod: invoice.paymentMethod,
        cashPaid: invoice.cashPaid,
        bankPaid: invoice.bankPaid,
        totalReturn: totalReturn,
        hasCustomer: invoice.customerId != null,
        // مرتجعُ بيعةٍ قُرِّبت: الفرقُ لم يدخل الدرجَ ولم يُفتح به دَينٌ.
        invoiceRoundingAdjustment: invoice.roundingAdjustment,
      );

  /// [_refundSplitFor] بعد خصم عجز نقاط الولاء.
  Future<({SalesReturnRefundSplit split, double deducted})> _refundDue(
    SalesInvoiceData invoice,
    double totalReturn,
    bool isFullReturn,
    ReturnRefundMode refundMode,
  ) async =>
      _db.loyaltyReturnRefund(invoice.id, totalReturn, isFullReturn,
          await _refundSplitFor(invoice, totalReturn, refundMode));

  /// حدُّ القيمة (كالخادم): السابقُ بالشكلين + هذا المرتجع ≤ قيمة الفاتورة.
  /// داخل القفل وقبل أيّ كتابة. مرتجعُ الاستبدال معفًى كما في الخادم
  /// (`enforceReturnPolicy` لا يطبّقه إلا على `context == 'return'`).
  Future<void> _assertReturnValueCap(
    int invoiceId,
    SalesInvoiceData fallback,
    double totalReturn,
    bool viaExchange,
  ) async {
    if (viaExchange) return;
    final original = await _db.getSalesInvoiceById(invoiceId) ?? fallback;
    await _db.assertReturnValueWithinInvoice(original, totalReturn);
  }

  /// ما أُرجع من أسطرٍ لا تكتب حركةَ مخزون، ليقرأه حدُّ الكمية والقيمة
  /// ([SalesReturnCapDao.returnedWithoutMovement]). `null` إن كتبت كلُّها.
  String? _unmovedLines(
    List<SalesInvoiceItem> items,
    Map<int, double> quantities,
    Map<int, ProductEntity> products,
    Set<int> componentsOnly,
  ) {
    final lines = {
      for (final i in items)
        if ((quantities[i.id] ?? 0) > 0 &&
            (!(products[i.productId]?.trackInventory ?? false) ||
                componentsOnly.contains(i.id)))
          _db.returnLineKey(i): quantities[i.id],
    };
    return lines.isEmpty ? null : jsonEncode({kReturnedLinesKey: lines});
  }

  Future<void> _lockReturnInvoiceRow(int invoiceId) async {
    final lockClause = _db.isPostgres ? ' FOR UPDATE' : '';
    await _db
        .customSelect(
          'SELECT id FROM sales_invoices WHERE id = ?$lockClause',
          variables: [Variable<int>(invoiceId)],
        )
        .getSingleOrNull();
  }

  Future<void> _assertReturnQuantityAvailable(
    int invoiceId,
    int productId,
    double soldBaseQuantity,
    double requestedBaseQuantity,
  ) async {
    final returnedBaseQuantity = await _db.getAlreadyReturnedQty(
      invoiceId,
      productId,
    );
    final availableBaseQuantity = soldBaseQuantity - returnedBaseQuantity;
    if (requestedBaseQuantity > availableBaseQuantity + kReturnQtyTolerance) {
      throw Exception(
        'كمية الإرجاع بوحدة الأساس '
        '(${requestedBaseQuantity.toStringAsFixed(AppConstants.decimalPlaces)}) '
        'تتجاوز المتاح للإرجاع بوحدة الأساس '
        '(${(availableBaseQuantity < 0 ? 0 : availableBaseQuantity).toStringAsFixed(AppConstants.decimalPlaces)}) '
        'للصنف رقم $productId',
      );
    }
  }

  Future<void> _validateReturnQuantities(
    int invoiceId,
    List<SalesInvoiceItem> items,
    Map<int, double> quantities,
  ) async {
    final soldByProduct = <int, double>{};
    final requestedByProduct = <int, double>{};
    for (final line in items) {
      final factor = line.quantityInBase > 0 ? line.quantityInBase : 1.0;
      final soldBaseQuantity = line.quantity * factor;
      soldByProduct.update(
        line.productId,
        (sum) => sum + soldBaseQuantity,
        ifAbsent: () => soldBaseQuantity,
      );
      final requestedSaleQuantity = quantities[line.id] ?? 0;
      if (requestedSaleQuantity > 0) {
        final requestedBaseQuantity = requestedSaleQuantity * factor;
        requestedByProduct.update(
          line.productId,
          (sum) => sum + requestedBaseQuantity,
          ifAbsent: () => requestedBaseQuantity,
        );
      }
    }
    for (final entry in requestedByProduct.entries) {
      await _assertReturnQuantityAvailable(
        invoiceId,
        entry.key,
        soldByProduct[entry.key] ?? 0,
        entry.value,
      );
    }
  }
}
