// =======================================================================
// SALES MUTATIONS DAO
// Extracted from sales_dao.dart — PIR Phase 3 God File Splitting
// Create/Update/Delete operations for sales invoices
// =======================================================================

part of '../database.dart';

/// Extension for Sales Invoice mutation operations (create, update, delete)
extension SalesMutationsDao on AppDatabase {
  /// Create a complete sales invoice with items
  Future<int> createSalesInvoice({
    String? invoiceNumber,
    int? customerId,
    required int warehouseId,
    required int userId,
    required double subtotal,
    required double discount,
    required double tax,
    required double total,
    required double paid,

    /// فرقُ تقريب الإجماليّ — `total - roundedTotal`، بإشارته.
    ///
    /// افتراضُه صفرٌ عمداً فكلُّ منادٍ قائمٍ يبقى على سلوكه حرفاً بحرف.
    double roundingAdjustment = 0,
    required String paymentMethod,
    bool isBooking = false,
    String? deliveryStatus,
    double deliveryFee = 0,
    int? deliveryCompanyId,
    int? deliveryCompanyPartyId, // #Phase2: المرج المالي لشركة التوصيل
    int? courierId,
    String? notes,
    required List<SalesInvoiceItemsCompanion> items,
    double? cashAmount,
    double? bankAmount,
    int? cashSafeId, // New
    int? bankSafeId,
    int? clickSafeId, // New
    double? clickAmount,
    String saleType = 'default',
    DateTime? invoiceDate,
    int? costCenterId, // مركز التكلفة من الفرع العميل
    int?
    branchId, // L3: direct branchId from client (or resolved from warehouse)
    String? platformOrderNumber, // #Phase4: External platform order ID
    // UUID-First (Phase 1): server-side callers can pass the client's
    // globalId through so client and server rows share identity.
    String? globalId,
    String? adhocCustomerName,
    String? adhocCustomerPhone,
    String? adhocCustomerNote,
    int? currencyId,
    double? exchangeRate,

    /// مصدرُ الفاتورة (§4): `desktop` | `m1_pos` | `cloud_rep`. `null` ⇒ `desktop`
    /// (كل ما عدا هاتف الكاشير والمندوب السحابي). يختمه المضيفُ لا العميل.
    String? source,

    /// يؤجّل قيدَ «Phase 8» لأن المنادي سيصدره بنفسه **بعد** أن يعرف تكلفةَ
    /// الخامات.
    ///
    /// ⚠️ ترتيبٌ لا يظهر إلا من المسار الكامل: `autoPostCashSale` يقرأ
    /// `sale_bom_consumptions` ليعرف تكلفةَ الصنف المركّب (تكلفتُه ليست على
    /// سطر الفاتورة — الصنفُ المركّب يحمل صفراً عادةً). لكن على مسار
    /// `SalesTransactionOrchestrator` لا تُكتب تلك الصفوف إلا في الخطوة ٤٫٥،
    /// أي **بعد** أن يكون هذا الـDAO قد أصدر القيدَ وعاد.
    ///
    /// فالقيدُ يخرج «مدين نقدية / دائن مبيعات» بلا تكلفةٍ إطلاقاً — متوازنٌ
    /// فلا يشتكي مدقّق، والخاماتُ خرجت من المخزن فعلاً. مقيس: تكلفةُ مبيعاتٍ
    /// صفرٌ بدل ٦٠ على بيعةِ ١٠٠ ⇒ هامشٌ ١٠٠٪ وربحٌ وهميّ بحجم التكلفة.
    /// ثم يأتي قيدُ المنسّق (ومعه التفصيل) فيصطدم بحارس الازدواج ويُهمَل.
    ///
    /// المنادون الآخرون (‏معالجُ الـAPI، الإيرادُ المؤجَّل، مسارا الإصلاح،
    /// التوصيل) لا يمرّرونها فيبقى سلوكُهم كما هو بالضبط.
    bool deferAutoPost = false,

    /// Allows the orchestrator's resolved branch/terminal shortage policy to
    /// authorize a tracked sale deduction before BOM depletion runs.
    bool allowNegativeStock = false,

    /// C2 (v183) — the invoice's chosen «حساب المبيعات». `null` ⇒ the mapped
    /// `'sales'` account, exactly as before. Written inside the insert
    /// transaction, before any JE (Phase 8 or the caller's) reads it.
    int? revenueAccountId,

    /// v185 — the rep + route the sale/return is stamped with. `null` ⇒
    /// resolved from [customerId]'s current route (walk-in ⇒ unstamped).
    /// A server writing a client's sale passes the client's stamp.
    RepStamp? repStamp,

    /// R2 (DEFECT-015): the caller WILL consume recipe components for this
    /// sale (applyAutoDepleteForSale in the same transaction), so a recipe item
    /// (`always_auto_deplete` BOM) must not ALSO deduct its own finished unit.
    /// Default false ⇒ every other caller keeps its behaviour (no consumption
    /// there, so the item must still deduct itself).
    bool recipeComponentsOnly = false,

    /// R2 mirror for a RETURN document linked to an original sale: products
    /// whose finished unit that sale never deducted (recipe, components-only)
    /// — a return must not restock a unit that never left. Default null.
    Set<int>? returnSkipStockProductIds,

    /// قيمةُ خصم نقاط الولاء (جزءٌ من [discount] قبل الضريبة). `> 0` ⇒ يُطبَّق
    /// الاستبدالُ **داخل هذه المعاملة** قبل القيد، وأيُّ رفضٍ يُسقط الفاتورة.
    double loyaltyRedeemValue = 0,

    /// REP-1: the cash is in the rep's custody safe [cashSafeId], not in a
    /// drawer: [userId] only posts the document, so his own drawer (SAFE-1)
    /// must not take it.
    bool cashOutsideDrawer = false,

    /// Whose permission may pass the credit limit: the session's user when the
    /// sale comes from a device ([userId] is only what its body says).
    int? creditActorId,
  }) async {
    final invoiceId = await transaction(() async {
      // Trial limit (invoices, sales+purchases together): returns never blocked.
      if (saleType != 'return') {
        await enforceTrialLimit(TrialLimitKind.invoices);
      }
      if (saleType == 'return' && returnOriginalIdFromNote(notes) == null) {
        await _enforceNoInvoiceReturnCap(items);
      }
      final meals = saleType == 'return'
          ? const <int>{}
          : await requireComboLines(items, globalId, at: invoiceDate); // ب6

      // Use client-provided date or current server time
      final effectiveInvoiceDate = invoiceDate ?? DateTime.now();

      // 0. Soft/Hard Period Closing Gating
      await accountingDao.validateFinancialPeriod(
        effectiveInvoiceDate,
        operation: 'فاتورة مبيعات',
      );

      // Generate invoice number if not provided.
      // Cluster 027 / Issue 5 — POS quick-returns must advance the SRET
      // counter, not the POS one. Without the saleType branch, returns
      // ate POS sequence numbers (gaps in printed receipts and zero
      // numbering on the returns side).
      final invNumber =
          invoiceNumber ??
          await generateInvoiceNumber(
            saleType == 'return' ? 'RET-' : 'Receipt',
          );
      debugPrint(
        '[SALE] invoiceNumber param: $invoiceNumber → generated: $invNumber',
      );

      final orderNum = await getNextDailyOrderNumber();

      // Calculate remaining (not stored, just for status determination)
      //
      // ⚠️ **وفرقُ التقريب يُطرَح — فهو ليس ديناً.** المقبوضُ مقرَّبٌ بينما
      // `total` حقيقيّ، فبلا هذا الطرح تُقرأ كلُّ فاتورةٍ قُرِّبت هبوطاً
      // `pending` إلى الأبد، ويُفتَح لها فرعُ الحدّ الائتمانيِّ أدناه، ويُضاف
      // فتاتُ التقريب إلى رصيد العميل في `_recordSalesReceipt`.
      // ح-5 (ج-2): فكّةُ النقد لا تدخل الفاتورةَ ولا الدرجَ ولا القيد.
      if (saleType != 'return') {
        final tender = settleSaleTender(
          total: total,
          paid: paid,
          roundingAdjustment: roundingAdjustment,
          paymentMethod: paymentMethod,
          cashAmount: cashAmount,
        );
        paid = tender.paid;
        cashAmount = tender.cashAmount;
      }
      var remaining = total - paid - roundingAdjustment;
      customerId = await walkInCustomerFor(customerId: customerId, saleType: saleType, isBooking: isBooking, remaining: remaining);

      // #Phase4 + 062 (D1-004): Enforce credit limit, with override path
      // for users holding overrideCreditLimit. Override is logged.
      // SR-1: a return never raises exposure — don't apply the credit-limit check to returns.
      if (saleType != 'return' && customerId != null && remaining > 0.01) {
        // Balance > 0 means they owe us. الدلالات والسياسة والتدقيق: credit_limit_guard.
        await enforceCreditLimit(
          this,
          partyId: customerId,
          newCredit: remaining,
          userId: creditActorId ?? userId,
          isSupplier: false,
          operation: 'فاتورة مبيعات',
        );
      }

      // PIR P1-04: Expiry date check — block sale of all-expired-batch products
      for (final item in items) {
        final product = await (select(
          products,
        )..where((p) => p.id.equals(item.productId.value))).getSingleOrNull();
        if (product != null && product.trackExpiry) {
          final now = DateTime.now();
          // Get all active batches for the product
          final activeBatches =
              await (select(productBatches)..where(
                    (b) =>
                        b.productId.equals(item.productId.value) &
                        b.status.equals('active') &
                        b.quantity.isBiggerThan(const Variable(0)),
                  ))
                  .get();

          if (activeBatches.isNotEmpty) {
            // Check if ALL batches are expired
            final hasValidBatch = activeBatches.any(
              (b) => b.expiryDate.isAfter(now),
            );
            if (!hasValidBatch) {
              throw Exception(
                'لا يمكن بيع المنتج "${product.name}" — '
                'جميع الدفعات منتهية الصلاحية. '
                'يرجى استلام دفعة جديدة أو مراجعة المخزون.',
              );
            }
          }
        }
      }

      // Use small tolerance (0.01) to handle floating-point rounding
      // differences between cart total (rounded) and recalculated total (raw).
      // Without this, cash-paid invoices can show as 'pending' due to
      // sub-cent discrepancies (e.g., total=10.004 vs paid=10.00).
      final status = isBooking
          ? 'booked'
          : (remaining <= 0.01 ? 'completed' : 'pending');

      // Insert invoice

      // Pre-validate FK references to give clear error messages
      final warehouse = await (select(
        warehouses,
      )..where((w) => w.id.equals(warehouseId))).getSingleOrNull();
      if (warehouse == null) {
        throw Exception(
          'المخزن غير موجود (warehouseId=$warehouseId). يرجى التأكد من إعدادات المخزن.',
        );
      }
      final branchId = warehouse.branchId;

      final user = await (select(
        users,
      )..where((u) => u.id.equals(userId))).getSingleOrNull();
      if (user == null) {
        throw Exception(
          'المستخدم غير موجود (userId=$userId). يرجى تسجيل الدخول مرة أخرى.',
        );
      }

      // Safe-resolve nullable FKs — auto-null if reference missing
      int? safeDeliveryCompanyId = deliveryCompanyId;
      int? safeCourierId = courierId;
      int? safeDeliveryPartyId = deliveryCompanyPartyId;

      if (safeDeliveryCompanyId != null) {
        final dc = await (select(
          deliveryCompanies,
        )..where((d) => d.id.equals(safeDeliveryCompanyId!))).getSingleOrNull();
        if (dc == null) {
          debugPrint(
            '[FK_FIX] deliveryCompanyId=$safeDeliveryCompanyId not found — setting to null',
          );
          safeDeliveryCompanyId = null;
        }
      }
      if (safeCourierId != null) {
        final courier = await (select(
          couriers,
        )..where((c) => c.id.equals(safeCourierId!))).getSingleOrNull();
        if (courier == null) {
          debugPrint(
            '[FK_FIX] courierId=$safeCourierId not found — setting to null',
          );
          safeCourierId = null;
        }
      }
      if (safeDeliveryPartyId != null) {
        final party = await (select(
          parties,
        )..where((p) => p.id.equals(safeDeliveryPartyId!))).getSingleOrNull();
        if (party == null) {
          debugPrint(
            '[FK_FIX] deliveryCompanyPartyId=$safeDeliveryPartyId not found — setting to null',
          );
          safeDeliveryPartyId = null;
        }
      }

      // L3: resolve branchId from warehouse if caller didn't supply one
      int? resolvedBranchId = branchId;
      if (resolvedBranchId == null) {
        await runNonFatal(this, 'sale warehouse branch lookup', () async {
          final wh = await (select(
            warehouses,
          )..where((w) => w.id.equals(warehouseId))).getSingleOrNull();
          resolvedBranchId = wh?.branchId;
        });
      }

      // v164 — الاستحقاقُ لقطةٌ تُكتَب مرّةً من مهلةِ الطرف وقتَ الإصدار.
      // و`null` تعني «بلا مهلة» فتُقرأ كتاريخ الإصدار.
      final dueAt = isKnownCashCustomer(customerId)
          ? null
          : await resolveInvoiceDueDate(
              partyId: customerId,
              invoiceDate: effectiveInvoiceDate,
            );

      final invoiceId = await into(salesInvoices).insert(
        SalesInvoicesCompanion.insert(
          invoiceNumber: invNumber,
          customerId: Value(customerId),
          dueDate: Value(dueAt),
          warehouseId: warehouseId,
          branchId: Value(resolvedBranchId),
          userId: userId,
          invoiceDate: effectiveInvoiceDate,
          subtotal: Value(subtotal),
          discount: Value(discount),
          tax: Value(tax),
          total: Value(total),
          paid: Value(paid),
          currencyId: Value(currencyId),
          exchangeRate: Value(exchangeRate),
          // v175 — لا تخصيصاتِ دفعاتٍ لفاتورةٍ تُولَد الآن، فالقاعدةُ هي
          // المسدَّدُ كلُّه. راجع `paidUnallocated` في تعريف الجدول.
          paidUnallocated: Value(paid),
          roundingAdjustment: Value(roundingAdjustment),
          cashPaid: Value(cashAmount ?? 0),
          bankPaid: Value(bankAmount ?? 0),
          clickPaid: Value(clickAmount ?? 0),
          paymentMethod: Value(paymentMethod),
          status: Value(status),
          deliveryStatus: Value(deliveryStatus),
          deliveryFee: Value(deliveryFee),
          deliveryCompanyId: Value(safeDeliveryCompanyId),
          deliveryCompanyPartyId: Value(safeDeliveryPartyId), // #Phase2
          courierId: Value(safeCourierId),
          orderNumber: Value(orderNum), // #Phase2
          platformOrderNumber: Value(platformOrderNumber), // #Phase4
          notes: Value(notes),
          adhocCustomerName: Value(adhocCustomerName),
          adhocCustomerPhone: Value(adhocCustomerPhone),
          adhocCustomerNote: Value(adhocCustomerNote),
          saleType: Value(saleType),
          source: Value(source ?? 'desktop'),
          costCenterId: Value(costCenterId), // مركز التكلفة من الفرع
          // UUID-First (Phase 1): use the caller-supplied globalId (when the
          // server receives a client invoice, this is the client's UUID),
          // otherwise mint a fresh one so every invoice has a stable id.
          globalId: Value(
            (globalId != null && globalId.isNotEmpty)
                ? globalId
                : UuidV7.generate(),
          ),
        ),
      );
      if (revenueAccountId != null) {
        await setSalesInvoiceRevenueAccountId(invoiceId, revenueAccountId);
      }
      if (saleType == 'return') {
        await stampReturnOriginalInvoice(invoiceId, notes);
        if (repStamp?.isEmpty ?? true) await stampReturnRepFromOriginal(invoiceId);
      }
      // v185 — المندوبُ والمسارُ يُختَمان لحظةَ الإنشاء.
      await stampDocumentRep(
        'sales_invoices',
        invoiceId,
        isKnownCashCustomer(customerId) ? null : customerId, // لا مسارَ للنقدي
        explicit: repStamp,
      );
      // J4 — بيعُ «عميل نقدي» بلا مسار: المندوبُ من ربط المستخدم بموظفه.
      await stampSalesInvoiceRepFromUser(invoiceId, customerId, userId);
      // Insert items and update stock
      for (final (index, item) in items.indexed) {
        // PIR Phase 0: Auto-populate costPrice from product's current WAC
        // GAP-P2-FIX-10: Auto-populate taxRate and taxAmount from product card
        final productId = item.productId.value;
        final product = await getProductById(productId);
        // B3: the product-card fallback honours «معفى» via the shared rule
        // (no company default on this path — as before).
        final effectiveTaxRate = item.taxRate.present
            ? item.taxRate.value
            : effectiveItemTaxRate(
                rate: product?.taxRate ?? 0.0,
                exempt:
                    product != null &&
                    (await getTaxExemptProductIds([productId])).isNotEmpty,
                companyDefault: 0,
              );
        final lineTotal =
            (item.unitPrice.present ? item.unitPrice.value : 0.0) *
            (item.quantity.present ? item.quantity.value : 1.0);
        final effectiveTaxAmount = item.taxAmount.present
            ? item.taxAmount.value
            : lineTotal * (effectiveTaxRate / 100.0);
        // هويّةُ السطر مشتقّةٌ من هويّة الفاتورة (`saleLineGlobalId`)، فتتطابق على
        // الجهاز والرئيسي؛ وبلا هويّةٍ من المنادي تُولَّد.
        final hasLineGid =
            item.globalId.present && (item.globalId.value?.isNotEmpty ?? false);
        // Cost resolution (IAS 2): line cost → product cost → purchase
        // average (SaleCostResolver) → else `zero_cost_policy`: block throws
        // CostRequiredException (UI asks for a provisional cost and retries
        // with item.costPrice, recorded below); warn logs; allow is silent.
        // Returns reverse the snapshot, services legitimately cost 0.
        var effectiveCostPrice = item.costPrice.present
            ? item.costPrice.value
            : (product?.costPrice ?? 0);
        if (meals.contains(index)) effectiveCostPrice = 0; // على مكوّناتها
        if (saleType != 'return' && product != null && product.trackInventory) {
          final costs = SaleCostResolver(this);
          if (effectiveCostPrice <= 0) {
            effectiveCostPrice = (await costs.resolve(
              productId: productId,
              productCost: 0,
            )).cost;
          } else if (product.costPrice <= 0) {
            await costs.recordProvisionalCost(productId, effectiveCostPrice);
          }
          if (effectiveCostPrice <= 0) {
            final policy = await costs.policy();
            if (policy == 'block') {
              // تسوية جردية بتكلفة تُحدّث متوسط المستودع لا cost_price: تكفي
              // لفكّ المنع (كحارس الصفر في CostBasisResolver).
              effectiveCostPrice =
                  await costs.warehouseAverageCost(productId, warehouseId);
              if (effectiveCostPrice <= 0) {
                throw CostRequiredException(productId, product.name);
              }
            } else if (policy == 'warn') {
              await DiagnosticLogger.logZeroCostSale(
                invoiceId: invoiceId,
                invoiceNumber: invNumber,
                productId: product.id,
                quantity:
                    (item.quantity.present ? item.quantity.value : 1.0) *
                    (item.quantityInBase.present
                        ? item.quantityInBase.value
                        : 1.0),
              );
            }
          }
        }
        if (saleType == 'return' &&
            !item.costPrice.present &&
            product != null &&
            product.trackInventory) {
          effectiveCostPrice = product.costPrice;
        }
        final itemWithCost = item.copyWith(
          invoiceId: Value(invoiceId),
          costPrice: Value(effectiveCostPrice),
          taxRate: Value(effectiveTaxRate),
          taxAmount: Value(effectiveTaxAmount),
          globalId: hasLineGid
              ? item.globalId
              : Value(globalId != null && globalId.isNotEmpty
                    ? saleLineGlobalId(globalId, index)
                    : UuidV7.generate()),
        );
        await into(salesInvoiceItems).insert(itemWithCost);
        await moveLineAddOns(itemWithCost, invoiceId: invoiceId, saleType: saleType, allowNegative: allowNegativeStock); // ب4

        // Update product stock (UOM: multiply by quantityInBase for base-unit accuracy)
        final quantity = item.quantity.value;
        final qtyInBase = item.quantityInBase.present
            ? item.quantityInBase.value
            : 1.0;
        final stockQty = quantity * qtyInBase;
        if (product != null &&
            product.trackInventory &&
            !(saleType == 'return'
                ? (returnSkipStockProductIds?.contains(productId) ?? false)
                : recipeComponentsOnly &&
                    await isRecipeComponentsOnly(productId))) {
          if (saleType == 'return') {
            // Quick POS return. OWNER DECISION: a sales return NEVER touches
            // the product's average cost (products.cost_price) â€” it restores
            // the quantity; the movement/JE carry the line's cost snapshot
            // only. (Was: blended the returned units into the WAC.)
            // An explicit snapshot, including zero, stays frozen on return.
            final returnCost = effectiveCostPrice;
            await adjustStock(
              productId: productId,
              warehouseId: warehouseId,
              quantity: stockQty,
              type: 'return',
              referenceType: 'sales_invoice',
              referenceId: invoiceId,
              unitCost: returnCost,
              notes: 'صنف مرتجع فاتورة #$invNumber',
            );
          } else {
            await adjustStock(
              productId: productId,
              warehouseId: warehouseId,
              quantity: -stockQty,
              type: 'sale',
              referenceType: 'sales_invoice',
              referenceId: invoiceId,
              notes: 'مبيعات فاتورة #$invNumber',
              allowNegativeSale: allowNegativeStock,
            );
          }
        }
      }

      var returnShortfall = 0.0;
      if (saleType == 'return') {
        returnShortfall = await settleCreatedReturnLoyalty(invoiceId);
        final refund = (await (select(salesInvoices)
            ..where((i) => i.id.equals(invoiceId))).getSingle());
        paid = refund.paid;
        cashAmount = refund.cashPaid;
        bankAmount = refund.bankPaid;
        remaining = total - paid - roundingAdjustment - returnShortfall;
      }

      // Update customer balance if on credit
      // SR-1: a sale increases what the customer owes; a return credits
      // (reduces) it. This mirrors the GL (autoPostSalesReturn credits AR
      // by arRefund — see accounting_autopost_dao.dart) and the standalone
      // returns path (returns_repository_impl.dart adjustPartyBalance(-...)).
      // Without the sign flip, a credit-sale return INCREASED the customer's
      // debt instead of reducing it, diverging parties.balance from the GL.
      // MONEY-1: البطاقةُ تحمل ما يحمله سطرُ الذمّة في القيد إلى الفلس، و«عميل
      // نقدي» كغيره: نقصُ القبض ببضعة فلوسٍ يُقيَّد على حسابه الفرعيّ، والمرتجعُ
      // والإلغاءُ والتعديلُ تعكسه عن بطاقته.
      final partyDue = FinancialUtils.writerRound(remaining);
      if (customerId != null && partyDue > 0) {
        await adjustPartyBalance(
          customerId!,
          saleType == 'return' ? -partyDue : partyDue,
        );
      }
      // Historical AR drift is detected by getPartyBalanceMismatches;
      // never rewrite old balances as part of a new return.

      // #Phase2: Record delivery company debt if selected
      // Usually, for companies like Talabat/Careem, the total amount (net + fee) is debt on them
      // SR-1 audit note: no current caller threads `deliveryCompanyPartyId`
      // into createSalesInvoice() (grepped repo-wide — always null today),
      // so this branch is presently dead code and NOT fixed here (under-reach
      // per SR-1 scope). If it is ever wired up for return flows, apply the
      // same saleType=='return' sign flip used above for customerId, or this
      // will inflate the delivery party's debt on a return exactly like SR-1.
      if (safeDeliveryPartyId != null) {
        await adjustPartyBalance(safeDeliveryPartyId, total - paid);
      }

      if (paid != 0) {
        final amountToRecord = saleType == 'return' ? -paid.abs() : paid.abs();
        if ((paymentMethod == 'multiple' || paymentMethod == 'mixed') &&
            cashAmount != null &&
            bankAmount != null) {
          if (cashAmount != 0) {
            final cashRec = saleType == 'return'
                ? -cashAmount!.abs()
                : cashAmount!.abs();
            await _recordSalesReceipt(
              invoiceId,
              cashRec,
              'cash',
              userId: userId,
              specificSafeId: cashSafeId,
              cashOutsideDrawer: cashOutsideDrawer,
              warehouseId: warehouseId,
              customerId: customerId,
              paymentRate: exchangeRate,
              foreignAmount:
                  currencyId != null && exchangeRate != null && exchangeRate > 0
                  ? cashRec.abs() / exchangeRate
                  : null,
            );
          }
          if (bankAmount != 0) {
            final bankRec = saleType == 'return'
                ? -bankAmount!.abs()
                : bankAmount!.abs();
            await _recordSalesReceipt(
              invoiceId,
              bankRec,
              'bank',
              userId: userId,
              specificSafeId: bankSafeId,
              warehouseId: warehouseId,
              customerId: customerId,
              paymentRate: exchangeRate,
              foreignAmount:
                  currencyId != null && exchangeRate != null && exchangeRate > 0
                  ? bankRec.abs() / exchangeRate
                  : null,
            );
          }
          if (clickAmount != null && clickAmount != 0) {
            final clickRec = saleType == 'return'
                ? -clickAmount.abs()
                : clickAmount.abs();
            await _recordSalesReceipt(
              invoiceId,
              clickRec,
              'click',
              userId: userId,
              specificSafeId: clickSafeId,
              warehouseId: warehouseId,
              customerId: customerId,
              paymentRate: exchangeRate,
              foreignAmount:
                  currencyId != null && exchangeRate != null && exchangeRate > 0
                  ? clickRec.abs() / exchangeRate
                  : null,
            );
          }
        } else {
          // Single payment method
          final isBankMethod =
              paymentMethod == 'transfer' ||
              paymentMethod == 'card' ||
              paymentMethod == 'bank';
          await _recordSalesReceipt(
            invoiceId,
            amountToRecord,
            paymentMethod,
            paymentRate: exchangeRate,
            foreignAmount:
                currencyId != null && exchangeRate != null && exchangeRate > 0
                ? amountToRecord.abs() / exchangeRate
                : null,
            userId: userId,
            specificSafeId: isBankMethod
                ? bankSafeId
                : (paymentMethod == 'click'
                      ? clickSafeId
                      : (paymentMethod == 'cash' ? cashSafeId : null)),
            cashOutsideDrawer: cashOutsideDrawer,
            warehouseId: warehouseId,
            customerId: customerId,
          );
        }
      }

      // Phase 7: (Removed redundant outbox queuing since submitSale handles offline Syncing)
      await resignSalesInvoice(invoiceId);

      // استبدالُ نقاط الولاء — ذرّيٌّ مع الفاتورة وقبل القيد (يقرأه المحرّك).
      if (loyaltyRedeemValue > 0 && saleType != 'return') {
        await applyLoyaltyRedeem(
          invoiceId: invoiceId,
          customerId: customerId,
          value: loyaltyRedeemValue,
          invoiceGlobalId: globalId,
        );
      }

      // Phase 8 (R5 / DEFECT-019): the journal entry is written INSIDE the invoice
      // transaction and any failure PROPAGATES, so invoice, stock movements, safe
      // movements, journal entry and consumption rows commit or roll back together.
      // autoPostCashSale/autoPostCreditSale/createJournalEntry call transaction()
      // themselves; nested, that is a SAVEPOINT on the same connection (verified by
      // test/qa_e2e/tx_semantics_test.dart) - no deadlock, no SQLite 517. The entry
      // is NOT swallowed and NOT retried after COMMIT: an accounting failure must
      // fail the sale (accounting_post_failed), never leave an unposted invoice.
      // The hasAutoPostEntry dedup guard keeps the posting idempotent.
      if (!deferAutoPost) {
        await guardAccountingPost(
          saleType == 'return' ? 'sales_return' : 'sale',
          () async {
        final sale = await getSalesInvoiceById(invoiceId);
        if (sale == null) {
          throw StateError('invoice #$invoiceId not found after insert');
        }
        if (saleType == 'return') {
          final cashRefund = (paymentMethod == 'cash')
              ? paid
              : ((paymentMethod == 'multiple' || paymentMethod == 'mixed')
                    ? (cashAmount ?? 0)
                    : 0.0);
          final bankRefund = (isBankPaymentMethod(paymentMethod))
              ? paid
              : ((paymentMethod == 'multiple' || paymentMethod == 'mixed')
                    ? (bankAmount ?? 0)
                    : 0.0);
          // P-0 (v4§8-و): ساق كليك — كانت مفقودة فيختلّ القيد (مدين ≠ دائن).
          final clickRefund = (paymentMethod == 'click')
              ? paid
              : ((paymentMethod == 'multiple' || paymentMethod == 'mixed')
                    ? (clickAmount ?? 0)
                    : 0.0);
          // ث-1: سطرُ الذمّة = ما حملته البطاقة (بعد فرق التقريب).
          final arRefund = partyDue.clamp(0.0, double.infinity);
          final cogsAmount = items.fold<double>(
            0.0,
            (s, i) =>
                s +
                (i.costPrice.present ? i.costPrice.value : 0.0) *
                    (i.quantity.present ? i.quantity.value : 0.0) *
                    (i.quantityInBase.present ? i.quantityInBase.value : 1.0),
          );
          await autoPostSalesReturn(
            originalInvoice: sale,
            returnAmount: total,
            cogsAmount: cogsAmount,
            // DEFECT-096 (B): each item type's own inventory account.
            cogsByPurpose: await costByInventoryPurpose([
              for (final i in items)
                (
                  productId: i.productId.value,
                  cost: (i.costPrice.present ? i.costPrice.value : 0.0) *
                      (i.quantity.present ? i.quantity.value : 0.0) *
                      (i.quantityInBase.present ? i.quantityInBase.value : 1.0),
                ),
            ]),
            cashRefund: cashRefund,
            bankRefund: bankRefund,
            clickRefund: clickRefund,
            arRefund: arRefund,
            loyaltyShortfallValue: returnShortfall,
            vatAmount: tax,
            costCenterId: costCenterId,
          );
        } else {
          // credit when nothing was paid, else cash/bank/click/mixed.
          await dispatchSaleAutoPost(sale);
        }
          },
        );
      }

      if (saleType != 'return') {
        await awardLoyaltyForSale(invoiceId: invoiceId, customerId: customerId,
            total: total, invoiceGlobalId: globalId);
      }
      return invoiceId;
    });

    // Phase 8.5: Submit for approval if a workflow applies (non-fatal)
    if (saleType != 'return') {
      await requestSaleApprovalNonFatal(
          invoiceId: invoiceId, total: total, userId: userId);
    }

    return invoiceId;
  }

