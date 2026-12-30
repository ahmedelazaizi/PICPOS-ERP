part of '../api_handler.dart';

extension ApiHandlerM1PosReturns on ApiHandler {
  Future<Set<int>> _m1ReturnWarehouseAccess(int userId) async => {
    for (final row in await (_db.select(_db.userWarehouseAccess)..where((a) =>
      a.userId.equals(userId))).get()) row.warehouseId,
  };

  Future<Response> _m1PosReturnInvoices(Request request) async {
    final scope = await _m1PosScope(request, write: false);
    if (scope == null) return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    final denied = await ApiUserCtx.requirePermission(request, _db, PermissionCodes.salesView);
    if (denied != null) return denied;
    final (userId, branchId, _) = scope;
    final warehouseAccess = await _m1ReturnWarehouseAccess(userId);
    final invoices = await (_db.select(_db.salesInvoices)..where((s) =>
      s.branchId.equals(branchId) & s.isDeleted.equals(false) &
      (warehouseAccess.isEmpty ? const Constant(true) : s.warehouseId.isIn(warehouseAccess)) &
      s.saleType.equals('return').not() & s.status.isNotIn(['cancelled', 'voided']))
      ..orderBy([(s) => OrderingTerm.desc(s.id)])).get();
    final customers = {for (final p in await _db.select(_db.parties).get()) p.id: p.name};
    final sales = <Map<String, dynamic>>[];
    for (final invoice in invoices) {
      final lines = await (_db.select(_db.salesInvoiceItems)..where((i) =>
        i.invoiceId.equals(invoice.id) & i.deletedAt.isNull())).get();
      sales.add({
        'id': invoice.id, 'invoiceNumber': invoice.invoiceNumber,
        'invoiceDate': invoice.invoiceDate.toIso8601String(),
        'customerName': customers[invoice.customerId], 'customerId': invoice.customerId,
        'items': [for (final line in lines) {
          'id': line.id, 'productId': line.productId,
          'name': (await _db.getProductById(line.productId))?.name,
          'quantity': line.quantity, 'unitPrice': line.unitPrice, 'total': line.total,
        }],
      });
    }
    return _json({'sales': sales});
  }

