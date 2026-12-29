part of 'api_sales_handler.dart';

/// [ApiSalesHandler.postSale] internals split out of api_sales_handler.dart
/// (file-size ratchet). Bodies moved verbatim; same library via `part`.
extension _ApiSalesPostSupport on ApiSalesHandler {
  /// The collection is above what is still open (AR-1).
  ///
  /// DEFECT-031: a REPLAY of a collection that was already applied (the
  /// answer was lost, or the outbox re-sends it) must answer success
  /// like `addSalesPayment` does — the invoice is by now fully paid, so
  /// this bound would wrongly refuse it as «exceeds remaining» (a
  /// 422 that dead-letters a payment the server DID record).
  Future<bool> _collectionExceedsOpen(
    int invoiceId,
    double amount,
    String? paymentGlobalId,
  ) async {
    final alreadyApplied = paymentGlobalId != null &&
        paymentGlobalId.isNotEmpty &&
        await (db.select(db.safeTransactions)
                  ..where((t) => t.globalId.equals(paymentGlobalId))
                  ..limit(1))
                .getSingleOrNull() !=
            null;
    return !alreadyApplied &&
        await db.exceedsOpenRemaining(invoiceId, amount, supplier: false);
  }

  /// خاتمةُ حفظ البيعة داخل معاملتها: عدّادُ استخدام العروض ثمّ التوقيع.
  /// الخادمُ يعدّ الأطقمَ بنفسه من سطور الفاتورة.
  Future<void> _sealSale(int id, Map<String, dynamic> data,
      List<SalesInvoiceItemsCompanion> items) async {
    if (data['saleType'] != 'return') {
      final sold = await (db.select(db.salesInvoices)
            ..where((s) => s.id.equals(id)))
          .getSingle();
      await recordServerOfferUses(db, data, items, at: sold.invoiceDate);
      await recordLatePriceReview(db, data, items,
          saleId: id, at: sold.invoiceDate, branchId: sold.branchId);
    }
    await db.resignSalesInvoice(id);
  }

  /// حجوزُ دفعة الطاولة التي تثبّتها هذه الفاتورة؛ `null` لبيعٍ ليس على طاولة.
  ///
  /// فاتورةُ طاولةٍ بلا حجزٍ تُرفض (جهازٌ بإصدارٍ قديم)، وحجزٌ على بيعٍ من نوعٍ
  /// آخر كذلك: قبولُه يترك الحجزَ معلّقاً ومالَه في فاتورةٍ لا تربطها به صلة.
  List<String>? _tablePaymentsOf(Map<String, dynamic> data) {
    final isTable = data['saleType'] == kTableSaleType;
    final sent = data[kSaleTablePaymentGidsField] ?? const <dynamic>[];
    if (sent is! List ||
        sent.any((gid) => gid is! String || gid.isEmpty) ||
        (!isTable && sent.isNotEmpty)) {
      throw TableApiException(TableErrorCode.validationFailed);
    }
    if (!isTable) return null;
    if (sent.isEmpty) throw TableApiException(TableErrorCode.paymentRequired);
    return sent.cast<String>();
  }

  /// معاملةُ الفاتورة. وفاتورةُ الطاولة تثبّت [tablePayments] **فيها**: إمّا
  /// الفاتورةُ ودفعاتُها المثبَّتة معاً، وإمّا لا شيءَ منهما.
  Future<int> _saleTransaction(Request request, List<String>? tablePayments,
      Future<int> Function() insertSale) async {
    if (tablePayments == null) return db.transaction(insertSale);
    final userId = ApiUserCtx.userIdOf(request)!;
    final user = await (db.select(db.users)..where((u) => u.id.equals(userId)))
        .getSingle();
    final actor = TableActor(
      userId: userId,
      userName: user.displayName,
      origin: saleSourceOf(request) == 'm1_pos'
          ? TableOrigin.phone
          : TableOrigin.branch,
      deviceId: request.headers['x-device-id'],
    );
    return ApiHandlerBase.withBroadcast(
      endpointLabel: 'postSale.table',
      tables: const {'table_order_payments'},
      body: () => db.transaction(() async {
        await _tablePayments.lockForSale(tablePayments);
        final id = await insertSale();
        await _tablePayments.settleWithinSale(
          actor: actor,
          paymentGids: tablePayments,
          invoiceId: id,
          invoiceTotal: (await db.getSalesInvoiceById(id))!.total,
        );
        return id;
      }),
    );
  }

  Response _tableRefusal(TableApiException e) =>
      jsonResponse(e.toBody(), statusCode: e.code.status);

