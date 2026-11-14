part of 'api_sales_handler.dart';

/// [ApiSalesHandler.postSale] internals split out of api_sales_handler.dart
/// (file-size ratchet). Bodies moved verbatim; same library via `part`.
extension _ApiSalesPostSupport on ApiSalesHandler {
  /// Branch prefix + expected server invoice number for a client sale.
  Future<({String? branchCodePrefix, String? expectedServerInvoiceNumber})>
  _resolveSaleNumbering({
    required String? clientInvoiceNumber,
    required String? clientIpSuffix,
    required int? clientBranchId,
  }) async {
    // L4 (2026-04-28): Resolve the branch code so server-side invoice
    // numbers carry a meaningful branch prefix (e.g. CAI-POS-1) instead of
    // the opaque CLT{ipSuffix}-POS-1.
    //
    // Feature 054 (v134): the legacy CLT{ipSuffix} fallback is a
    // collision risk under N-branch concurrency — two clients on the
    // same NAT/IP suffix produce the same prefix and the same
    // expected invoice number. Now we LOG the fallback loudly (was
    // silent) so operators can spot a branch missing its code; a
    // future v135 will promote this to a hard 400 once all the
    // production deployments are guaranteed to have branch codes
    // set.
    String? branchCodePrefix;
    if (clientBranchId != null) {
      try {
        final br = await (db.select(
          db.branches,
        )..where((b) => b.id.equals(clientBranchId))).getSingleOrNull();
        if (br?.code != null && br!.code!.isNotEmpty) {
          branchCodePrefix = br.code;
        } else if (br != null) {
          await DiagnosticLogger.log(
            'API-SALE',
            '⚠ branch_code_missing: branchId=$clientBranchId '
                'name="${br.name}" — falling back to CLT prefix which is '
                'collision-prone under concurrent multi-branch traffic. '
                'Operator must set a unique `code` on this branch. '
                '(Feature 054 v134 observability.)',
          );
        } else {
          await DiagnosticLogger.log(
            'API-SALE',
            '⚠ branch_not_found: branchId=$clientBranchId — request '
                'will be processed with CLT fallback prefix. Likely a '
                'stale client cache pointing at a soft-deleted branch.',
          );
        }
      } catch (_) {
        /* non-fatal */
      }
    }

    final isClientSale =
        clientIpSuffix != null ||
        (clientInvoiceNumber?.startsWith('CLT') ?? false) ||
        (branchCodePrefix != null &&
            (clientInvoiceNumber?.startsWith('$branchCodePrefix-') ?? false));

    // Pre-compute the expected server invoice number for client sales so we
    // can properly check for duplicates. If the client retries a sync, it
    // sends the original local invoice number (e.g. POS-1). The server
    // saves it as <BRANCH>-POS-1 (or CLT{ip}-POS-1 when no branch code).
    // Idempotency relies on us looking up the *prefixed* form.
    String? expectedServerInvoiceNumber;
    if (isClientSale && clientInvoiceNumber != null) {
      if (branchCodePrefix != null &&
          !clientInvoiceNumber.startsWith('$branchCodePrefix-')) {
        expectedServerInvoiceNumber = '$branchCodePrefix-$clientInvoiceNumber';
      } else if (branchCodePrefix == null &&
          !clientInvoiceNumber.startsWith('CLT')) {
        expectedServerInvoiceNumber =
            'CLT${clientIpSuffix ?? '00'}-$clientInvoiceNumber';
      } else {
        expectedServerInvoiceNumber = clientInvoiceNumber;
      }
    } else {
      expectedServerInvoiceNumber = clientInvoiceNumber;
    }

    debugPrint(
      '[API] Sale received from client: ${clientInvoiceNumber ?? 'unknown'}, '
      'branch=$branchCodePrefix, IP suffix: $clientIpSuffix, '
      'mapping to: $expectedServerInvoiceNumber',
    );
    return (
      branchCodePrefix: branchCodePrefix,
      expectedServerInvoiceNumber: expectedServerInvoiceNumber,
    );
  }