  /// Insert sales invoice WITHOUT stock deduction.
  /// Used by client dual-write: server already handles stock, client just caches for local visibility.
  Future<int> insertSalesInvoiceWithoutStock({
    required SalesInvoicesCompanion invoice,
    required List<SalesInvoiceItemsCompanion> items,
  }) async {
    return transaction(() async {
      final isNoInvoiceReturn =
          invoice.saleType.present && invoice.saleType.value == 'return' &&
              returnOriginalIdFromNote(
                    invoice.notes.present ? invoice.notes.value : null,
                  ) ==
                  null;
      if (isNoInvoiceReturn) await _enforceNoInvoiceReturnCap(items);
      final id = await into(salesInvoices).insertOnConflictUpdate(invoice);
      final gid = invoice.globalId.present ? invoice.globalId.value : null;
      for (final (index, item) in items.indexed) {
        await into(salesInvoiceItems).insertOnConflictUpdate(item.copyWith(
          invoiceId: Value(id),
          globalId: gid == null || item.globalId.present
              ? item.globalId
              : Value(saleLineGlobalId(gid, index)),
        ));
      }
      await resignSalesInvoice(id);
      return id;
    });
  }

  /// Record sales receipt in treasury
  Future<void> _recordSalesReceipt(
    int invoiceId,
    double amount,
    String paymentMethod, {
    int? userId,
    int? specificSafeId, // Override: use this safe instead of default
    int?
    warehouseId, // Branch-aware safe resolution: prefer branch safe over system default
    int? customerId, // P1-6: link safe transaction to party for traceability
    double? paymentRate,
    double? foreignAmount,
    bool cashOutsideDrawer = false,
  }) async {
    final isNegative = amount < 0;
    final absAmount = amount.abs();

    // Map payment method to safe type.
    // 'bank' covers all non-cash electronic payments (card, visa, transfer, etc.)
    const bankMethods = {
      'bank',
      'card',
      'transfer',
      'visa',
      'mastercard',
      'amex',
      'mada',
      'stcpay',
    };
    final safeType = paymentMethod == 'click'
        ? 'click'
        : bankMethods.contains(paymentMethod)
        ? 'bank'
        : 'cash';

    // سُلَّمُ الاختيار (P1/P2/P3) مشتركٌ الآن مع مسار المرتجع — انظر
    // `resolveSafeForOperation` في treasury_dao. لا `preferredBranchId` هنا:
    // البيعةُ تشتقّ فرعَها من مخزنها كما كانت دائماً، فسلوكُها محفوظٌ حرفيّاً.
    // SAFE-1: نقدُ من له صندوقٌ مخصَّص يقع عليه دائماً (قبضاً ومرتجعاً)، ولو سمّى
    // الجهازُ أو العميلُ صندوقاً آخر — البيعةُ لا تُرفض لأجل إعداد جهاز.
    // إلا نقدَ المندوب في عهدته ([cashOutsideDrawer]): صاحبُ الحساب يرحّله وحسب.
    final own = safeType == 'cash' && !cashOutsideDrawer
        ? await userCashDrawer(userId)
        : null;
    final targetSafe = await resolveSafeForOperation(
      safeType: safeType,
      warehouseId: warehouseId,
      specificSafeId: own?.id ?? specificSafeId,
      operationLabel: 'invoice #$invoiceId/$paymentMethod',
      noSafeMessage:
          'لا توجد خزنة ${safeType == 'cash' ? 'نقدية' : safeType} صالحة '
          'لتسجيل المتحصَّل. اضبط الخزائن من الإعدادات ← الخزينة قبل البيع '
          '(الفاتورة لم تُحفظ).',
    );

    final newBalance = targetSafe.balance + amount; // negative if return
    // allow-bare-generateInvoiceNumber: _recordSalesReceipt is a private
    // helper called only from createSalesInvoice (lines 349, 358, 367, 377),
    // which wraps in transaction() at line 50.
    final voucherNumber = await generateInvoiceNumber(isNegative ? 'PV' : 'RV');

    // Deterministic UUID — prevents duplicate safe transactions when the
    // same sale is submitted via multiple paths (POS + server sync).
    // Format: safe_txn:sales_invoice:<invoiceId>:<safeId>:<safeType>
    final invoice = await (select(
      salesInvoices,
    )..where((i) => i.id.equals(invoiceId))).getSingle();
    final invoiceIdentity = invoice.globalId ?? 'id:$invoiceId';
    final txnGlobalId = const Uuid().v5(
      Uuid.NAMESPACE_URL,
      'safe_txn:sales_invoice:$invoiceIdentity:${targetSafe.id}:$safeType',
    );

    await (into(safeTransactions).insertOnConflictUpdate(
      SafeTransactionsCompanion.insert(
        voucherNumber: voucherNumber,
        safeId: targetSafe.id,
        transactionType: isNegative ? 'payment' : 'receipt',
        category: isNegative ? 'return' : 'sales',
        amount: absAmount,
        balanceAfter: newBalance,
        referenceType: const Value('sales_invoice'),
        referenceId: Value(invoiceId),
        userId: Value(userId),
        partyId: Value(customerId),
        globalId: Value(txnGlobalId),
        currencyId: Value(invoice.currencyId),
        exchangeRate: Value(paymentRate),
        foreignAmount: Value(foreignAmount),
      ),
    ));

    if (paymentRate != null && foreignAmount != null) {
      final bookingRate = invoice.exchangeRate;
      if (invoice.currencyId != null &&
          bookingRate != null &&
          bookingRate > 0) {
        await _postRealizedFxDifference(
          invoiceType: 'sales',
          invoiceId: invoiceId,
          transactionId: txnGlobalId,
          foreignAmount: foreignAmount,
          bookingRate: bookingRate,
          settlementRate: paymentRate,
          partyId: customerId,
          entryDate: DateTime.now(),
        );
      }
    }

    // H15 · `adjustSafeBalance` لا `updateSafeBalance`: الثاني كتابةٌ مطلقة
    // بعد قراءة (`safe.balance + amount`) — وهو سباقُ «التحديث الضائع» تحت
    // عزل PostgreSQL الافتراضيّ Read-Committed: بيعتان متزامنتان بـ١٠٠ على
    // نفس الخزنة تنزلان +١٠٠ لا +٢٠٠. الأول يُجري الحسابَ في SQL نفسِه.
    // `newBalance` يبقى لـ`balanceAfter` — وهو لقطةٌ بطبيعتها.
    // (‏الوثيقةُ على `updateSafeBalance` تنصّ على هذا صراحةً: Spec 069/D5-003.)
    await adjustSafeBalance(targetSafe.id, amount);
  }

