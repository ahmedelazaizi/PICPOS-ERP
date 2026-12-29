part of 'api_sales_handler.dart';

/// قراءةُ أسطر البيع والمرتجع والاستبدال، وما يُرفض منها قبل الحرّاس.
extension _ApiSalesRefusals on ApiSalesHandler {
  /// أسطرُ الحمولة وقد حُلَّ صنفُ كلٍّ منها على هذا الرئيسي.
  Future<List<SentSaleLine>> _resolveSaleLines(
      Object? rawItems, String label) async {
    final lines = <SentSaleLine>[];
    for (final item in rawItems as List? ?? const []) {
      final m = (item as Map).cast<String, dynamic>();
      final productId = await resolveProductId(
        clientProductId: parseIntNullable(m['productId']),
        productGlobalId: m['productGlobalId'] as String?,
        fallbackCode: m['productCode'] as String?,
        fallbackName: m['productName'] as String?,
      );
      if (productId == null) {
        throw Exception(
          'Validation Error: $label item missing productId/productGlobalId',
        );
      }
      lines.add((productId: productId, data: m));
    }
    return lines;
  }

  Future<List<SalesInvoiceItemsCompanion>> _parseSale(Request request,
          Map<String, dynamic> data, List<SentSaleLine> lines) async =>
      data['saleType'] == 'return'
          ? parseReturnLines(lines)
          : await parseSaleLines(db, lines,
              invoiceGid: data['globalId'] as String?,
              at: saleInstantOf(request, data));

  /// رفضُ بيعٍ فيه قيمةٌ غير صالحة (422) أو على فرعٍ ليس للجهاز ولا لمستخدمه
  /// (403)، قبل أيّ حارسٍ أو أثر.
  Future<Response?> _refusedSale(
      Request request, Map<String, dynamic> data) async {
    final bad = [
      ...invalidSaleHeader(data, isReturn: data['saleType'] == 'return'),
      ...invalidSaleLines(data['items'] as List? ?? const []),
    ];
    if (bad.isNotEmpty) return invalidSaleValueResponse(bad);
    return documentBranchDenial(request, db,
        branchId: parseIntNullable(data['branchId']),
        warehouseId: parseIntNullable(data['warehouseId']));
  }

  Response? _refusedReturn(Map<String, dynamic> data) {
    final lines = data['items'] as List? ?? const [];
    final bad = [
      ...invalidSaleHeader(data, isReturn: true),
      ...invalidSaleLines(lines, isReturn: true),
    ];
    if (bad.isNotEmpty) return invalidSaleValueResponse(bad);
    final badLine = invalidSaleLineV203(data['globalId'] as String?,
        [for (final l in lines) (l as Map).cast<String, dynamic>()]);
    return badLine == null ? null : invalidSaleValueResponse([badLine]);
  }

  /// شقّا الاستبدال معاً. وشقُّ البيع بيعٌ دائماً: مرتجعٌ مكانه يصرف نقداً لم
  /// يفحصه حارسُ المرتجع.
  Future<Response?> _refusedExchange(Request request, List<dynamic> legs,
      Map<String, dynamic> sale) async {
    if (sale['saleType'] == 'return') {
      return invalidSaleValueResponse(const ['sale.saleType']);
    }
    for (final raw in legs) {
      final invalid = _refusedReturn((raw as Map).cast<String, dynamic>());
      if (invalid != null) return invalid;
    }
    return _refusedSale(request, sale);
  }

  /// ما يُرفض من المرتجع بعد معرفة أصله: فرعُه (فرعُ الأصل ومخزنُه مقبولان)،
  /// وسطرُ بيعٍ من فاتورةٍ أخرى، وإجماليٌّ أو مدفوعٌ فوق بنوده.
  Future<Response?> _refusedReturnAmounts(
    Request request,
    Map<String, dynamic> data,
    List<SalesInvoiceItemsCompanion> items,
    SalesInvoiceData? original,
  ) async {
    final branchId = parseIntNullable(data['branchId']);
    final warehouseId = parseIntNullable(data['warehouseId']);
    final denied = await documentBranchDenial(request, db,
        branchId: branchId == original?.branchId ? null : branchId,
        warehouseId: warehouseId == original?.warehouseId ? null : warehouseId);
    if (denied != null) return denied;
    final named = {
      for (final i in items)
        if (i.originalLineGlobalId.present) ?i.originalLineGlobalId.value,
    };
    if (named.isNotEmpty) {
      final sold = await (db.select(db.salesInvoiceItems)
            ..where((i) => i.globalId.isIn(named)))
          .get();
      if (sold.any((i) => i.invoiceId != original?.id)) {
        return invalidSaleValueResponse(const ['items.originalLineGlobalId']);
      }
    }
    final above =
        await returnAmountsAboveItems(db, data, items, original: original);
    return above.isEmpty ? null : totalsMismatchResponse(above);
  }
}