  /// Recomputes totals server-side and canonicalises `items`; a non-null
  /// `rejection` is the 422 `totals_mismatch` response.
  Future<
    ({
      Response? rejection,
      InvoiceTotals totals,
      double serverSubtotal,
      double serverTotal,
    })
  >
  _verifySaleTotals(
    Map<String, dynamic> data,
    List<SalesInvoiceItemsCompanion> items,
    List<({int productId, Map<String, dynamic> data})> resolvedSaleLines,
  ) async {
    // Treat every /api/sales writer as untrusted: sync/client-mode payloads
    // may carry legitimate delivery and rounding amounts, but never decide
    // the underlying line or invoice math.
    double? finiteAmount(Object? value) {
      final parsed = double.tryParse('$value');
      return parsed != null && parsed.isFinite ? parsed : null;
    }

    final exemptProductIds = await db.getTaxExemptProductIds(
      resolvedSaleLines.map((line) => line.productId),
    );
    final calculationItems = resolvedSaleLines.map((line) {
      final raw = line.data;
      return CartItemEntity(
        productId: line.productId,
        productName: raw['productName'] as String? ?? '',
        productCode: raw['productCode'] as String? ?? '',
        quantity: parseDouble(raw['quantity']),
        unitPrice: parseDouble(raw['unitPrice']),
        discountPercent: parseDoubleNullable(raw['discount']) ?? 0,
        taxRate: parseDoubleNullable(raw['taxRate']) ?? 0,
        taxExempt: exemptProductIds.contains(line.productId),
      );
    }).toList();
    final pricesIncludeTax =
        await db.getSettingValue('prices_include_tax') == 'true';
    final clientDiscount = finiteAmount(data['discount']);
    final lineDiscountTotal = calculationItems.fold<double>(
      0,
      (sum, item) => sum + item.discountAmount,
    );
    final invoiceDiscount = clientDiscount == null
        ? 0.0
        : (clientDiscount - lineDiscountTotal)
              .clamp(0.0, double.infinity)
              .toDouble();
    final totals = CalculateInvoiceTotalsUseCase().execute(
      items: calculationItems,
      invoiceDiscountAmount: invoiceDiscount,
      pricesIncludeTax: pricesIncludeTax,
    );
    final deliveryFee = finiteAmount(data['deliveryFee']) ?? 0;
    final rounding = finiteAmount(data['roundingAdjustment']) ?? 0;
    final serverSubtotal = pricesIncludeTax
        ? totals.subtotal - totals.taxAmount
        : totals.subtotal;
    final serverTotal = totals.total + deliveryFee + rounding;
    final mismatch = <String>[];
    for (final entry in <String, double>{
      'subtotal': serverSubtotal,
      'discount': totals.totalDiscount,
      'tax': totals.taxAmount,
      'total': serverTotal,
    }.entries) {
      if (entry.key != 'total' && !data.containsKey(entry.key)) continue;
      final supplied = finiteAmount(data[entry.key]);
      if (supplied == null || (supplied - entry.value).abs() > 0.005) {
        mismatch.add(entry.key);
      }
    }
    final canonicalItems = <SalesInvoiceItemsCompanion>[];
    for (var i = 0; i < resolvedSaleLines.length; i++) {
      final line = resolvedSaleLines[i];
      final calculatedTotal = totals.lineNets[i] + totals.lineTaxes[i];
      for (final field in ['taxAmount', 'total']) {
        if (line.data.containsKey(field)) {
          final supplied = finiteAmount(line.data[field]);
          final expected = field == 'taxAmount'
              ? totals.lineTaxes[i]
              : calculatedTotal;
          if (supplied == null || (supplied - expected).abs() > 0.005) {
            mismatch.add('items[$i].$field');
          }
        }
      }
      canonicalItems.add(
        SalesInvoiceItemsCompanion(
          productId: Value(line.productId),
          quantity: Value(calculationItems[i].quantity),
          unitPrice: Value(calculationItems[i].unitPrice),
          discount: Value(calculationItems[i].discountPercent),
          total: Value(calculatedTotal),
          costPrice: Value(parseDoubleNullable(line.data['costPrice']) ?? 0),
          quantityInBase: Value(
            parseDoubleNullable(line.data['quantityInBase']) ?? 1,
          ),
          taxRate: Value(calculationItems[i].taxRate),
          taxAmount: Value(totals.lineTaxes[i]),
          note: Value(line.data['note'] as String?),
        ),
      );
    }
    if (mismatch.isNotEmpty) {
      return (
        rejection: jsonResponse({
          'success': false,
          'error': 'totals_mismatch',
          'code': 'totals_mismatch',
          'message':
              'ØªØºÙŠØ±Øª Ø£Ø³Ø¹Ø§Ø± Ø£Ùˆ Ø¶Ø±Ø§Ø¦Ø¨ Ø§Ù„Ø³Ù„Ø©. Ø£Ø¹Ø¯ Ø§Ù„Ù…Ø¹Ø§ÙŠÙ†Ø© Ø«Ù… Ø£Ø¹Ø¯ Ø§Ù„Ù…Ø­Ø§ÙˆÙ„Ø©.',
          'fields': mismatch,
        }, statusCode: 422),
        totals: totals,
        serverSubtotal: serverSubtotal,
        serverTotal: serverTotal,
      );
    }
    items
      ..clear()
      ..addAll(canonicalItems);
    return (
      rejection: null,
      totals: totals,
      serverSubtotal: serverSubtotal,
      serverTotal: serverTotal,
    );
  }