  /// م-1: المعرّفُ على الفاتورة [invoiceId]، لكنّ الحجوزَ المرسلةَ ليست مثبَّتةً
  /// عليها: هي فاتورةُ طاولةٍ أخرى بالبنود نفسِها لا إعادةُ إرسال. «مكرّر» هنا
  /// يعني نقداً قُبض بلا فاتورة. `null` = إعادةٌ صحيحة، أو بيعٌ بلا حجوز.
  Future<Response?> _otherTablesInvoice(
      Map<String, dynamic>? sent, int invoiceId) async {
    final gids = sent?[kSaleTablePaymentGidsField];
    if (gids is! List || gids.isEmpty) return null;
    if (await areHoldsSettledOn(db, [for (final g in gids) '$g'], invoiceId)) {
      return null;
    }
    return _tableRefusal(TableApiException(TableErrorCode.paymentMismatch));
  }

  /// H7: طلبان متزامنان بالـ`globalId` نفسه يمرّان معاً من فحص التكرار (قبل المعاملة)؛ الخاسر
  /// يصطدم بالفهرس الفريد (SQLite 2067 / PG 23505) رغم أن الفاتورة محفوظة. نُرجع نجاحاً
  /// `duplicate: true` كالإعادة المتأخرة بدل 500 كاذب. `null` = ليس هذه الحالة.
  ///
  /// M7: (1) الحادثة تُسجَّل في السجل التشخيصي (كالفحص المسبق «duplicate-skip»)؛ (2) قبل إرجاع
  /// النجاح تُقارَن بصمةُ المحتوى (الإجمالي وعدد البنود) بين الطلب والصف المحفوظ — إن اختلفت
  /// (عميلٌ أعاد استعمال `globalId` لفاتورة أخرى) يُرجَع **409 `globalId_conflict`** بدل نجاحٍ
  /// صامتٍ يُسقط المحتوى الجديد؛ (3) أيُّ فشلٍ في الاستعلام نفسه لا يخرج من `catch` (يعود `null`
  /// فيمرّ الخطأ الأصلي كما كان).
  Future<Response?> _duplicateAfterRace(
    Object e,
    String? gid, [
    Map<String, dynamic>? sent,
  ]) async {
    if (gid == null || gid.isEmpty) return null;
    final t = e.toString();
    // فاتورةُ الطاولة: الخاسرُ ينتظر قفلَ الطلب ثم يجد الحجزَ ثبّته الفائز.
    if (!(e is TableApiException || t.contains('2067') || t.contains('23505') || t.toUpperCase().contains('UNIQUE'))) {
      return null;
    }
    SalesInvoiceData? row;
    int? storedItems;
    try {
      row = await (db.select(db.salesInvoices)
            ..where((s) => s.globalId.equals(gid))
            ..limit(1))
          .getSingleOrNull();
      if (row != null) {
        final rid = row.id;
        storedItems = (await (db.select(db.salesInvoiceItems)
                  ..where((it) => it.invoiceId.equals(rid)))
                .get())
            .length;
      }
    } catch (qe) {
      await DiagnosticLogger.log(
        'API-SALE',
        '⚠ duplicate-after-race lookup failed globalId=$gid: $qe (original error: $e)',
      );
      return null;
    }
    if (row == null) return null;
    final mismatch = _contentMismatch(sent, row.total, storedItems);
    if (mismatch != null) {
      await DiagnosticLogger.log(
        'API-SALE',
        '⚠ WARN globalId_conflict globalId=$gid serverId=${row.id} — same globalId, '
            'different content ($mismatch); rejected with 409 (new content NOT saved)',
      );
      return jsonResponse({
        'success': false,
        'error': 'globalId_conflict',
        'code': 'globalId_conflict',
        'serverId': row.id,
        'invoiceNumber': row.invoiceNumber,
        'message': 'globalId already used by an invoice with different content',
      }, statusCode: 409);
    }
    final other = await _otherTablesInvoice(sent, row.id);
    if (other != null) return other;
    await DiagnosticLogger.log(
      'API-SALE',
      '⚠ duplicate-after-race globalId=$gid serverId=${row.id} '
          'invoice=${row.invoiceNumber} (lost the unique-index race; idempotent return)',
    );
    return jsonResponse({
      'success': true,
      'duplicate': true,
      'serverId': row.id,
      'invoiceNumber': row.invoiceNumber,
      'orderNumber': row.orderNumber,
      'message': 'Invoice already exists on server (by globalId)',
    });
  }

