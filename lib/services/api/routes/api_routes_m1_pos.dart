// Mobile POS sale contract. All writes delegate to the established sale handler.
part of '../api_handler.dart';

extension ApiHandlerM1PosRoutes on ApiHandler {
  void _registerM1PosRoutes(Router router) {
    router.get('/api/m1/pos/bootstrap', _m1PosBootstrap);
    router.post('/api/m1/pos/sales', _m1PosSale);
    router.get('/api/m1/pos/returns/invoices', _m1PosReturnInvoices);
    router.post('/api/m1/pos/returns', _m1PosReturn);
    router.get('/api/m1/pos/invoices/lookup', _m1PosInvoiceLookup);
    _registerM1PosHoldRoutes(router);
    router.get('/api/m1/pos/shifts/current', _m1PosShiftCurrent);
    router.get('/api/m1/pos/shifts/lookup', _m1PosShiftLookup);
    router.post('/api/m1/pos/shifts/open', _m1PosShiftOpen);
    router.post('/api/m1/pos/shifts/close', _m1PosShiftClose);
  }

  Future<(int, int, int)?> _m1PosScope(
    Request request, {
    required bool write,
  }) async {
    if (request.context['lanDeviceKind'] != LanDeviceRoutePolicy.posKind)
      return null;
    final userId = ApiUserCtx.userIdOf(request);
    if (userId == null) return null;
    final pos = await ApiUserCtx.requirePermission(
      request,
      _db,
      PermissionCodes.posAccess,
    );
    if (pos != null) return null;
    if (write &&
        await ApiUserCtx.requirePermission(
              request,
              _db,
              PermissionCodes.salesCreate,
            ) !=
            null)
      return null;
    final deviceBranch = request.context['lanDeviceBranchId'] as int?;
    final accessRows = await (_db.select(
      _db.userBranchAccess,
    )..where((a) => a.userId.equals(userId))).get();
    final allowedBranches = accessRows.map((a) => a.branchId).toList();
    final homeBranch = await _db.getUserBranchId(userId);
    final branchId = deviceBranch ?? homeBranch;
    if (branchId == null ||
        (allowedBranches.isNotEmpty && !allowedBranches.contains(branchId))) {
      return null;
    }
    final whIds = await _m1PosPermittedWarehouseIds(userId, branchId);
    if (whIds.isEmpty) return null;
    return (userId, branchId, whIds.first);
  }

  /// Warehouses of [branchId] the user may sell from, ascending by id so the
  /// default (first) is deterministic. No access rows = every branch warehouse.
  Future<List<int>> _m1PosPermittedWarehouseIds(
    int userId,
    int branchId,
  ) async {
    final warehouses =
        await (_db.select(_db.warehouses)
              ..where((w) => w.branchId.equals(branchId))
              ..orderBy([(w) => OrderingTerm.asc(w.id)]))
            .get();
    final permitted = await (_db.select(
      _db.userWarehouseAccess,
    )..where((a) => a.userId.equals(userId))).get();
    return warehouses
        .where(
          (w) =>
              permitted.isEmpty || permitted.any((a) => a.warehouseId == w.id),
        )
        .map((w) => w.id)
        .toList();
  }

