part of '../database.dart';

// مخزونُ الإضافات المرتبطة بصنف (مخطط 203 · الأثر 4-ب).
//
// إضافةٌ لها `linked_product_id` و`stock_quantity` تحرّك ذلك الصنفَ مع سطرها
// بحركةٍ عاديّة. تكلفتُها ساقُ مخزونٍ بحساب نوع الصنف المرتبط **فوق** تكلفة السطر
// (كخامات الوصفة)، فلا يتغيّر `cost_price` السطر ولا ما يعيده مرتجعُ صنفه.
//
// العقدُ: `source_line_global_id IS NOT NULL` ⇔ حركةُ إضافة، والسطرُ سطرُ المستند
// (مرتجعُ شاشة المرتجعات بلا سطورٍ فيشير إلى سطر البيع). و`reverses_movement_global_id`
// على ما يعود يشير إلى حركة خروجه، فلا يعود أكثرُ مما خرج.

/// يقرأ مصنعُ قيد البيع ساقَ مخزون الإضافات عبر هذه الواجهة.
abstract interface class SoldAddOnCosts {
  Future<List<CogsLine>> addOnCogsLines(int invoiceId);
}

/// {معرّف الإضافة العامّ: كميتُها} من `config_json`. «بدون» (`M`) لا تستهلك.
Map<String, double> _addOnsInConfig(String? configJson) {
  if (configJson == null || configJson.isEmpty) return const {};
  final Object? json;
  try {
    json = jsonDecode(configJson);
  } on FormatException {
    return const {};
  }
  final mods = json is Map ? json['mods'] : null;
  final out = <String, double>{};
  for (final m in mods is List ? mods : const <Object?>[]) {
    if (m is! Map || m['i'] is! String || m['l'] == 'M') continue;
    final q = m['q'] ?? 1;
    if (q is! num || !q.isFinite || q <= 0) continue;
    out.update(m['i'] as String, (v) => v + q, ifAbsent: () => q.toDouble());
  }
  return out;
}

double _addOnQty(double value) => (value * 1e6).roundToDouble() / 1e6;

extension SalesAddOnStockDao on AppDatabase {
  /// {الصنف المرتبط: كميتُه بوحدته الأساسية لكلِّ وحدةٍ مباعة} من تكوين سطر.
  Future<Map<int, double>> addOnUsageOf(String? configJson) async {
    final chosen = _addOnsInConfig(configJson);
    if (chosen.isEmpty) return const {};
    final rows = await customSelect(
      'SELECT i.global_id, i.linked_product_id, i.stock_quantity '
      'FROM modifier_items i JOIN modifier_groups g ON g.id = i.group_id '
      'WHERE i.linked_product_id IS NOT NULL AND i.stock_quantity > 0 '
      "AND g.type <> 'removal' "
      'AND i.global_id IN (${List.filled(chosen.length, '?').join(', ')})',
      variables: [for (final gid in chosen.keys) Variable.withString(gid)],
    ).get();
    final out = <int, double>{};
    for (final r in rows) {
      final used = (r.data['stock_quantity'] as num).toDouble() *
          chosen[r.data['global_id']]!;
      out.update(r.data['linked_product_id'] as int, (v) => v + used,
          ifAbsent: () => used);
    }
    return out;
  }

  /// سطرُ [line] كما حُفظ على [invoiceId]: بيعٌ يخصم إضافاتِه، ومستندُ مرتجعٍ
  /// يعيدها.
  Future<void> moveLineAddOns(
    SalesInvoiceItemsCompanion line, {
    required int invoiceId,
    required String saleType,
    bool allowNegative = false,
  }) async {
    final config = line.configJson.present ? line.configJson.value : null;
    final isReturn = saleType == 'return';
    if (!isReturn && config == null) return;
    final invoice = (await getSalesInvoiceById(invoiceId))!;
    if (isReturn) return _returnDocumentAddOns(invoice, line);
    await _deductAddOns(invoice,
        lineGid: line.globalId.value!,
        config: config,
        quantity: line.quantity.value,
        type: 'sale',
        allowNegative: allowNegative);
  }

  /// مرتجعُ شاشة المرتجعات على [invoice]: يعيد إضافاتِ السطور المرتجَعة،
  /// والتالفُ يخرج هدراً بعد عودته مباشرةً. يرجع ساقَ تكلفة ما عاد.
  Future<List<CogsLine>> returnSoldAddOns(
    SalesInvoiceData invoice,
    List<SalesInvoiceItem> items,
    Map<int, double> quantities, {
    required String voucher,
    required bool damaged,
    int? userId,
  }) async {
    final cost = <CogsLine>[];
    for (final item in items) {
      final quantity = quantities[item.id] ?? 0;
      if (quantity <= 0 || item.globalId == null) continue;
      final back = await _restoreSoldLine(item, quantity,
          lineGid: item.globalId!,
          referenceType: 'sales_return',
          referenceId: invoice.id,
          notes: 'مرتجع إضافات فاتورة ${invoice.invoiceNumber} [$voucher]',
          damaged: damaged,
          userId: userId);
      cost.addAll(back.cost);
    }
    return cost;
  }