  // ═══════════════════════════════════════════════════════════════════════
  // SALES REPORTS — See sales_analytics_dao.dart
  // ═══════════════════════════════════════════════════════════════════════

  Future<int> _reverseActiveSaleEntriesForEdit(
    int invoiceId,
    String descriptionPrefix,
  ) async {
    final entries =
        await (select(journalEntries)..where(
              (e) =>
                  (e.referenceType.equals('sales_invoice') |
                      e.referenceType.equals('sale') |
                      e.referenceType.equals('cash_sale') |
                      e.referenceType.equals('credit_sale')) &
                  e.referenceId.equals(invoiceId) &
                  e.isPosted.equals(true) &
                  e.isDeleted.equals(false),
            ))
            .get();
    var reversalCount = 0;
    for (final entry in entries) {
      final reversal =
          await (select(journalEntries)
                ..where(
                  (e) =>
                      e.referenceType.equals('reversal') &
                      e.referenceId.equals(entry.id) &
                      e.isPosted.equals(true) &
                      e.isDeleted.equals(false),
                )
                ..limit(1))
              .getSingleOrNull();
      if (reversal != null) {
        reversalCount++;
        continue;
      }
      await reverseJournalEntryById(
        entryId: entry.id,
        descriptionPrefix: descriptionPrefix,
      );
      reversalCount++;
    }
    return reversalCount;
  }