  Future<Response> _m1PosBootstrap(Request request) async {
    final scope = await _m1PosScope(request, write: false);
    if (scope == null)
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    final (userId, branchId, defaultWarehouseId) = scope;
    final page =
        int.tryParse(request.requestedUri.queryParameters['page'] ?? '0') ?? 0;
    final size =
        (int.tryParse(
                  request.requestedUri.queryParameters['pageSize'] ?? '100',
                ) ??
                100)
            .clamp(1, 250);
    final warehouses = await (_db.select(
      _db.warehouses,
    )..where((w) => w.branchId.equals(branchId))).get();
    final whIds = warehouses.map((w) => w.id).toList();
    // Stable order (id) so consecutive pages never skip or repeat a product;
    // one extra row tells us whether another page exists.
    final fetched =
        await (_db.select(_db.products)
              ..where(
                (p) =>
                    p.isActive.equals(true) &
                    (p.warehouseId.isNull() | p.warehouseId.isIn(whIds)),
              )
              ..orderBy([(p) => OrderingTerm.asc(p.id)])
              ..limit(size + 1, offset: page * size))
            .get();
    final hasMore = fetched.length > size;
    final products = hasMore ? fetched.sublist(0, size) : fetched;
    final unitIds = products.map((p) => p.unitId).whereType<int>().toSet();
    final units = await (_db.select(
      _db.units,
    )..where((u) => u.id.isIn(unitIds))).get();
    final productIds = products.map((p) => p.id).toSet();
    final productUnits = await (_db.select(
      _db.productUnits,
    )..where((u) => u.productId.isIn(productIds))).get();
    final barcodes = await (_db.select(
      _db.productBarcodes,
    )..where((b) => b.productId.isIn(productIds))).get();
    final branch = await (_db.select(
      _db.branches,
    )..where((b) => b.id.equals(branchId))).getSingleOrNull();
    final exemptProductIds = await _db.getTaxExemptProductIds(
      products.map((p) => p.id),
    );
    // The rate the phone states per line is the ONE effective rate (the guard
    // accepts nothing else), so the catalog carries it instead of the raw one.
    final effectiveRates = await m1PosCatalogTaxRates(
      _db,
      products,
      exemptProductIds,
    );
    final user = await (_db.select(
      _db.users,
    )..where((u) => u.id.equals(userId))).getSingleOrNull();
    final safes =
        await (_db.select(_db.safes)..where(
              (s) => s.branchId.equals(branchId) & s.isActive.equals(true),
            ))
            .get();
    final discountCapRaw = await _db.getSettingValue('pos_manual_discount_cap');
    final discountCap = double.tryParse(discountCapRaw ?? '') ?? 0;
    final pricesIncludeTax =
        await _db.getSettingValue('prices_include_tax') == 'true';
    final canEditPrice = await _db.userHasPermission(
      userId,
      PermissionCodes.posPriceEdit,
      branchId: branchId,
    );
    final canDiscount = await _db.userHasPermission(
      userId,
      PermissionCodes.posDiscount,
      branchId: branchId,
    );
    final canManageHolds = await _db.userHasPermission(
      userId,
      PermissionCodes.posManageHeldOrders,
      branchId: branchId,
    );
    final permissions = await _db.getUserPermissionCodes(userId, branchId: branchId);
    // ن-11: «عميل نقدي» تلقائيٌّ على المضيف؛ الهاتفُ يختار المسجَّلين فقط.
    final cashId = await _db.systemPartyId(kSystemRoleCashCustomer);
    final customers = await (_db.select(_db.parties)..where((p) =>
      p.isCustomer.equals(true) & p.isActive.equals(true) & p.deletedAt.isNull() &
      p.id.equals(cashId ?? 0).not())).get();
    final deviceId = request.context['lanDeviceId'] as String?;
    int? terminalId;
    if (deviceId != null) {
      final registration = await _terminals.register(request.change(body: jsonEncode({
        'deviceId': deviceId, 'name': 'Phone $deviceId', 'platform': 'mobile_pos',
      })));
      if (registration.statusCode != 200) return registration;
      final registered = jsonDecode(await registration.readAsString()) as Map;
      terminalId = (registered['id'] as num).toInt();
      if (registered['branchId'] != branchId) {
        await (_db.update(_db.posTerminals)..where((t) => t.id.equals(terminalId!)))
          .write(PosTerminalsCompanion(branchId: Value(branchId)));
      }
    }
    return _json({
      'branch': {'id': branchId, 'name': branch?.name, 'code': branch?.code},
      'warehouse': {'id': defaultWarehouseId},
      'user': {'id': userId, 'name': user?.displayName},
      'paymentMethods': ['cash', 'card', 'click', 'transfer', 'mixed', 'credit'],
      'pricesIncludeTax': pricesIncludeTax,
      'safes': safes
          .map((s) => {'id': s.id, 'name': s.name, 'safeType': s.safeType})
          .toList(),
      'policy': {
        'serverEnforced': true,
        'terminalId': terminalId,
        'permissions': permissions,
        'customers': customers.where((p) => p.isGlobal ||
          (p.branchIds ?? '').split(',').contains('$branchId')).map((p) => {
            'id': p.id, 'name': p.name, 'code': p.code,
          }).toList(),
        'decimals': AppConstants.decimalPlaces,
        'pricesIncludeTax': pricesIncludeTax,
        'discountCapPercent': discountCap,
        'userMaxDiscount': user?.maxDiscountPercent,
        'userDiscountLimitIsPercent': user?.discountLimitIsPercent ?? true,
        'canEditPrice': canEditPrice,
        'canDiscount': canDiscount,
        'canManageHolds': canManageHolds,
      },
      'catalog': products
          .map(
            (p) => {
              'id': p.id,
              'globalId': p.globalId,
              'code': p.code,
              'name': p.name,
              'barcode': p.barcode,
              'unitId': p.unitId,
              'salePrice': p.salePrice,
              'taxRate': effectiveRates[p.id] ?? 0.0,
              'taxCategory': p.itemTaxType,
              'taxSubtype': p.itemTaxSubtype,
              'taxExempt': exemptProductIds.contains(p.id),
              'units': units
                  .where((u) => u.id == p.unitId)
                  .map((u) => {'id': u.id, 'name': u.name})
                  .toList(),
              'productUnits': productUnits
                  .where((u) => u.productId == p.id)
                  .map(
                    (u) => {
                      'id': u.id,
                      'name': u.unitName,
                      'barcode': u.barcode,
                      'quantityInBase': u.quantityInBase,
                      'salePrice': u.salePrice,
                    },
                  )
                  .toList(),
              'barcodes': barcodes
                  .where((b) => b.productId == p.id)
                  .map((b) => b.barcode)
                  .toList(),
            },
          )
          .toList(),
      'page': page,
      'pageSize': size,
      'hasMore': hasMore,
    });
  }