  /// مرتجعُ مستندٍ تالف: ما أعاده من إضافاتٍ يخرج هدراً. يرجع ساقَ تكلفته.
  Future<List<CogsLine>> wasteReturnedAddOns(
      SalesInvoiceData returnDocument) async {
    final cost = <CogsLine>[];
    final back = await _addOnMovements((m) =>
        m.referenceType.equals('sales_invoice') &
        m.referenceId.equals(returnDocument.id) &
        m.movementType.equals('return'));
    for (final m in back) {
      await _moveAddOn(
          productId: m.productId,
          warehouseId: m.warehouseId,
          quantity: -m.quantity,
          type: 'waste',
          referenceType: 'sales_return_damaged',
          referenceId: returnDocument.id,
          lineGid: m.sourceLineGlobalId,
          unitCost: m.unitCost,
          notes: 'إتلاف إضافات مرتجع ${returnDocument.invoiceNumber}',
          userId: returnDocument.userId);
      cost.add(await _addOnCogsLine(m.productId, m.quantity * m.unitCost));
    }
    return cost;
  }

  /// ساقُ مخزون إضافاتِ مستند: صافي ما خرج به (بيع) أو ما عاد (مستند مرتجع).
  Future<List<CogsLine>> addOnCogsLines(int invoiceId) async {
    final net = <int, double>{};
    for (final m in await _addOnMovements((m) =>
        m.referenceType.equals('sales_invoice') &
        m.referenceId.equals(invoiceId))) {
      net.update(m.productId, (v) => v + m.quantity * m.unitCost,
          ifAbsent: () => m.quantity * m.unitCost);
    }
    return [
      for (final e in net.entries)
        if (e.value.abs() > 1e-9) await _addOnCogsLine(e.key, e.value.abs()),
    ];
  }

  /// يعيد إلى الرفّ كلَّ ما خرج من إضافاتِ [invoiceId] ولم يعد (إبطالٌ أو عكسُ
  /// تعديل).
  Future<void> reverseSoldAddOns(
    int invoiceId, {
    required String type,
    required String notes,
  }) async {
    for (final m in await _liveAddOnIssues(invoiceId)) {
      await _moveAddOn(
          productId: m.productId,
          warehouseId: m.warehouseId,
          quantity: -m.quantity,
          type: type,
          referenceType: 'sales_invoice',
          referenceId: invoiceId,
          lineGid: m.sourceLineGlobalId,
          unitCost: m.unitCost,
          notes: notes,
          reverses: m.globalId);
    }
  }

  /// بعد تعديل السطور: تعود إضافاتُ القديمة وتُخصم إضافاتُ الحالية.
  Future<void> resyncSoldAddOns(int invoiceId) async {
    final notes = 'تعديل إضافات فاتورة مبيعات #$invoiceId';
    await reverseSoldAddOns(invoiceId, type: 'edit_reversal', notes: notes);
    final invoice = (await getSalesInvoiceById(invoiceId))!;
    for (final line in await getSalesInvoiceItems(invoiceId)) {
      if (line.globalId == null) continue;
      await _deductAddOns(invoice,
          lineGid: line.globalId!,
          config: line.configJson,
          quantity: line.quantity,
          type: 'edit_adjustment');
    }
  }

  Future<List<StockMovement>> _addOnMovements(
          Expression<bool> Function($StockMovementsTable) which) =>
      (select(stockMovements)
            ..where((m) =>
                m.sourceLineGlobalId.isNotNull() &
                m.deletedAt.isNull() &
                which(m))
            ..orderBy([(m) => OrderingTerm.asc(m.id)]))
          .get();

  /// حركاتُ خروج إضافاتِ فاتورةٍ التي لم يعكسها إبطالٌ ولا تعديل.
  Future<List<StockMovement>> _liveAddOnIssues(int invoiceId) async {
    final all = await _addOnMovements((m) =>
        m.referenceType.equals('sales_invoice') &
        m.referenceId.equals(invoiceId));
    final reversed = {
      for (final m in all)
        if (m.quantity > 0) m.reversesMovementGlobalId,
    };
    return [
      for (final m in all)
        if (m.quantity < 0 && !reversed.contains(m.globalId)) m,
    ];
  }