  /// تصحيح طريقة دفع فاتورة **صادرة** — الاستثناء الوحيد من قفل الفاتورة
  /// (و-2؛ `.agents/qa/schema_201_spec_v2.md` أ-3). نقلٌ بين وسائل القبض
  /// فقط: مجموع السيقان = `paid` الأصلي، فلا قبضَ جديدَ يُنشأ ولا يُحذف.
  ///
  /// الشروط (كلها قبل أي كتابة، والفشلُ يُرجِّع المعاملةَ كلَّها):
  ///   • صلاحية `sales_invoice_correct_payment` للفاعل [userId] (بلا موافقة بديلة).
  ///   • [reason] إلزامي، ويُسجَّل في `field_audit_logs`.
  ///   • لا `credit`/`credit_balance` مصدراً ولا هدفاً (تحويل ذمّة لا تصحيحُ وسيلة).
  ///   • الخزنةُ الأصليةُ للساق (من حركة بيع الفاتورة) لا الافتراضية، وإن لم
  ///     توجد فخزنةُ الفرع ثم الافتراضية، وغيابُها **يرفض بخطأ صريح** — لا تخطٍّ صامت.
  ///   • سيقانُ `mixed`: [newCashAmount]/[newBankAmount]/[newClickAmount].
  ///   • قرار المحاسب 2026-11-28 م6: **قيدُ تسوية واحد** (`sales_invoice_payment_correction`)
  ///     بحسابَي الخزنتين بتاريخ التصحيح، بلا عكسٍ لقيد البيع ولا إعادة ترحيل؛
  ///     والفترةُ تُفحص بتاريخ اليوم لا بتاريخ الفاتورة.
  Future<void> updateSalesInvoicePayment(
    int invoiceId,
    String newPaymentMethod,
    String? notes, {
    double? newCashAmount,
    double? newBankAmount,
    double? newClickAmount,
    String? reason,
    int? userId,
  }) async {
    final why = (reason ?? '').trim();
    if (why.isEmpty) {
      throw StateError('سبب تصحيح طريقة الدفع إلزامي.');
    }
    await permissionEnforcer.requireCode(
      userId: userId,
      code: PermissionCodes.salesInvoiceCorrectPayment,
      what: 'تصحيح طريقة دفع فاتورة',
      allowApproval: false,
    );
    return transaction(() async {
      final invoice = await (select(
        salesInvoices,
      )..where((i) => i.id.equals(invoiceId))).getSingleOrNull();
      if (invoice == null) throw StateError('الفاتورة غير موجودة.');
      if (invoice.status == 'voided' || invoice.saleType == 'return') {
        throw StateError('لا يُصحَّح الدفع لفاتورة ملغاة أو لمستند مرتجع.');
      }
      // م6: التسوية في فترة مفتوحة — الفحصُ بتاريخ التصحيح (اليوم) لا بتاريخ
      // الفاتورة، فتُصحَّح فاتورةُ شهرٍ مقفل ما دام اليومُ مفتوحاً.
      await accountingDao.validateFinancialPeriod(
        DateTime.now(),
        operation: 'تصحيح طريقة دفع فاتورة مبيعات',
      );

      const credit = {'credit', 'credit_balance'};
      const singles = {'cash', 'card', 'bank', 'transfer', 'click'};
      final paid = invoice.paid;
      if (paid <= 0.005) {
        throw StateError('لا مبلغ مدفوع على الفاتورة فلا طريقة دفع تُصحَّح.');
      }
      if (credit.contains(invoice.paymentMethod) ||
          credit.contains(newPaymentMethod)) {
        throw StateError('لا يجوز التصحيح من أو إلى «آجل/رصيد دائن».');
      }
      final isMixed = newPaymentMethod == 'mixed' || newPaymentMethod == 'multiple';
      if (!isMixed && !singles.contains(newPaymentMethod)) {
        throw StateError('طريقة دفع غير معروفة: $newPaymentMethod');
      }

      final old = SalesPaymentCalculator.extractOldDistribution(
        paymentMethod: invoice.paymentMethod,
        totalPaid: paid,
        cashPaid: invoice.cashPaid,
        bankPaid: invoice.bankPaid,
        clickPaid: invoice.clickPaid,
      );
      final target = isMixed
          ? PaymentDistribution(
              cash: newCashAmount ?? 0,
              bank: newBankAmount ?? 0,
              click: newClickAmount ?? 0,
            )
          : switch (SalesPaymentCalculator.getSafeType(newPaymentMethod)) {
              'click' => PaymentDistribution(click: paid),
              'bank' => PaymentDistribution(bank: paid),
              _ => PaymentDistribution(cash: paid),
            };
      if (target.cash < 0 || target.bank < 0 || target.click < 0) {
        throw StateError('مبالغ السيقان لا تكون سالبة.');
      }
      if ((target.cash + target.bank + target.click - paid).abs() > 0.005) {
        throw StateError(
          'مجموع السيقان يجب أن يساوي المدفوع الأصلي (${paid.toStringAsFixed(3)}) '
          'ولا يتغير إجمالي المدفوع.',
        );
      }
      final legs = <(String, double, double)>[
        ('cash', old.cash, target.cash),
        ('bank', old.bank, target.bank),
        ('click', old.click, target.click),
      ];
      if (legs.every((l) => (l.$3 - l.$2).abs() <= 0.005) &&
          invoice.paymentMethod == newPaymentMethod) {
        throw StateError('لا تغيير في طريقة الدفع.');
      }

      // السيقان تُحسم خزنتُها **كلُّها قبل** أي كتابة — فغيابُ خزنةٍ يرفض كاملاً.
      final moves = <(String, Safe, double)>[];
      for (final (type, before, after) in legs) {
        final diff = after - before;
        if (diff.abs() <= 0.005) continue;
        final originalSafe = await (select(safes).join([
          innerJoin(
            safeTransactions,
            safeTransactions.safeId.equalsExp(safes.id),
          ),
        ])..where(
              safeTransactions.referenceType.equals('sales_invoice') &
                  safeTransactions.referenceId.equals(invoiceId) &
                  safeTransactions.category.equals('sales') &
                  safes.safeType.equals(type) &
                  safes.isActive.equals(true),
            )..limit(1)).map((r) => r.readTable(safes)).getSingleOrNull();
        final safe = await resolveSafeForOperation(
          safeType: type,
          specificSafeId: originalSafe?.id ??
              (type == 'cash' ? (await userCashDrawer(userId))?.id : null),
          warehouseId: invoice.warehouseId,
          operationLabel: 'payment-correction #$invoiceId/$type',
          noSafeMessage:
              'لا توجد خزنة ${type == 'cash' ? 'نقدية' : type} صالحة لنقل '
              'المبلغ إليها أو منها؛ لم يُصحَّح الدفع.',
        );
        // SAFE-1: لا يصحّح الملتزمُ بصندوقه نقداً في صندوق غيره.
        await cashMovementSafe(userId: userId, safeId: safe.id);
        moves.add((type, safe, diff));
      }

      for (final (type, safe, diff) in moves) {
        final fresh = await getSafeById(safe.id) ?? safe;
        await into(safeTransactions).insert(
          SafeTransactionsCompanion.insert(
            voucherNumber: await generateInvoiceNumber(diff > 0 ? 'RV' : 'PV'),
            safeId: safe.id,
            transactionType: diff > 0 ? 'receipt' : 'payment',
            category: 'payment_adjustment',
            amount: diff.abs(),
            balanceAfter: fresh.balance + diff,
            referenceType: const Value('sales_invoice'),
            referenceId: Value(invoiceId),
            userId: Value(userId),
            description: Value(
              'تصحيح وسيلة الدفع من ${invoice.paymentMethod} إلى '
              '$newPaymentMethod ($type) — $why',
            ),
          ),
        );
        await adjustSafeBalance(safe.id, diff); // H15
      }

      await (update(salesInvoices)..where((i) => i.id.equals(invoiceId))).write(
        SalesInvoicesCompanion(
          paymentMethod: Value(newPaymentMethod),
          cashPaid: Value(target.cash),
          bankPaid: Value(target.bank),
          clickPaid: Value(target.click),
          notes: notes == null ? const Value.absent() : Value(notes),
        ),
      );
      // البصمةُ تضمّ paymentMethod فتُعاد توقيعاً بعد تغيير الأعمدة.
      await resignSalesInvoice(invoiceId);

      final actor = await (select(
        users,
      )..where((u) => u.id.equals(userId!))).getSingleOrNull();
      String fmt(double v) => v.toStringAsFixed(3);
      await logBatchFieldChanges(
        entityType: 'sales_invoice',
        entityId: invoiceId,
        changedBy: userId!,
        changedByName: actor?.username ?? 'user#$userId',
        transactionId: UuidV7.generate(),
        changeReason: why,
        changes: [
          FieldChange(
            fieldName: 'طريقة الدفع',
            fieldKey: 'payment_method',
            oldValue: invoice.paymentMethod,
            newValue: newPaymentMethod,
          ),
          for (final (type, before, after) in legs)
            if ((after - before).abs() > 0.005)
              FieldChange(
                fieldName: 'المدفوع $type',
                fieldKey: '${type}_paid',
                oldValue: fmt(before),
                newValue: fmt(after),
              ),
        ],
      );

      // م6: قيدُ تسوية واحد بين حسابَي الدفع بتاريخ التصحيح — لا عكسَ لقيد
      // البيع ولا إعادةَ ترحيل (فالقيمةُ والأصنافُ والضريبةُ والمخزونُ لا تُمَسّ).
      await postSalesPaymentCorrectionEntry(
        this,
        invoice: invoice,
        moves: moves,
        fromMethod: invoice.paymentMethod,
        toMethod: newPaymentMethod,
        reason: why,
        userId: userId,
      );
    });
  }