  Future<Response> _m1PosPreview(
    Request request,
    Map<String, dynamic> sale, {
    bool discountIncludesLines = false,
  }) async {
    final rawItems = sale['items'];
    if (rawItems is! List || rawItems.isEmpty) {
      return _json({
        'error': 'validation_failed',
        'field': 'items',
      }, statusCode: 422);
    }
    final productIds = <int>{};
    for (final raw in rawItems) {
      if (raw is Map) {
        final item = raw.cast<String, dynamic>();
        final productId = int.tryParse('${item['productId'] ?? ''}') ?? 0;
        if (productId > 0) productIds.add(productId);
      }
    }
    final exemptProductIds = await _db.getTaxExemptProductIds(productIds);
    final items = <CartItemEntity>[];
    final rawItemMaps = <Map<String, dynamic>>[];
    final guardItems = <SalesInvoiceItemsCompanion>[];
    for (final raw in rawItems) {
      if (raw is! Map)
        return _json({
          'error': 'validation_failed',
          'field': 'items',
        }, statusCode: 422);
      final m = raw.cast<String, dynamic>();
      rawItemMaps.add(m);
      final pid = int.tryParse('${m['productId'] ?? ''}') ?? 0;
      final qty = double.tryParse('${m['quantity'] ?? ''}') ?? 0;
      final price = double.tryParse('${m['unitPrice'] ?? ''}') ?? 0;
      if (pid <= 0 || qty <= 0 || price < 0)
        return _json({
          'error': 'validation_failed',
          'field': 'items',
        }, statusCode: 422);
      final discount = double.tryParse('${m['discount'] ?? 0}') ?? 0;
      final taxRate = double.tryParse('${m['taxRate'] ?? 0}') ?? 0;
      final quantityInBase = await serverSaleUnitFactor(_db, pid, m);
      guardItems.add(
        SalesInvoiceItemsCompanion(
          productId: Value(pid),
          quantity: Value(qty),
          unitPrice: Value(price),
          total: Value(price * qty),
          discount: Value(discount),
          taxRate: Value(taxRate),
          quantityInBase: Value(quantityInBase),
        ),
      );
      items.add(
        CartItemEntity(
          productId: pid,
          productName: '${m['productName'] ?? ''}',
          productCode: '${m['productCode'] ?? ''}',
          quantity: qty,
          unitPrice: price,
          discountPercent: discount,
          taxRate: taxRate,
          quantityInBase: quantityInBase,
          taxExempt: exemptProductIds.contains(pid),
        ),
      );
    }
    final lineDiscounts = items.fold<double>(
      0,
      (sum, item) => sum + item.discountAmount,
    );
    final suppliedDiscount = double.tryParse('${sale['discount'] ?? 0}') ?? 0;
    // Preview input is invoice-only; create replays the combined header discount.
    final invoiceDiscount = discountIncludesLines
        ? (suppliedDiscount - lineDiscounts).clamp(0.0, double.infinity).toDouble()
        : suppliedDiscount;
    final policyDenied = await enforceSalePriceDiscountPolicy(
      request,
      _db,
      {...sale, 'discount': invoiceDiscount + lineDiscounts},
      guardItems,
    );
    if (policyDenied != null) return policyDenied;
    final pricesIncludeTax =
        await _db.getSettingValue('prices_include_tax') == 'true';
    final totals = CalculateInvoiceTotalsUseCase().execute(
      items: items,
      invoiceDiscountAmount: invoiceDiscount,
      pricesIncludeTax: pricesIncludeTax,
    );
    final canonicalItems = List<Map<String, dynamic>>.generate(items.length, (
      i,
    ) {
      final item = items[i];
      final taxAmount = totals.lineTaxes[i];
      final lineNet = totals.lineNets[i];
      return {
        'productId': item.productId,
        'quantity': item.quantity,
        'unitPrice': item.unitPrice,
        'discount': item.discountPercent,
        'taxRate': item.taxRate,
        'taxAmount': taxAmount,
        'total': lineNet + taxAmount,
        'quantityInBase': item.quantityInBase,
        if (rawItemMaps[i]['costPrice'] != null)
          'costPrice': rawItemMaps[i]['costPrice'],
      };
    });
    final rounding = double.tryParse('${sale['roundingAdjustment'] ?? 0}') ?? 0;
    return _json({
      'items': canonicalItems,
      'pricesIncludeTax': pricesIncludeTax,
      'subtotal': pricesIncludeTax
          ? totals.subtotal - totals.taxAmount
          : totals.subtotal,
      'discount': totals.totalDiscount,
      'tax': totals.taxAmount,
      'total': totals.total + rounding,
      'rounding': rounding,
      'paid': double.tryParse('${sale['paid'] ?? 0}') ?? 0,
      'remaining':
          (totals.total +
                  rounding -
                  (double.tryParse('${sale['paid'] ?? 0}') ?? 0))
              .clamp(0, double.infinity),
    });
  }