  /// وسمُ المرتجع بأصله. ن8: أصلٌ سمّاه الجهازُ بمعرّفه وليس هنا يُربط بالمعرّف
  /// وحدَه: رقمُه على الجهاز قد يكون رقمَ فاتورةٍ أخرى على هذا الرئيسي.
  String _returnLinkNote(SalesInvoiceData? original, Map<String, dynamic> data) {
    final sent = data['originalInvoiceGlobalId'];
    if (original != null || !hasGlobalId(sent)) {
      return localReturnLinkNote(
          original?.id ?? parseInt(data['originalInvoiceId']),
          originalGlobalId: original?.globalId);
    }
    return localReturnLinkNote(0, originalGlobalId: sent as String);
  }

  /// ردُّ [ApiSalesHandler.postSale] على بيعٍ لم يُحفظ.
  Future<Response> _saleFailure(Object e, StackTrace st) async {
    debugPrint('[API] postSale error: $e\n$st');
    await DiagnosticLogger.log(
      'API-SALE',
      '❌ FAILED to persist client sale: $e',
    );
    if (e is TableApiException) return _tableRefusal(e);
    if (e is ComboException) {
      return ApiErrors.failClean(e, st: st, statusCode: 422, code: e.code);
    }
    final rawMessage = e.toString().replaceFirst(
      RegExp(r'^Exception:\s*'),
      '',
    );
    final stockUnavailable = rawMessage.contains('غير متوفر في أي مستودع');
    final insufficientStock =
        e is SalesInsufficientStockException || stockUnavailable;
    final zeroCostBlocked =
        e is ZeroCostException ||
        (rawMessage.contains('متعقّب للمخزون وتكلفته غير محددة') &&
            (await db.getSettingValue('zero_cost_policy') ??
                    kDefaultZeroCostPolicy) ==
                'block');
    final loyaltyRejected = e is LoyaltyException; // رفضٌ نهائيّ: لا طابور
    final code = insufficientStock
        ? 'INSUFFICIENT_STOCK'
        : zeroCostBlocked
        ? 'ZERO_COST_BLOCKED'
        : loyaltyRejected
        ? 'loyalty_redeem_rejected'
        : isAccountingPostFailure(e)
        ? kAccountingPostFailedCode
        : 'sale_failed';
    final statusCode =
        insufficientStock || zeroCostBlocked || loyaltyRejected ? 422 : 500;
    return ApiErrors.failClean(e, st: st, statusCode: statusCode, code: code);
  }

  /// بصمة المحتوى (الإجمالي بتسامح 0.01 وعدد البنود). `null` = متطابقة أو لا معلومات للمقارنة
  /// (حقل غائب لا يُعدّ اختلافاً: لا نرفض عميلاً قديماً لا يرسل الإجمالي).
  String? _contentMismatch(Map<String, dynamic>? sent, double storedTotal, int? storedItems) {
    if (sent == null) return null;
    final sentItems = sent['items'];
    return saleContentMismatch(
      sentTotal: finiteAmount(sent['total']),
      storedTotal: storedTotal,
      sentItems: sentItems is List ? sentItems.length : null,
      storedItems: storedItems,
    );
  }