  Future<void> _deductAddOns(
    SalesInvoiceData invoice, {
    required String lineGid,
    required String? config,
    required double quantity,
    required String type,
    bool allowNegative = false,
  }) async {
    for (final MapEntry(key: productId, value: perUnit)
        in (await addOnUsageOf(config)).entries) {
      final product = await getProductById(productId);
      if (product == null || !product.trackInventory) continue;
      // إعادةُ إرسال السطر نفسِه لا تخصم ثانيةً.
      if (type == 'sale' &&
          (await _addOnMovements((m) =>
                  m.referenceType.equals('sales_invoice') &
                  m.referenceId.equals(invoice.id) &
                  m.sourceLineGlobalId.equals(lineGid) &
                  m.productId.equals(productId) &
                  m.movementType.equals('sale')))
              .isNotEmpty) {
        continue;
      }
      await _moveAddOn(
          productId: productId,
          warehouseId: invoice.warehouseId,
          quantity: -_addOnQty(perUnit * quantity),
          type: type,
          referenceType: 'sales_invoice',
          referenceId: invoice.id,
          lineGid: lineGid,
          unitCost: await _addOnUnitCost(product, invoice),
          notes: 'إضافات فاتورة #${invoice.invoiceNumber}',
          allowNegative: allowNegative);
    }
  }

  /// مستندُ مرتجعٍ (نقطةُ البيع أو الرئيسي): بأصله يعود ما خرج به أصلُه، وبلا
  /// أصلٍ يعود ما يقوله تكوينُ السطر بتكلفة اليوم.
  Future<void> _returnDocumentAddOns(
      SalesInvoiceData doc, SalesInvoiceItemsCompanion line) async {
    final lineGid = line.globalId.value!;
    final config = line.configJson.present ? line.configJson.value : null;
    final originalId =
        doc.originalInvoiceId ?? returnOriginalIdFromNote(doc.notes);
    final notes = 'مرتجع إضافات ${doc.invoiceNumber}';
    if (originalId == null) {
      for (final MapEntry(key: productId, value: perUnit)
          in (await addOnUsageOf(config)).entries) {
        final product = await getProductById(productId);
        if (product == null || !product.trackInventory) continue;
        await _moveAddOn(
            productId: productId,
            warehouseId: doc.warehouseId,
            quantity: _addOnQty(perUnit * line.quantity.value),
            type: 'return',
            referenceType: 'sales_invoice',
            referenceId: doc.id,
            lineGid: lineGid,
            unitCost: await _addOnUnitCost(product, doc),
            notes: notes);
      }
      return;
    }
    final chosen = _addOnsInConfig(config);
    final named = line.originalLineGlobalId.present
        ? line.originalLineGlobalId.value
        : null;
    int rank(SalesInvoiceItem sold) {
      final has = _addOnsInConfig(sold.configJson);
      // مرتجعٌ لا يسمّي إضافاتٍ لا يُحكَم بها؛ السعرُ يفرّق بين سطرَيه.
      final sameConfig = chosen.isEmpty ||
          (has.length == chosen.length &&
              has.entries.every((e) => chosen[e.key] == e.value));
      return (sold.globalId == named ? 0 : 8) +
          (sameConfig ? 0 : 2) +
          ((sold.unitPrice - line.unitPrice.value).abs() < 0.0005 ? 0 : 1);
    }

    final candidates = [
      for (final sold in await getSalesInvoiceItems(originalId))
        if (sold.productId == line.productId.value && sold.globalId != null)
          (sold: sold, rank: rank(sold)),
    ]..sort((a, b) => a.rank.compareTo(b.rank));
    var left = line.quantity.value;
    for (final candidate in candidates) {
      if (left <= 1e-9) break;
      final back = await _restoreSoldLine(candidate.sold, left,
          lineGid: lineGid,
          referenceType: 'sales_invoice',
          referenceId: doc.id,
          notes: notes);
      left -= back.taken;
    }
  }