  /// Ad-hoc customer info folded into the invoice notes (POS-4/POS-6).
  String? _composeSaleNotes(Map<String, dynamic> data) {
    final adhocName = data['adhocCustomerName'] as String?;
    final adhocPhone = data['adhocCustomerPhone'] as String?;
    final adhocNote = data['adhocCustomerNote'] as String?;
    final originalNotes = data['notes'] as String?;

    final List<String> notesParts = [];
    if (adhocName != null && adhocName.trim().isNotEmpty) {
      notesParts.add('العميل: ${adhocName.trim()}');
    }
    if (adhocPhone != null && adhocPhone.trim().isNotEmpty) {
      notesParts.add('هاتف: ${adhocPhone.trim()}');
    }
    if (adhocNote != null && adhocNote.trim().isNotEmpty) {
      notesParts.add(adhocNote.trim());
    }
    if (originalNotes != null && originalNotes.trim().isNotEmpty) {
      notesParts.add(originalNotes.trim());
    }
    final resolvedNotes = notesParts.isNotEmpty ? notesParts.join(' | ') : null;
    return resolvedNotes;
  }

  /// Server-side auto-deplete for a just-created sale; runs inside postSale's
  /// transaction.
  Future<void> _applyServerAutoDepleteForSale({
    required int id,
    required int resolvedWarehouseId,
    required int? clientBranchId,
    required String incomingGlobalId,
  }) async {
    // Feature 009 / T020 — server-side auto-deplete (R4 / Constitution III).
    // The server is the SSoT in client/mirror modes: clients/mirrors do
    // NOT run applyAutoDepleteForSale locally for the same sale; we run it
    // here so raw materials are deducted exactly once. Skipped when the
    // client didn't send a `globalId` (legacy clients pre-Spec-002) — that
    // case still has no idempotent identity to derive consumption ids from.
    // The server's accounting path uses `autoPostCashSale` (legacy single-
    // account COGS leg). The per-raw-material JE split (T017) is a
    // documented deferral on the server side — the value of Feature 009
    // (correct stock + consumption rows + reports) is preserved.
    final savedItems = await (db.select(
      db.salesInvoiceItems,
    )..where((it) => it.invoiceId.equals(id))).get();
    final saleLineRefs = savedItems
        .map(
          (it) => SaleLineRef(
            saleItemId: it.id,
            productId: it.productId,
            // ⚠️ بوحدة الأساس — انظر التعليقَ المفصَّل في
            // `sales_transaction_orchestrator`. نفسُ العطب: صينيّةٌ
            // ×١٢ كانت تستهلك خاماتِ وجبةٍ واحدة.
            qty:
                it.quantity * (it.quantityInBase > 0 ? it.quantityInBase : 1.0),
            warehouseId: resolvedWarehouseId,
          ),
        )
        .toList();
    // Feature 009 / T025: server runs the same 3-tier resolution as
    // the orchestrator. terminalId is intentionally null — the server
    // is not a POS terminal, so per-terminal overrides only fire on
    // the client side. Per-branch + global tiers still apply.
    final serverPolicy = await StockShortagePolicyService.resolveWith(
      get: db.getSettingValue,
      terminalId: null,
      branchId: clientBranchId,
    );
    await db.applyAutoDepleteForSale(
      saleInvoiceId: id,
      items: saleLineRefs,
      branchId: clientBranchId,
      shortagePolicy: serverPolicy.wireName,
      saleGlobalId: incomingGlobalId,
    );
  }