  /// Branch prefix + expected server invoice number for a client sale.
  Future<({String? branchCodePrefix, String? expectedServerInvoiceNumber})>
  _resolveSaleNumbering({
    required String? clientInvoiceNumber,
    required String? clientIpSuffix,
    required int? clientBranchId,
    required int? terminalId,
  }) async {
    // L4 (2026-04-28): Resolve the branch code so server-side invoice
    // numbers carry a branch prefix; registered clients additionally include
    // their terminal id (e.g. CAI-T7-POS-1).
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
        terminalId != null ||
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
      // NUM-R6: القاعدة نفسها التي يطبّقها الجهاز قبل الطباعة (مصدر واحد).
      expectedServerInvoiceNumber = stampClientInvoiceNumber(
        clientInvoiceNumber,
        branchCode: branchCodePrefix,
        ipSuffix: clientIpSuffix,
        terminalId: terminalId,
      );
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
    Request request,
    Map<String, dynamic> data,
    List<SalesInvoiceItemsCompanion> items,
    List<SentSaleLine> resolvedSaleLines,
  ) async {
    // Treat every /api/sales writer as untrusted: sync/client-mode payloads
    // may carry legitimate delivery and rounding amounts, but never decide
    // the underlying line or invoice math.
    final clientDiscount = finiteAmount(data['discount']);
    final math = await computeServerInvoiceMath(
      db,
      resolvedSaleLines,
      clientDiscount,
    );
    final calculationItems = math.items;
    final totals = math.totals;
    final pricesIncludeTax = math.pricesIncludeTax;
    final deliveryFee = finiteAmount(data['deliveryFee']) ?? 0;
    final rounding = finiteAmount(data['roundingAdjustment']) ?? 0;
    final serverSubtotal = pricesIncludeTax
        ? totals.subtotal - totals.taxAmount
        : totals.subtotal;
    // CASH-1: أجهزتُنا ترسل الإجماليَّ **الحقيقيّ** ومعه فرقُ التقريب (إجمالي −
    // مقبوض)؛ فإن أسندته السياسةُ فهو الإجمالي كما هو. والصيغةُ الأقدم
    // (الفرقُ مضافٌ إلى الإجمالي) تبقى لمن سواها.
    final realTotal = totals.total + deliveryFee;
    final suppliedTotal = finiteAmount(data['total']);
    final sentReal = suppliedTotal != null &&
        rounding != 0 &&
        !FinancialUtils.hasMinorUnitDifference(suppliedTotal - realTotal) &&
        await isPolicyCashRounding(db,
            total: realTotal,
            adjustment: rounding,
            paymentMethod: data['paymentMethod'] as String?);
    final serverTotal = sentReal ? realTotal : realTotal + rounding;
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
      canonicalItems.add(withSaleLineV203(
        SalesInvoiceItemsCompanion(
          productId: Value(line.productId),
          quantity: Value(calculationItems[i].quantity),
          unitPrice: Value(calculationItems[i].unitPrice),
          discount: Value(calculationItems[i].discountPercent),
          total: Value(calculatedTotal),
          costPrice: items[i].costPrice,
          unitName: Value(line.data['unitName'] as String?),
          quantityInBase: items[i].quantityInBase,
          taxRate: Value(calculationItems[i].taxRate),
          taxAmount: Value(totals.lineTaxes[i]),
          note: Value(line.data['note'] as String?),
        ),
        line.data,
      ));
    }
    final badLine = invalidSaleLineV203(
        data['globalId'] as String?, [for (final l in resolvedSaleLines) l.data]);
    if (badLine != null) {
      return (
        rejection: errorResponse('Validation Error: $badLine', statusCode: 422),
        totals: totals,
        serverSubtotal: serverSubtotal,
        serverTotal: serverTotal,
      );
    }
    if (mismatch.isNotEmpty) {
      return (
        rejection: totalsMismatchResponse(mismatch),
        totals: totals,
        serverSubtotal: serverSubtotal,
        serverTotal: serverTotal,
      );
    }
    final sourced =
        await withHostPriceSources(request, db, data, canonicalItems);
    items
      ..clear()
      ..addAll(sourced);
    return (
      rejection: null,
      totals: totals,
      serverSubtotal: serverSubtotal,
      serverTotal: serverTotal,
    );
  }

  /// عميلُ البيع (ن-11): المُرسَل معرّفُه أو معرّفُه العالميّ كما كان؛ وبلا عميلٍ
  /// مسجَّل فالاسمُ المكتوب لمرّةٍ واحدة **لا يُنشئ عميلاً** (يُحفظ على الفاتورة
  /// المسدَّدة بالكامل وتُربط بـ«عميل نقدي»)، والإنشاءُ بطلبٍ صريحٍ فقط
  /// (`createCustomer: true`).
  Future<int?> _resolveSaleCustomer(Map<String, dynamic> data) {
    final adhocName = data['adhocCustomerName'] as String?;
    final hasRef = (parseIntNullable(data['customerId']) ?? 0) > 0 ||
        ((data['customerGlobalId'] as String?)?.isNotEmpty ?? false);
    return resolvePartyId(
      clientPartyId: parseIntNullable(data['customerId']),
      partyGlobalId: data['customerGlobalId'] as String?,
      isCustomer: true,
      fallbackName: hasRef || data['createCustomer'] == true ? adhocName : null,
    );
  }

  /// نصُّ الاسم/الهاتف لمرّةٍ واحدة بعد التعقيم، أو `null` إن فرغ (ن-11).
  String? _adhocText(Object? raw) {
    final s = CashTenderTag.scrub(raw is String ? raw : null)?.trim();
    return s == null || s.isEmpty ? null : s;
  }

  /// Ad-hoc customer info folded into the invoice notes (POS-4/POS-6).
  ///
  /// ⚠️ كلُّ نصٍّ من العميل يُعقَّم من شكل وسم «المستلَم/الباقي»؛ والوسمُ
  /// الموثوقُ [tender] (من سياق طلبٍ داخليّ) يُلحَق **أخيراً** وحدَه.
  String? _composeSaleNotes(Map<String, dynamic> data, {CashTenderTag? tender}) {
    final adhocName = CashTenderTag.scrub(data['adhocCustomerName'] as String?);
    final adhocPhone = CashTenderTag.scrub(data['adhocCustomerPhone'] as String?);
    final adhocNote = CashTenderTag.scrub(data['adhocCustomerNote'] as String?);
    final originalNotes = CashTenderTag.scrub(data['notes'] as String?);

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
    if (tender != null) notesParts.add(tender.encode());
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