  /// Get sales invoice items with their product data (for details dialog)
  /// [product] is nullable: a line whose product row is gone must still be
  /// returned, otherwise the dialog shows a total its lines don't explain.
  Future<List<({SalesInvoiceItem item, Product? product})>>
  getSalesInvoiceItemsWithProduct(int invoiceId) async {
    final items = await getSalesInvoiceItems(invoiceId);
    final result = <({SalesInvoiceItem item, Product? product})>[];
    for (final item in items) {
      result.add((item: item, product: await getProductById(item.productId)));
    }
    return result;
  }

  /// Update delivery status for a sales invoice.
  /// When status changes to 'delivered', triggers reversal of deferred revenue
  /// entry and creation of the proper sales revenue journal entry (GAP-22).
  Future<void> updateSalesDeliveryStatus(
    int invoiceId,
    String newStatus,
  ) async {
    final oldInvoice = await getSalesInvoiceById(invoiceId);
    if (oldInvoice == null) return;

    // Spec 151 F-05 — post the deferred→revenue JE BEFORE flipping the status,
    // and FAIL LOUD (no swallow). Previously the status was written FIRST and a
    // JE failure was caught by a bare catch{debugPrint} → the invoice showed
    // 'delivered' while its revenue stayed deferred (the exact A-03/A-04
    // swallow-and-commit class the campaign eliminated).
    //
    // The two writes are NOT wrapped in one db.transaction() here (a design
    // choice, not a necessity): a nested transaction() is a SAVEPOINT on the
    // same connection — it neither deadlocks nor raises SQLite 517, which only
    // occurs between two connections (test/qa_e2e/tx_semantics_test.dart). The
    // ACC-1 fail-loud test pins the current ordering. Ordering the
    // JE first achieves the SAME invariant — the status can never advance to
    // 'delivered' while revenue is still deferred — because a JE failure throws
    // here and the status write below is never reached.
    // autoPostDeliveryConfirmed is idempotent (dedup guard) so an operator
    // retry converges, and repairFailedDeliveryAutoposts still heals any legacy
    // 'delivered'-without-revenue rows at boot.
    if (newStatus == 'delivered' && oldInvoice.deliveryStatus != 'delivered') {
      await autoPostDeliveryConfirmed(invoiceId);
    }

    await (update(salesInvoices)..where((i) => i.id.equals(invoiceId))).write(
      SalesInvoicesCompanion(deliveryStatus: Value(newStatus)),
    );
  }