  /// R1 (DEFECT-014): the sale entry is written ONCE, after the recipe
  /// materials were consumed (createSalesInvoice ran with `deferAutoPost`), by
  /// the same credit/cash dispatch Phase 8 uses. Quick returns still post
  /// inside createSalesInvoice, so nothing to do for them.
  Future<void> _postSaleJournalAfterConsumption(
    int invoiceId,
    int? costCenterId,
  ) async {
    final sale = await db.getSalesInvoiceById(invoiceId);
    if (sale == null || sale.saleType == 'return') return;
    // R5: a failure here rolls the whole postSale transaction back and is
    // answered with the `accounting_post_failed` code (see handler catch).
    await guardAccountingPost(
      'sale',
      () => db.dispatchSaleAutoPost(sale, costCenterId: costCenterId),
    );
    debugPrint('[API] Accounting entry created for sale $invoiceId');
  }

  /// R2 mirror: products of [original] whose finished unit that sale never
  /// deducted (recipe lines consumed as components only).
  Future<Set<int>?> _recipeOnlyProductIds(SalesInvoiceData? original) async {
    if (original == null) return null;
    final cov = await db.saleConsumptionCoverage(original.id);
    if (cov.componentsOnly.isEmpty) return null;
    final rows = await (db.select(db.salesInvoiceItems)
          ..where((i) =>
              i.invoiceId.equals(original.id) &
              i.id.isIn(cov.componentsOnly)))
        .get();
    return rows.map((r) => r.productId).toSet();
  }

  Future<int> _resolveWarehouseId(
    int clientWarehouseId, {
    int? branchId,
  }) async {
    // Only check if client's warehouseId exists on the server.
    // PIR-04: Do NOT fallback to default or first active warehouse.
    // If it doesn't exist, it means Global Mapping is broken.
    final existing = await (db.select(
      db.warehouses,
    )..where((w) => w.id.equals(clientWarehouseId))).getSingleOrNull();
    if (existing == null) {
      throw Exception(
        'Strict Mapping Violation: Warehouse ID $clientWarehouseId not found on server.',
      );
    }
    // L4 (2026-04-28): Authorization check — when the client declares its
    // branch, ensure the warehouse it's writing to belongs to that branch.
    // Prevents a compromised cashier device from operating against another
    // branch's warehouse by guessing IDs. branch=null on the warehouse means
    // "shared/unassigned" so we don't block (legacy data + setup tolerance).
    if (branchId != null &&
        existing.branchId != null &&
        existing.branchId != branchId) {
      throw Exception(
        'Authorization Error: warehouse $clientWarehouseId belongs to branch '
        '${existing.branchId} but client declared branch $branchId. '
        'Cross-branch operation denied.',
      );
    }
    return clientWarehouseId;
  }
}