  Future<Response> _m1PosReturn(Request request) async {
    final scope = await _m1PosScope(request, write: false);
    if (scope == null) return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    try {
      final decoded = jsonDecode(await request.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return _json({'error': 'invalid_return'}, statusCode: 422);
      }
      final body = decoded;
      final (userId, branchId, _) = scope;
      final invoiceId = int.tryParse('${body['originalInvoiceId']}');
      final original = invoiceId == null ? null : await _db.getSalesInvoiceById(invoiceId);
      final warehouseAccess = await _m1ReturnWarehouseAccess(userId);
      if (original == null || original.branchId != branchId || original.saleType == 'return' ||
          (warehouseAccess.isNotEmpty && !warehouseAccess.contains(original.warehouseId)) ||
          original.isDeleted || const {'cancelled', 'voided'}.contains(original.status)) {
        return _json({'error': 'invoice_not_found'}, statusCode: 404);
      }
      if ('${body['globalId'] ?? ''}'.trim().isEmpty) {
        return _json({'error': 'return_identity_required'}, statusCode: 422);
      }
      final reason = '${body['reason'] ?? ''}'.trim();
      final method = '${body['paymentMethod'] ?? ''}';
      if (reason.isEmpty || !const {'cash', 'credit'}.contains(method) ||
          (method == 'credit' && (original.customerId == null ||
            await _db.isCashLinkWalkInParty(original.customerId)))) {
        return _json({'error': 'return_reason_method_required'}, statusCode: 422);
      }
      final originalLines = await (_db.select(_db.salesInvoiceItems)..where((i) =>
        i.invoiceId.equals(original.id) & i.deletedAt.isNull())).get();
      final selected = body['items'];
      if (selected is! List || selected.isEmpty) {
        return _json({'error': 'return_lines_required'}, statusCode: 422);
      }
      final canonical = <Map<String, dynamic>>[];
      final seen = <int>{};
      var subtotal = 0.0, tax = 0.0;
      final lineReturnTax = await returnLineTaxProrator(_db, original.id, originalLines);
      final returnQuantities = <int, double>{};
      for (final raw in selected) {
        if (raw is! Map) return _json({'error': 'invalid_return_line'}, statusCode: 422);
        final lineId = int.tryParse('${raw['id']}');
        final matches = originalLines.where((line) => line.id == lineId);
        final quantity = double.tryParse('${raw['quantity']}');
        if (matches.isEmpty || quantity == null || !quantity.isFinite || quantity <= 0 ||
            quantity > matches.first.quantity || !seen.add(lineId!)) {
          return _json({'error': 'invalid_return_quantity'}, statusCode: 422);
        }
        final line = matches.first;
        final ratio = quantity / line.quantity;
        subtotal += line.unitPrice * quantity;
        final lineTax = lineReturnTax(line, quantity);
        tax += lineTax;
        returnQuantities[line.id] = quantity;
        canonical.add({
          'productId': line.productId, 'quantity': quantity, 'unitPrice': line.unitPrice,
          'discount': line.discount * ratio, 'taxRate': line.taxRate,
          'taxAmount': lineTax, 'total': line.total * ratio,
          'quantityInBase': line.quantityInBase,
          'originalLineGlobalId': ?line.globalId,
          'config': ?line.configJson,
        });
      }
      // DEFECT-118: نفسُ صيغةِ سطح المكتب (توزيع خصم/إجمالي رأس الفاتورة
      // + حصة التوصيل + التقريب) — لا نسخةَ ثانية.
      final total = calculateReturnRefundTotal(
        lines: [for (final l in originalLines)
          (id: l.id, quantity: l.quantity, lineTotal: l.total)],
        invoiceTotal: original.total,
        invoiceDeliveryFee: original.deliveryFee,
        returnQuantities: returnQuantities,
        decimalPlaces: AppConstants.decimalPlaces,
      );
      return _sales.postSalesReturn(request.change(body: jsonEncode({
        'globalId': body['globalId'], 'originalInvoiceId': original.id,
        'originalInvoiceGlobalId': original.globalId, 'userId': userId,
        'branchId': branchId, 'warehouseId': original.warehouseId,
        'customerId': original.customerId,
        'currencyId': original.currencyId, 'exchangeRate': original.exchangeRate,
        'subtotal': subtotal, 'tax': tax,
        'discount': subtotal + tax - total, 'total': total,
        'paid': method == 'cash' ? total : 0, 'paymentMethod': method,
        // الرئيسي يحسب المصروف؛ «آجل» من الهاتف لا يُصرف.
        'refundMode': method == 'cash' ? 'immediate' : 'deferred',
        'reason': reason, 'items': canonical,
        'isFullReturn': canonical.length == originalLines.length &&
          selected.cast<Map>().every((raw) => originalLines.any((line) =>
            line.id == raw['id'] && line.quantity == double.tryParse('${raw['quantity']}'))),
      })));
    } on FormatException {
      return _json({'error': 'invalid_return'}, statusCode: 422);
    }
  }

  Future<Response> _m1PosInvoiceLookup(Request request) async {
    final scope = await _m1PosScope(request, write: false);
    if (scope == null)
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    final (userId, branchId, _) = scope;
    final globalId = request.requestedUri.queryParameters['globalId'];
    final invoiceId = int.tryParse(
      request.requestedUri.queryParameters['id'] ?? '',
    );
    final invoice = globalId != null
        ? await (_db.select(_db.salesInvoices)..where(
                (i) =>
                    i.globalId.equals(globalId) &
                    i.userId.equals(userId) &
                    i.branchId.equals(branchId),
              ))
              .getSingleOrNull()
        : invoiceId == null
        ? null
        : await (_db.select(_db.salesInvoices)..where(
                (i) =>
                    i.id.equals(invoiceId) &
                    i.userId.equals(userId) &
                    i.branchId.equals(branchId),
              ))
              .getSingleOrNull();
    if (invoice == null)
      return _json({'error': 'invoice_not_found'}, statusCode: 404);
    final lines = await (_db.select(
      _db.salesInvoiceItems,
    )..where((i) => i.invoiceId.equals(invoice.id))).get();
    final tag = CashTenderTag.parse(invoice.notes);
    return _json({
      'invoiceNumber': invoice.invoiceNumber,
      'date': invoice.invoiceDate.toIso8601String(),
      'subtotal': invoice.subtotal,
      'discount': invoice.discount,
      'tax': invoice.tax,
      'total': invoice.total,
      'paid': invoice.paid,
      'remaining': await _db.getInvoiceOpenRemaining(
        invoice.id,
        supplier: false,
      ),
      ...?(tag == null
          ? null
          : {'tendered': tag.tendered, 'change': tag.change}),
      'items': lines
          .map(
            (i) => {
              'productId': i.productId,
              'quantity': i.quantity,
              'unitPrice': i.unitPrice,
              'total': i.total,
            },
          )
          .toList(),
    });
  }
}