  /// Sum all payment_allocations for a given sales invoice.
  /// Used by [PaymentAllocationSyncStrategy] to recalculate the invoice's
  /// `paid` column whenever a new allocation arrives via delta-pull.
  Future<double> getPaymentAllocationsTotal(int invoiceId) async {
    final rows = await customSelect(
      'SELECT COALESCE(SUM(allocated_amount), 0.0) AS total '
      'FROM payment_allocations '
      "WHERE invoice_id = ? AND invoice_type = 'sales'",
      variables: [Variable<int>(invoiceId)],
      readsFrom: {paymentAllocations},
    ).getSingleOrNull();
    final raw = rows?.data['total'];
    if (raw == null) return 0.0;
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw) ?? 0.0;
    return 0.0;
  }

  /// Update sales invoice paid amount and status
  Future<void> updateSalesInvoicePaidAmount(
    int invoiceId,
    double newPaid,
  ) async {
    await _writeSalesInvoicePaid(invoiceId, newPaid);
    await refreshInvoicePaymentStatus(invoiceId, supplier: false);
    await resignSalesInvoice(invoiceId);
  }

  /// يكتب `paid` **ويُبقي الثابتَ** — الموضعُ الوحيدُ الذي يكتب العمودَين معاً.
  ///
  ///     paid = paid_unallocated + Σ payment_allocations
  ///
  /// ═══ 🔴 لماذا موضعٌ واحد ═══
  ///
  /// `PaymentAllocationSyncStrategy` تُعيد حسابَ `paid` من القاعدة والمجموع.
  /// فكلُّ كاتبٍ يرفع `paid` **بلا تخصيصٍ** يجب أن يرفع القاعدةَ بقدره،
  /// وإلّا محا أوّلُ إعادةِ حسابٍ ما كتبه: فاتورةٌ دُفع منها ٣٠٠ نقداً عند
  /// البيع وخُصِّص لها ٧٠٠ لاحقاً تعود إلى ٧٠٠ — وتختفي الثلاثُمئة من دفتر
  /// المبيعات ومن رصيد العميل معاً.
  ///
  /// وأربعةُ كُتّابٍ يكتبون `paid` مطلقاً (الإنشاءُ · التحريرُ · التحصيلُ ·
  /// هذا الضابط)، فجمعُ القاعدة في دالّةٍ واحدةٍ يجعل الثابتَ **بناءً** لا
  /// اتّفاقاً بين أربعة مواضع.
  ///
  /// ⚠️ **والقاعدةُ لا تنزل تحت الصفر**: ضبطٌ يخفض `paid` دون مجموعِ
  /// التخصيصات يعني أنّ تخصيصاتٍ لم تعد صحيحةً — وقصُّها عند الصفر يجعل
  /// إعادةَ الحساب تُرجع `paid` إلى المجموع، أي أنّ **التخصيصاتِ تفوز**.
  /// وهو عينُ ما تفعله الاستراتيجيّةُ اليوم (`serverWins`)، ولا يُفقَد به
  /// شيءٌ لم يكن يُفقَد قبل العمود.
  Future<void> _writeSalesInvoicePaid(
    int invoiceId,
    double newPaid,
  ) async {
    final allocated = await getPaymentAllocationsTotal(invoiceId);
    final base = newPaid - allocated;
    await (update(salesInvoices)..where((i) => i.id.equals(invoiceId))).write(
      SalesInvoicesCompanion(
        paid: Value(newPaid),
        paidUnallocated: Value(base < 0 ? 0 : base),
      ),
    );
    // الولاء 1-ب: السدادُ الكاملُ يحرّر نقاطَ الفاتورة المعلّقة (idempotent).
    await releasePendingLoyaltyIfSettled(invoiceId);
  }

  /// Spec 151 C-05 — apply a customer collection to a sales invoice. The exact
  /// symmetric TWIN of `PurchaseDao.addPurchasePayment` (C-03), for the money
  /// path a credit-sale collection was missing entirely (the old
  /// [updateSalesInvoicePaidAmount] wrote ONLY paid+status — no receipt,
  /// treasury, GL or party-balance move, and was ungated).
  ///
  /// ⚠️ [amount] is the DELTA collected THIS event, NOT an absolute new-paid.
  /// The sales `recordPayment(amount)` API carries an ABSOLUTE newPaid (unlike
  /// purchases, whose recordPayment carries a delta); the repository computes
  /// `delta = newPaid - invoice.paid` and feeds the DELTA here.
  ///
  /// The MONEY is posted by REUSING the existing receipt path
  /// ([createReceiptVoucher]): Dr Safe / Cr Customer-AR + safe balance +
  /// parties.balance + a balanced JE. This DAO owns ONLY the
  /// sales_invoices.paid/status advance — createReceiptVoucher deliberately
  /// never touches sales_invoices, so (CRUX 2 — no AR double-count) the credit
  /// sale's Dr-Customer at sale time is reversed here by exactly one Cr-Customer
  /// (via the receipt's party-AR leg, because partyId is set the JE credits the
  /// customer's AR sub-account, NOT revenue), and this invoice's paid is
  /// advanced exactly once, separately.
  ///
  /// R3 atomicity: the whole thing is in a transaction() — if the receipt/JE
  /// cannot post (no safe configured / period closed), createReceiptVoucher
  /// throws and the paid advance above rolls back too (fail-loud, mirroring
  /// addPurchasePayment's B7 guard).
  Future<void> addSalesPayment({
    required int invoiceId,
    required double amount,
    int? safeId,
    int? userId,
    String? globalId,
    double? paymentRate,
    double? foreignAmount,
  }) async {
    return transaction(() async {
      // Spec 151 C-05 idempotency (mirrors addPurchasePayment): a collection is
      // ADDITIVE, so an offline-outbox replay or a mirror re-submit carrying the
      // SAME globalId must NOT double-apply (over-crediting the safe, double-
      // reducing AR, over-advancing paid). The receipt's safe_transaction stamps
      // this globalId (threaded into createReceiptVoucher below), so if one
      // already exists this event was applied → return without touching
      // paid/safe/JE. Dedup lives here (not only in the HTTP handler) so BOTH the
      // local path and the server handler are idempotent. Inside the transaction
      // so it can't race a concurrent apply.
      if (globalId != null && globalId.isNotEmpty) {
        final existing =
            await (select(safeTransactions)
                  ..where((t) => t.globalId.equals(globalId))
                  ..limit(1))
                .getSingleOrNull();
        if (existing != null) return;
      }

      final invoice = await getSalesInvoiceById(invoiceId);
      if (invoice == null) throw Exception('Invoice not found');

      // A collection assigned to an invoice must be positive and bounded by
      // that invoice's remaining balance. Unassigned receipt vouchers remain
      // governed by the general receipt path and are intentionally unaffected.
      final settledAtBooking =
          invoice.currencyId != null &&
                  invoice.exchangeRate != null &&
                  invoice.exchangeRate! > 0 &&
                  foreignAmount != null
              ? foreignAmount * invoice.exchangeRate!
              : amount;
      if (amount <= 0 || settledAtBooking <= 0) {
        throw StateError('PAYMENT_NOT_POSITIVE: يجب أن يكون مبلغ التحصيل أكبر من صفر.');
      }
      if (await exceedsOpenRemaining(invoiceId, settledAtBooking,
          supplier: false)) {
        throw StateError(
          'PAYMENT_EXCEEDS_REMAINING: مبلغ التحصيل يتجاوز المتبقي على الفاتورة.',
        );
      }

      // Spec 151 C-05 — a collection MUST credit the customer's AR. With a null
      // customerId, createReceiptVoucher falls back to the 'sales' category
      // account (revenue) and would double-book revenue already recognised at
      // sale time. Upstream invariants (credit sales require a customer) make
      // this unreachable today, but fail loud rather than trust them — the
      // server handler could otherwise resolve a customerless invoice.
      if (invoice.customerId == null) {
        throw StateError(
          'تعذّر تسجيل تحصيل الفاتورة #${invoice.invoiceNumber}: '
          'لا يوجد عميل مرتبط بالفاتورة لقيد التحصيل على حسابه.',
        );
      }

      // 0. Soft/Hard Period Closing Gating (mirrors addPurchasePayment).
      await accountingDao.validateFinancialPeriod(
        invoice.invoiceDate,
        operation: 'تحصيل دفعة مبيعات',
      );

      final newPaid = invoice.paid + settledAtBooking;

      // v175 — تحصيلٌ **بلا تخصيص**، فالقاعدةُ تزيد بنفس المبلغ:
      // `base' = newPaid − Σ = (paid + amount) − Σ = base + amount`.
      await _writeSalesInvoicePaid(invoiceId, newPaid);
      await refreshInvoicePaymentStatus(invoiceId, supplier: false);
      await resignSalesInvoice(invoiceId);
      // Post the MONEY via the receipt path: Dr Safe / Cr Customer-AR + safe
      // balance + parties.balance + balanced JE. Thread the SAME globalId so the
      // receipt's safe_transaction carries it for the dedup guard above. Both
      // skip flags false → full money post (never skip; we WANT the cash + JE).
      final receiptTxnId = await createReceiptVoucher(
        amount: amount,
        category: 'sales',
        partyId: invoice.customerId,
        safeId: safeId,
        userId: userId,
        costCenterId: invoice.costCenterId,
        globalId: globalId,
        operatingBranchId: invoice.branchId,
        currencyId: invoice.currencyId,
        paymentRate: paymentRate,
        foreignAmount: foreignAmount,
      );

      // B7 (S-FAILLOUD) parity: a collection must move cash AND post a balanced
      // JE. createReceiptVoucher throws (no target safe / unresolved account /
      // closed period) → the paid advance above rolls back with it. The <=0
      // guard is a defensive belt: the full money post returns the inserted
      // safe_transaction id (>0), so a 0 could only come from a future skip path
      // — reject it loudly rather than leave paid advanced with no treasury/GL.
      if (paymentRate != null &&
          foreignAmount != null &&
          invoice.currencyId != null &&
          invoice.exchangeRate != null &&
          invoice.exchangeRate! > 0) {
        await _postRealizedFxDifference(
          invoiceType: 'sales',
          invoiceId: invoice.id,
          transactionId: globalId ?? 'sales-payment:$invoiceId:$receiptTxnId',
          foreignAmount: foreignAmount,
          bookingRate: invoice.exchangeRate!,
          settlementRate: paymentRate,
          partyId: invoice.customerId,
          entryDate: DateTime.now(),
        );
        final bookingAmount = foreignAmount * invoice.exchangeRate!;
        await adjustPartyBalance(
          invoice.customerId!,
          -(bookingAmount - amount),
        );
      }

      if (receiptTxnId <= 0) {
        throw StateError(
          'تعذّر تسجيل تحصيل الفاتورة #${invoice.invoiceNumber}: '
          'لم يُنشأ سند القبض (لا يوجد صندوق/بنك محدد لاستلام الدفعة). '
          'راجع إعدادات الصناديق قبل تسجيل التحصيل.',
        );
      }
      await resignSalesInvoice(invoiceId);
    });
  }

  Future<void> _enforceNoInvoiceReturnCap(
    List<SalesInvoiceItemsCompanion> items,
  ) async {
    // Policy `pos_no_invoice_return_require_sold` (= kNoInvoiceReturnRequireSoldKey):
    // 'false' ⇒ no sold-quantity cap, the return restocks without any prior sale.
    if ((await getSettingValue('pos_no_invoice_return_require_sold'))?.trim() ==
        'false') {
      return;
    }
    final quantities = await _trackedReturnQuantities(items);
    for (final entry in quantities.entries) {
      final available = await _availableReturnQuantity(entry.key);
      if (entry.value > available.quantity + 0.000001) {
        throw StateError(
          'لا يمكن إرجاع ${available.name} بلا فاتورة بكمية أكبر من صافي المباع منه '
          '(المتاح: ${available.quantity < 0 ? 0 : available.quantity}) — '
          'لإرجاع صنفٍ لم يُبَع من هذا النظام عطّل «اشتراط سبق البيع» من '
          'إعدادات البيع السريع › الدفع، أو اختر فاتورةً أصليةً للمرتجع',
        );
      }
    }
  }

  Future<Map<int, double>> _trackedReturnQuantities(
    List<SalesInvoiceItemsCompanion> items,
  ) async {
    final quantities = <int, double>{};
    for (final line in items) {
      final productId = line.productId.value;
      final product = await (select(products)..where((p) => p.id.equals(productId)))
          .getSingleOrNull();
      if (product == null || !product.trackInventory || product.productType == 'service') {
        continue;
      }
      final suppliedFactor = line.quantityInBase.present
          ? line.quantityInBase.value
          : 1.0;
      final factor = suppliedFactor > 0 ? suppliedFactor : 1.0;
      quantities.update(
        productId,
        (quantity) => quantity + line.quantity.value * factor,
        ifAbsent: () => line.quantity.value * factor,
      );
    }
    return quantities;
  }

  Future<({String name, double quantity})> _availableReturnQuantity(
    int productId,
  ) async {
    if (isPostgres) {
      await customSelect(
        'SELECT id FROM products WHERE id = ? FOR UPDATE',
        variables: [Variable<int>(productId)],
      ).get();
    }
    final rows = await customSelect(
      'SELECT p.name, COALESCE(SUM(CASE WHEN si.sale_type = \'return\' '
      'THEN -1 ELSE 1 END * sii.quantity * sii.quantity_in_base), 0) - '
      'COALESCE((SELECT SUM(sm.quantity) FROM stock_movements sm '
      'WHERE sm.product_id = p.id AND sm.deleted_at IS NULL AND '
      '((sm.reference_type = \'sales_return\' AND sm.movement_type = \'return\') OR '
      '(sm.reference_type = \'return_cancel\' AND sm.movement_type = \'return_cancel\'))), 0) '
      'AS available FROM products p '
      'LEFT JOIN sales_invoice_items sii ON sii.product_id = p.id '
      'LEFT JOIN sales_invoices si ON si.id = sii.invoice_id '
      'AND si.is_deleted = 0 AND si.status <> \'voided\' '
      'WHERE p.id = ? GROUP BY p.id, p.name',
      variables: [Variable<int>(productId)],
    ).get();
    final row = rows.single;
    return (
      name: row.data['name'] as String,
      quantity: (row.data['available'] as num).toDouble(),
    );
  }
}