  /// يعيد إضافاتِ [quantity] وحدةً من سطر البيع [sold] بما خرج به: الكميةُ
  /// بنسبتها والتكلفةُ من حركة البيع، ولا يتجاوز المخصوم. `taken` ما استوعبه
  /// السطرُ من الكمية.
  Future<({double taken, List<CogsLine> cost})> _restoreSoldLine(
    SalesInvoiceItem sold,
    double quantity, {
    required String lineGid,
    required String referenceType,
    required int referenceId,
    required String notes,
    bool damaged = false,
    int? userId,
  }) async {
    final issues = [
      for (final m in await _liveAddOnIssues(sold.invoiceId))
        if (m.sourceLineGlobalId == sold.globalId) m,
    ];
    final returned = <int, double>{};
    var usedShare = 0.0;
    for (final issue in issues) {
      // شرطُ الصنف يسلك فهرسَه بدل مسح الحركات كلِّها.
      final back = await _addOnMovements((m) =>
          m.productId.equals(issue.productId) &
          m.reversesMovementGlobalId.equals(issue.globalId!) &
          m.movementType.equals('return'));
      final cancelled = await _addOnMovements((m) =>
          m.productId.equals(issue.productId) &
          m.reversesMovementGlobalId
              .isIn([for (final b in back) b.globalId!]) &
          m.movementType.equals('return_cancel'));
      final net = [...back, ...cancelled]
          .fold<double>(0, (sum, m) => sum + m.quantity);
      returned[issue.id] = net;
      final share = net / -issue.quantity;
      if (share > usedShare) usedShare = share;
    }
    final available = sold.quantity * (1 - usedShare);
    final taken = quantity < available
        ? quantity
        : (available > 0 ? available : 0.0);
    final cost = <CogsLine>[];
    for (final issue in issues) {
      final open = -issue.quantity - returned[issue.id]!;
      var back = _addOnQty(-issue.quantity * taken / sold.quantity);
      if (back > open) back = _addOnQty(open);
      if (back <= 0) continue;
      await _moveAddOn(
          productId: issue.productId,
          warehouseId: issue.warehouseId,
          quantity: back,
          type: 'return',
          referenceType: referenceType,
          referenceId: referenceId,
          lineGid: lineGid,
          unitCost: issue.unitCost,
          notes: notes,
          reverses: issue.globalId,
          userId: userId);
      cost.add(await _addOnCogsLine(issue.productId, back * issue.unitCost));
      if (!damaged) continue;
      await _moveAddOn(
          productId: issue.productId,
          warehouseId: issue.warehouseId,
          quantity: -back,
          type: 'waste',
          referenceType: 'sales_return_damaged',
          referenceId: referenceId,
          lineGid: lineGid,
          unitCost: issue.unitCost,
          notes: notes,
          userId: userId);
    }
    return (taken: taken, cost: cost);
  }

  Future<CogsLine> _addOnCogsLine(int productId, double totalCost) async {
    final account = await inventoryAccountForProductId(productId) ??
        await accountingDao.getAccountByCode(
            await accountingDao.getMappedAccountCode(
                'inventory', AccountingDao.accountPurposes['inventory']!));
    if (account == null) {
      throw StateError('Inventory account not found for add-on $productId');
    }
    return CogsLine(
        rawMaterialId: productId,
        inventoryAccountId: account.id,
        totalCost: totalCost);
  }

  /// تكلفةُ وحدة الصنف المرتبط بقاعدة سطر البيع نفسِها (IAS 2).
  Future<double> _addOnUnitCost(
      Product product, SalesInvoiceData invoice) async {
    if (product.costPrice > 0) return product.costPrice;
    final costs = SaleCostResolver(this);
    var cost =
        (await costs.resolve(productId: product.id, productCost: 0)).cost;
    if (cost > 0 || invoice.saleType == 'return') return cost;
    final policy = await costs.policy();
    if (policy == 'block') {
      cost = await costs.warehouseAverageCost(product.id, invoice.warehouseId);
      if (cost <= 0) throw CostRequiredException(product.id, product.name);
    } else if (policy == 'warn') {
      await DiagnosticLogger.logZeroCostSale(
        invoiceId: invoice.id,
        invoiceNumber: invoice.invoiceNumber,
        productId: product.id,
        quantity: 0,
      );
    }
    return cost;
  }

  Future<void> _moveAddOn({
    required int productId,
    required int warehouseId,
    required double quantity,
    required String type,
    required String referenceType,
    required int referenceId,
    required String? lineGid,
    required double unitCost,
    required String notes,
    String? reverses,
    int? userId,
    bool allowNegative = false,
  }) async {
    final gid = UuidV7.generate();
    await adjustStock(
      productId: productId,
      warehouseId: warehouseId,
      quantity: quantity,
      type: type,
      referenceType: referenceType,
      referenceId: referenceId,
      unitCost: unitCost,
      notes: notes,
      userId: userId,
      adjustmentEventGid: gid,
      postAdjustmentJournal: false,
      allowNegativeSale: allowNegative,
    );
    await (update(stockMovements)..where((m) => m.globalId.equals(gid))).write(
        StockMovementsCompanion(
            sourceLineGlobalId: Value(lineGid),
            reversesMovementGlobalId: Value.absentIfNull(reverses)));
  }
}