  Future<Response> _m1PosSale(Request request) async {
    final scope = await _m1PosScope(request, write: true);
    if (scope == null)
      return _json({'error': 'pos_scope_denied'}, statusCode: 403);
    try {
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final (userId, branchId, warehouseId) = scope;
      final shiftGate = await _m1PosSaleShiftGate(
        request,
        body,
        actorUserId: userId,
        branchId: branchId,
      );
      if (shiftGate != null) return shiftGate;
      final branchSafes =
          await (_db.select(_db.safes)..where(
                (s) => s.branchId.equals(branchId) & s.isActive.equals(true),
              ))
              .get();
      final branchSafeIds = branchSafes.map((s) => s.id).toSet();
      for (final field in ['cashSafeId', 'bankSafeId', 'clickSafeId']) {
        final claimed = int.tryParse('${body[field] ?? ''}');
        if (claimed != null && !branchSafeIds.contains(claimed)) {
          return _json({
            'error': 'safe_scope_denied',
            'field': field,
          }, statusCode: 403);
        }
      }
      // The warehouse is the client's only honoured claim, and only when it is
      // inside the user's scope; otherwise the deterministic default applies.
      final requestedWh = int.tryParse('${body['warehouseId'] ?? ''}');
      final sellWarehouseId =
          requestedWh != null &&
              (await _m1PosPermittedWarehouseIds(userId, branchId))
                  .contains(requestedWh)
          ? requestedWh
          : warehouseId;
      // A device/session owns these identities; client claims are deliberately ignored.
      final safe = <String, dynamic>{
        ...body,
        'userId': userId,
        'branchId': branchId,
        'warehouseId': sellWarehouseId,
      };
      // ح-١: لا نصَّ من العميل يحمل وسمَ المستلَم/الباقي (يكتبه الخادمُ وحدَه).
      scrubClientTenderText(safe);
      if (safe['dryRun'] == true) return _m1PosPreview(request, safe);
      final deviceId = request.context['lanDeviceId'] as String?;
      if (safe['invoiceNumber'] != null && deviceId != null) {
        final terminal = await (_db.select(_db.posTerminals)..where((t) =>
          t.deviceId.equals(deviceId) & t.branchId.equals(branchId))).getSingleOrNull();
        if (terminal == null || safe['terminalId'] != terminal.id) {
          return _json({'error': 'terminal_not_registered'}, statusCode: 422);
        }
        safe['terminalId'] = terminal.id;
      }
      final method = '${safe['paymentMethod'] ?? 'cash'}';
      if (!const {'cash', 'card', 'bank', 'click', 'transfer', 'mixed', 'credit'}.contains(method)) {
        return _json({'error': 'invalid_payment_method'}, statusCode: 422);
      }
      final parts = (safe['paymentParts'] as List? ?? const []).whereType<Map>().toList();
      if (const {'card', 'bank', 'click', 'transfer', 'mixed'}.contains(method)) {
        if (parts.isEmpty || (method == 'mixed' && parts.length < 2)) {
          return _json({'error': 'payment_parts_required'}, statusCode: 422);
        }
        var sum = 0.0;
        final buckets = <String>{};
        for (final part in parts) {
          final partMethod = '${part['method']}';
          final bucket = partMethod == 'cash' ? 'cash' : partMethod == 'click' ? 'click' : 'bank';
          final amount = double.tryParse('${part['amount']}');
          final safeId = int.tryParse('${part['safeId']}');
          final receiving = branchSafes.where((s) => s.id == safeId);
          if ((method != 'mixed' && (parts.length != 1 || partMethod != method)) ||
              !const {'cash', 'card', 'bank', 'click', 'transfer'}.contains(partMethod) ||
              amount == null || !amount.isFinite || amount <= 0 || !buckets.add(bucket) ||
              receiving.isEmpty || !(bucket == 'cash' ? const {'cash'} : const {'bank', 'click'}).contains(receiving.first.safeType) ||
              safe['${bucket}SafeId'] != safeId ||
              double.tryParse('${safe['${bucket}Amount']}') != amount ||
              (const {'click', 'transfer'}.contains(partMethod) &&
                '${part['reference'] ?? ''}'.trim().isEmpty)) {
            return _json({'error': 'invalid_payment_part'}, statusCode: 422);
          }
          sum += amount;
        }
        if ((sum - (double.tryParse('${safe['total']}') ?? -1)).abs() > 0.005 ||
            (sum - (double.tryParse('${safe['paid']}') ?? -1)).abs() > 0.005 ||
            ['cash', 'bank', 'click'].any((bucket) => !buckets.contains(bucket) &&
              (double.tryParse('${safe['${bucket}Amount'] ?? 0}') ?? -1) != 0)) {
          return _json({'error': 'payment_sum_mismatch'}, statusCode: 422);
        }
        safe['notes'] = parts.map((p) => '${p['method']}: ${p['amount']} #${p['reference'] ?? ''}').join(' | ');
      }

      final rawItems = safe['items'];
      if (rawItems is! List || rawItems.isEmpty) {
        return _json({
          'error': 'validation_failed',
          'field': 'items',
        }, statusCode: 422);
      }
      for (final raw in rawItems) {
        if (raw is! Map) {
          return _json({
            'error': 'validation_failed',
            'field': 'items',
          }, statusCode: 422);
        }
        final item = raw.cast<String, dynamic>();
        final productId = int.tryParse('${item['productId'] ?? ''}') ?? 0;
        final quantity = double.tryParse('${item['quantity'] ?? ''}');
        final price = double.tryParse('${item['unitPrice'] ?? ''}');
        if (productId <= 0 ||
            quantity == null ||
            !quantity.isFinite ||
            quantity <= 0 ||
            price == null ||
            !price.isFinite ||
            price < 0) {
          return _json({
            'error': 'validation_failed',
            'field': 'items',
          }, statusCode: 422);
        }
        if (await _db.getProductById(productId) == null) {
          return _json({
            'error': 'validation_failed',
            'field': 'items',
            'code': 'unknown_product',
            'message':
                'أحد الأصناف غير معروف. حدّث قائمة الأصناف ثم أعد المحاولة.',
          }, statusCode: 422);
        }
      }
      double? finiteAmount(Object? value) {
        final amount = double.tryParse('$value');
        return amount != null && amount.isFinite ? amount : null;
      }

      final paid = finiteAmount(safe['paid'] ?? 0);
      final cashAmount = safe['cashAmount'] == null
          ? null
          : finiteAmount(safe['cashAmount']);
      if (paid == null ||
          paid < 0 ||
          (safe['cashAmount'] != null &&
              (cashAmount == null ||
                  cashAmount < 0 ||
                  cashAmount > paid + 0.005))) {
        return _json({
          'error': 'validation_failed',
          'field': 'paid',
          'message': 'تحقق من المبلغ المدفوع والمبلغ النقدي.',
        }, statusCode: 422);
      }

      // ب-٦: مفتاحا العميل لا يصلان إلى postSale أبداً.
      final rawTendered = safe.remove('tendered');
      safe.remove('change');
      final requestedTendered = rawTendered == null
          ? null
          : finiteAmount(rawTendered);
      if (rawTendered != null &&
          (requestedTendered == null || requestedTendered < 0 ||
              !const {'cash', 'mixed'}.contains(method))) {
        return _json({'error': 'invalid_cash_tender', 'field': 'tendered'}, statusCode: 422);
      }
      // م-٥: إعادةُ المحاولة بنفس globalId تُعيد المحفوظَ؛ فلا يُفحص المستلَمُ الجديد.
      final retryGid = '${safe['globalId'] ?? ''}';
      final priorInvoice = retryGid.isEmpty
          ? null
          : await (_db.select(_db.salesInvoices)
                ..where((i) => i.globalId.equals(retryGid))
                ..limit(1))
              .getSingleOrNull();

      final previewResponse = await _m1PosPreview(
        request,
        safe,
        discountIncludesLines: true,
      );
      if (previewResponse.statusCode != 200) return previewResponse;
      final preview =
          jsonDecode(await previewResponse.readAsString())
              as Map<String, dynamic>;
      final mismatch = <String>[];
      for (final field in ['subtotal', 'discount', 'tax', 'total']) {
        final supplied = finiteAmount(safe[field]);
        final expected = finiteAmount(preview[field]);
        if (supplied == null ||
            expected == null ||
            (supplied - expected).abs() > 0.005) {
          mismatch.add(field);
        }
      }
      final canonicalItems = List<Map<String, dynamic>>.from(
        (preview['items'] as List).map(
          (value) => Map<String, dynamic>.from(value as Map),
        ),
      );
      for (var i = 0; i < rawItems.length; i++) {
        final suppliedItem = (rawItems[i] as Map).cast<String, dynamic>();
        for (final field in ['taxAmount', 'total']) {
          if (suppliedItem.containsKey(field)) {
            final supplied = finiteAmount(suppliedItem[field]);
            final expected = finiteAmount(canonicalItems[i][field]);
            if (supplied == null ||
                expected == null ||
                (supplied - expected).abs() > 0.005) {
              mismatch.add('items[$i].$field');
            }
          }
        }
        canonicalItems[i] = {...suppliedItem, ...canonicalItems[i]};
      }
      if (mismatch.isNotEmpty) {
        return _json({
          'error': 'totals_mismatch',
          'code': 'totals_mismatch',
          'message':
              'تغيرت أسعار أو ضرائب السلة. أعد المعاينة ثم أعد المحاولة.',
          'fields': mismatch,
        }, statusCode: 422);
      }
      // Keep the generic handler unchanged for other API clients; M1 alone
      // delegates with values canonicalized by the same server preview rules.
      safe['subtotal'] = preview['subtotal'];
      safe['discount'] = preview['discount'];
      safe['tax'] = preview['tax'];
      safe['total'] = preview['total'];
      safe['roundingAdjustment'] = preview['rounding'];
      safe['items'] = canonicalItems;

      // م-٦: النقدُ لا يتجاوز الإجماليَّ المعتمدَ (المرتجعُ مستثنى).
      final canonicalTotal = finiteAmount(preview['total']) ?? 0;
      if (safe['saleType'] != 'return' && paid > canonicalTotal + 0.005) {
        return _json({
          'error': 'validation_failed',
          'field': 'paid',
          'code': 'paid_exceeds_total',
        }, statusCode: 422);
      }

      CashTenderTag? tenderTag;
      if (requestedTendered != null && priorInvoice == null) {
        final r = resolveM1Tender(
          tendered: requestedTendered,
          method: method,
          paid: paid,
          cashAmount: cashAmount,
          parts: parts,
        );
        if (r.error != null) {
          return _json({'error': r.error, 'field': 'tendered'}, statusCode: 422);
        }
        tenderTag = r.tag;
      }

      // الوسمُ يُلحَق في `postSale` من سياق الطلب الموثوق (لا من الجسم)، وفقط
      // حين يوجد باقٍ (م-٤).
      final trusted = (tenderTag != null && tenderTag.change > 0)
          ? tenderTag
          : null;
      final response = await _sales.postSale(
        request.change(
          body: jsonEncode(safe),
          context: {
            kTrustedCashTenderContextKey: ?trusted,
            kTrustedSaleSourceContextKey: 'm1_pos',
          },
        ),
      );
      if (response.statusCode < 200 || response.statusCode >= 300)
        return response;
      final result = jsonDecode(await response.readAsString());
      final invoiceId = result is Map ? result['serverId'] : null;
      if (invoiceId is! num)
        return _json(Map<String, dynamic>.from(result as Map));
      final invoice = await _db.getSalesInvoiceById(invoiceId.toInt());
      final lines = await (_db.select(
        _db.salesInvoiceItems,
      )..where((i) => i.invoiceId.equals(invoiceId.toInt()))).get();
      // م-٥: المستلَمُ والباقي من الوسم المحفوظ؛ وللدفع المضبوط (بلا وسم) من هذا
      // الطلب إن كان بيعاً جديداً لا تكراراً.
      final receiptTag =
          CashTenderTag.parse(invoice?.notes) ??
          (priorInvoice == null && (result as Map)['duplicate'] != true
              ? tenderTag
              : null);
      return _json({
        ...Map<String, dynamic>.from(result as Map),
        'receipt': {
          'invoiceNumber': invoice?.invoiceNumber,
          'date': invoice?.invoiceDate.toIso8601String(),
          'subtotal': invoice?.subtotal,
          'discount': invoice?.discount,
          'tax': invoice?.tax,
          'total': invoice?.total,
          'paid': invoice?.paid,
          ...?(receiptTag == null
              ? null
              : {'tendered': receiptTag.tendered, 'change': receiptTag.change}),
          'remaining': ((invoice?.total ?? 0) - (invoice?.paid ?? 0)).clamp(
            0,
            double.infinity,
          ),
          'paymentMethod': invoice?.paymentMethod,
          'paymentParts': safe['paymentParts'],
          'paymentReferences': CashTenderTag.strip(invoice?.notes),
          'cashAmount': invoice?.cashPaid,
          'bankAmount': invoice?.bankPaid,
          'clickAmount': invoice?.clickPaid,
          'rounding': invoice?.roundingAdjustment,
          'items': lines
              .map(
                (i) => {
                  'productId': i.productId,
                  'quantity': i.quantity,
                  'unitPrice': i.unitPrice,
                  'discount': i.discount,
                  'taxAmount': i.taxAmount,
                  'total': i.total,
                },
              )
              .toList(),
        },
      });
    } catch (e, st) {
      return ApiErrors.failClean(e, st: st, code: 'sale_failed');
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
      'remaining': (invoice.total - invoice.paid).clamp(0, double.infinity),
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
