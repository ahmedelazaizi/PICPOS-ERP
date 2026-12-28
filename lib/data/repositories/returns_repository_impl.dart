import 'dart:async';

import '../../core/constants/payment_methods.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import '../database/cash_customer_balance_guard.dart';
import '../database/database.dart';
import '../database/daos/sales_return_leg_posting.dart';
import '../database/daos/sales_return_value_cap.dart';
import '../../core/constants/app_constants.dart';
import '../../domain/models/return_refund_calculator.dart';
import '../database/return_line_tax_prorator.dart';
import '../../domain/models/document_record.dart';
import '../../core/errors/app_exceptions.dart';
import '../../domain/repositories/returns_repository.dart';
import '../../services/accounting_service.dart';
import '../../services/admin_commands/no_cash_safe.dart';
import '../../services/generators/base_generator.dart' show InvoiceItem;
import '../../domain/entities/product_entity.dart';
import '../../domain/models/sales_return_refund_split.dart';
import '../../services/client_write_interceptor.dart';
import '../../core/utils/uuid_v7.dart';
import '../database/sync_interceptor.dart';
import '../../core/permissions/permission_codes.dart';
import 'sale_permission_gate.dart';
import 'return_receipt_loyalty.dart';

part 'returns_repository_cap.dart';

class ReturnsRepositoryImpl implements IReturnsRepository {
  final AppDatabase _db;
  final AccountingService _accountingService;

  ReturnsRepositoryImpl(this._db, this._accountingService);


  @override
  Future<List<SalesInvoiceData>> getInvoicesForReturn({
    required DateTime fromDate,
    required DateTime toDate,
    Set<int>? allowedBranchIds,
  }) async {
    // مواصفة 2026-08-18 §٣‑١٢: القصُّ بنطاق الفرع — نفسُ ما يفعله
    // `getSalesReturnHistory` منذ Spec 151 Track-3. كانت القائمةُ الأصليّةُ
    // وحدَها بلا قصّ، فسجلُّ المرتجعات محروسٌ ومصدرُها مكشوف.
    final invoices = await _db.getSalesByDateRange(
      fromDate,
      toDate,
      allowedBranchIds: allowedBranchIds,
    );
    debugPrint('[ReturnsRepo] getInvoicesForReturn: total fetched=${invoices.length}, fromDate=$fromDate, toDate=$toDate');
    final filtered = invoices.where((invoice) {
        if (invoice.total <= 0) return false;           // skip returns & zero invoices
        if (invoice.status == 'returned') return false;  // already fully returned
        if (invoice.status == 'cancelled') return false; // cancelled invoices
        if (invoice.saleType == 'return') return false;  // this IS a return invoice
        return true;  // show all other sale types (default, delivery, table, etc.)
      }).toList();
    debugPrint('[ReturnsRepo] getInvoicesForReturn: after filter=${filtered.length} (excluded ${invoices.length - filtered.length} non-returnable)');
    return filtered;
  }

  @override
  Future<List<SalesInvoiceItem>> getSalesInvoiceItems(int invoiceId) =>
      _db.getSalesInvoiceItems(invoiceId);

  @override
  Future<double> getReturnedQuantityForInvoiceItem({
    required int invoiceId,
    required int productId,
  }) => _db.getReturnedQuantityForInvoiceItem(
    invoiceId: invoiceId,
    productId: productId,
  );

  @override
  Future<Map<int, double>> getReturnedQuantitiesForInvoice(int invoiceId) =>
      _db.getReturnedQuantitiesForInvoice(invoiceId);

  @override
  Future<List<SalesInvoiceData>> getSalesReturnHistory({
    required DateTime fromDate,
    required DateTime toDate,
    Set<int>? allowedBranchIds,
  }) async {
    // Use dedicated query that filters at the DB level for returns
    // (saleType='return' OR status='returned'/'partial_return' OR total<0)
    // instead of fetching ALL invoices then filtering in Dart.
    // Spec 151 Track-3: thread the auth branch-scope cap into the query.
    final invoices = await _db.getSalesReturns(
      fromDate,
      toDate,
      allowedBranchIds: allowedBranchIds,
    );
    debugPrint('[ReturnsRepo] getSalesReturnHistory: fromDate=$fromDate, toDate=$toDate, found ${invoices.length} return invoices');
    for (final inv in invoices) {
      debugPrint('[ReturnsRepo]   Invoice #${inv.invoiceNumber}: saleType=${inv.saleType}, status=${inv.status}, total=${inv.total}');
    }
    return invoices;
  }

  @override
  Future<List<SalesReturnHistoryEntry>> getSalesReturnHistoryEntries({
    required DateTime fromDate,
    required DateTime toDate,
    Set<int>? allowedBranchIds,
  }) =>
      _db.getSalesReturnHistoryEntries(
        fromDate,
        toDate,
        allowedBranchIds: allowedBranchIds,
      );

  /// تقسيمُ مرتجعٍ بقيمة [totalReturn] على [invoice] — المصدرُ الوحيد.
  ///
  /// يستدعيه ثلاثةُ مواضعَ بنفس الدخل فيعطي نفسَ الخرج حتماً:
  ///   * الحارسُ قبل المعاملة (هل يخرج نقدٌ ⇒ هل تُشترط ورديّة؟)
  ///   * التنفيذُ داخل المعاملة (كم يخرج من كلّ خزنة؟)
  ///   * إيصالُ الطباعة (ماذا نكتب للعميل أنّه استلم؟)
  ///
  /// وكان الثلاثةُ حساباتٍ منفصلة، وثالثُها يخالف الأوّلَين: يقسم المرتجعَ
  /// كلَّه بلا مقاصّةِ ذمّة، فيطبع «مرتجع نقدي ١٠٠» على بيعةٍ آجلةٍ لم يخرج
  /// فيها قرشٌ من الدرج.
  SalesReturnRefundSplit _refundSplitFor(
    SalesInvoiceData invoice,
    double totalReturn, [
    ReturnRefundMode refundMode = ReturnRefundMode.immediate,
  ]) =>
      SalesReturnRefundSplit.from(
        refundMode: refundMode,
        invoiceTotal: invoice.total,
        invoicePaid: invoice.paid,
        paymentMethod: invoice.paymentMethod,
        cashPaid: invoice.cashPaid,
        bankPaid: invoice.bankPaid,
        totalReturn: totalReturn,
        hasCustomer: invoice.customerId != null,
        // مرتجعُ بيعةٍ قُرِّبت: الفرقُ لم يدخل الدرجَ ولم يُفتح به دَينٌ،
        // فلا يخرج ولا يُقاصّ. والمرورُ عبر هذه الدالّة وحدَها هو ما يجعل
        // الحارسَ والتنفيذَ والإيصالَ يتّفقون على الرقم نفسِه.
        invoiceRoundingAdjustment: invoice.roundingAdjustment,
      );

  @override
  Future<bool> processSalesReturn({
    required SalesInvoiceData invoice,
    required Map<int, double> returnQuantities,
    required Map<int, ProductEntity> productCache,
    String? reason,
    required int userId,
    required String userName,
    bool isFullReturn = false,
    bool isDamaged = false,
    // I-3 — a van rep's return accepted by the cloud: the cash refund was
    // paid from the rep's custody safe [refundSafeId], not from a drawer at
    // this device (so no shift applies). [onReturnVoucher] receives the
    // SRET number this return was posted under.
    int? refundSafeId,
    void Function(String returnVoucherNumber)? onReturnVoucher,
    int? approverUserId,
    bool permissionsPreVerified = false,
    bool viaExchange = false,
    ReturnRefundMode refundMode = ReturnRefundMode.immediate,
  }) async {
    // DEFECT-006 — الصلاحيةُ في طبقة الخدمة قبل أيّ قراءةٍ أو كتابة. شقُّ مردود
    // الاستبدال يحمل `pos_exchange` (فُحصت في `processExchange`) أو `pos_return`.
    await SalePermissionGate(_db).requireAny(
      userId: userId,
      anyOf: [
        PermissionCodes.posReturn,
        if (viaExchange) PermissionCodes.posExchange,
      ],
      what: 'إجراء مرتجع',
      approverUserId: approverUserId,
      permissionsPreVerified: permissionsPreVerified,
    );
    final invoiceItems = await _db.getSalesInvoiceItems(invoice.id);
    
    final lineReturnTax = await returnLineTaxProrator(_db, invoice.id, invoiceItems);

    // Calculate total return amount
    double totalReturn = _calculateReturnTotal(invoice, invoiceItems, returnQuantities);
    if (totalReturn <= 0) return false;

    // ── ح‑١: لا نقدَ يخرج من درجٍ إلا داخلَ نافذةِ ورديّةٍ مفتوحة ──
    //
    // الفحصُ **قبل** فتح المعاملة عمداً: رفضٌ مبكّرٌ بلا عملٍ يُبذَل ثمّ
    // يُرجَع. والحسابُ هو `_refundSplitFor` نفسُه الذي ستنفّذه المعاملة، فلا
    // يَعِد الحارسُ بغير ما يقع.
    //
    // ويُقرَأ في الوضعَين (standalone والعميل): الدرجُ ماديّاً أمام هذا
    // الجهاز، والورديّةُ تُفتَح محلّيّاً أوّلاً — فالعميلُ يعرف حالتَها بلا
    // انتظارِ شبكة، ويرى الكاشيرُ الطلبَ فوراً. أمّا صفُّ الخزنة نفسُه فيكتبه
    // الخادمُ في وضع العميل (مصدرُ الحقيقةِ للمال) — انظر شقَّ العميل أدناه.
    // السؤالُ عن **الدرج** لا عن المستخدم — التفصيلُ في
    // `resolveOpenShiftForDrawer`، وهو المصدرُ الوحيد يشاركه حارسُ المرتجع
    // السريع في `sales_transaction_orchestrator`.
    final la = await _db.loyaltyReturnRefund(invoice.id, totalReturn, isFullReturn,
        _refundSplitFor(invoice, totalReturn, refundMode));
    final guardSplit = la.split;
    // CASH-2: ما يستحقّ ردّاً نقدياً لا يبقى على «عميل نقدي».
    if (refundMode == ReturnRefundMode.deferred &&
        _refundSplitFor(invoice, totalReturn).actualRefundToPay > 0) {
      await _db.refuseCashCustomer(
          invoice.customerId, CashCustomerRefusal.deferredReturn);
    }
    final openShift = await _db.resolveOpenShiftForDrawer(userId);
    if (refundSafeId == null &&
        guardSplit.requiresOpenShift &&
        openShift == null) {
      throw ShiftRequiredException(cashAmount: guardSplit.cashRefund);
    }
    // فرعُ الورديّةِ المفتوحة = الفرعُ القائمُ بالمرتجع فعلاً. و`null` مقبولٌ
    // (مرتجعٌ بنكيٌّ بحتٌ بلا ورديّة، أو ورديّةُ مستخدمِ وصولٍ كامل بلا فرع)
    // فينزل المُحلِّلُ إلى فرعِ المخزن ثمّ الافتراضيّةِ العامّة.
    final operatingBranchId = openShift?.branchId;

    // Spec 007 / FR-003, FR-005: broadened predicate so mirror admins'
    // sales returns reach HQ.
    final isClientMode = SyncInterceptor.isClientMode;

    // ── Client Mode: lightweight local cache + server handles heavy operations ──
    if (isClientMode) {
      // Build items payload matching server's expected format
      final returnItemsList = <Map<String, dynamic>>[];
      double subtotal = 0;
      double tax = 0;
      for (final item in invoiceItems) {
        final qty = returnQuantities[item.id] ?? 0;
        if (qty <= 0) continue;
        final itemTotal = qty * item.unitPrice;
        final itemDiscount = item.discount * (qty / item.quantity);
        final itemTax = lineReturnTax(item, qty);
        subtotal += itemTotal;
        tax += itemTax;
        returnItemsList.add({
          'productId': item.productId,
          'quantity': qty,
          'unitPrice': item.unitPrice,
          'discount': itemDiscount,
          'total': itemTotal - itemDiscount,
          'costPrice': item.costPrice,
          // SAL-2: without this the server defaults quantityInBase to 1.0 and
          // under-restores physical stock on non-base-unit (carton/box) returns.
          'quantityInBase': item.quantityInBase,
          'taxRate': item.taxRate,
          'taxAmount': itemTax,
        });
      }

      // P5: Mint a stable globalId for the return invoice so the server can
      // dedupe outbox replays. Without this, every retry of the POST creates a
      // brand-new return invoice on the server and the client sees phantom
      // duplicates after the next DeltaPull.
      final returnGlobalId = UuidV7.generate();
      // Mirror: awaited — the local return-invoice cache row below (Spec 136)
      // makes the return visible in the party statement immediately. Writing it
      // for a return HQ rejected would credit the customer locally on a
      // document that exists nowhere else.
      await ClientWriteInterceptor.dispatchWrite(
        () => ClientWriteInterceptor.submitSalesReturn({
          'globalId': returnGlobalId,
          'originalInvoiceId': invoice.id,
          // Send the original invoice's identifiers so the server can resolve
          // it even when client/server IDs diverge.
          if (invoice.globalId != null && invoice.globalId!.isNotEmpty)
            'originalInvoiceGlobalId': invoice.globalId,
          'originalInvoiceNumber': invoice.invoiceNumber,
          // Spec 002 (B2): tell the server whether to flip the original
          // invoice's status to 'returned' (full) or 'partial_return'. Without
          // this hint the server only recorded the new return row but left
          // the original 'completed', so neither the server's invoices screen
          // nor its returns history reflected the return.
          'isFullReturn': isFullReturn,
          'isDamaged': isDamaged,
          // Customer attribution — without these the return loses its customer
          // link on the server (resolvePartyId returns null).
          'customerId': invoice.customerId,
          'items': returnItemsList,
          'warehouseId': invoice.warehouseId,
          'userId': userId,
          'subtotal': subtotal,
          'discount': 0.0,
          'tax': tax,
          'total': totalReturn,
          // Spec 113 — only the portion of the return that exceeds the
          // customer's outstanding debt becomes an actual cash refund.
          // Sending `paid: totalReturn` blindly caused the server to mint
          // a phantom PV/PMT for credit-sale returns (where no cash
          // physically moved) → the customer statement showed a duplicate
          // "سند صرف" alongside the return invoice. Matches the math the
          // standalone path already runs at lines 254-285 below.
          // نفسُ `guardSplit` الذي فحصه الحارسُ قبل قليل.
          //
          // والخادمُ يستعمل `paid` هذه لتحريكِ الدرج (‏`createSalesInvoice` ⇒
          // `_recordSalesReceipt` بمبلغٍ مُنفًى). فلو خالفت حسابَ الحارس لوَعَدَ
          // الحارسُ بمبلغٍ وصرف الخادمُ غيرَه — والحسابُ السابقُ هنا كان يخالفه
          // فعلاً على فاتورةٍ **بلا عميل** غيرِ مسدَّدة: يطرح المتبقّي وكأنّ
          // ثمّة ذمّةً تُقاصّ، ولا ذمّةَ بلا عميل.
          'paid': guardSplit.actualRefundToPay,
          'paymentMethod': invoice.paymentMethod,
          'reason': reason,
        }),
        tag: 'SALES-RETURN-SYNC',
        surfaceRejection: true, // DEFECT-030: HQ refusal aborts before the local cache row
      );

      // Spec 136 — light LOCAL return-invoice cache so the sales return shows
      // in the CUSTOMER statement immediately on the mirror/client. The server
      // (postSalesReturn) creates the authoritative saleType='return' row, but
      // the party statement is a LOCAL read and this client path previously
      // wrote NO local return representation (only flipped the original
      // invoice's status) — so the return was invisible locally, and the
      // pulled server row carries the SERVER customerId which never matches the
      // local party id. We insert a header-only row with saleType='return',
      // the LOCAL customerId, and the SHARED returnGlobalId so
      // SalesInvoiceSyncStrategy dedups on globalId when the server echo
      // arrives (no double). getPartyStatement's sales loop renders it as
      // 'مرتجع مبيعات' (credit). Idempotent — skip if the gid already exists.
      if (invoice.customerId != null) {
        try {
          final existing = await (_db.select(_db.salesInvoices)
                ..where((s) => s.globalId.equals(returnGlobalId))
                ..limit(1))
              .getSingleOrNull();
          if (existing == null) {
            final shortGid = returnGlobalId.length >= 8
                ? returnGlobalId.substring(0, 8)
                : returnGlobalId;
            await _db.insertSalesInvoiceWithoutStock(
              invoice: SalesInvoicesCompanion.insert(
                invoiceNumber: 'SRET-$shortGid',
                warehouseId: invoice.warehouseId,
                userId: userId,
                invoiceDate: DateTime.now(),
                customerId: Value(invoice.customerId),
                subtotal: Value(totalReturn),
                total: Value(totalReturn),
                paid: const Value(0),
                paymentMethod: Value(invoice.paymentMethod),
                saleType: const Value('return'),
                status: const Value('completed'),
                globalId: Value(returnGlobalId),
                // البند 3: without this the local cache row carried NO link to
                // its original, so the device under-counted the refund in
                // «المتبقي» until a DeltaPull replaced it with the server's
                // row. `invoice.id` is the LOCAL id — which is exactly what the
                // local query matches on.
                notes: Value(localReturnLinkNote(invoice.id,
                    originalGlobalId: invoice.globalId)),
              ),
              items: const [],
            );
            final cached = await (_db.select(_db.salesInvoices)
                  ..where((s) => s.globalId.equals(returnGlobalId))
                  ..limit(1))
                .getSingleOrNull();
            if (cached != null) {
              await _db.stampDocumentRep(
                  'sales_invoices', cached.id, invoice.customerId,
                  explicit: await _db.getDocumentRepStamp('sales_invoices', invoice.id));
            }
          }
        } catch (e) {
          debugPrint('[SALES-RETURN] local return-row cache failed (non-fatal): $e');
        }
      }

      // Local cache: update invoice status
      await _db.updateSalesInvoiceStatus(
        invoice.id,
        isFullReturn ? 'returned' : 'partial_return',
      );
      return true;
    }

    // ── Standalone/Server: Full local processing ──
    await _withInvoiceReturnLock(invoice.id, () => _db.transaction(() async {
      await _lockReturnInvoiceRow(invoice.id);
      await _validateReturnQuantities(invoice.id, invoiceItems, returnQuantities);
      await _assertReturnValueCap(invoice.id, invoice, totalReturn, viaExchange);

      // B3: Generate sequential return invoice number
      final returnVoucherNumber = await _db.generateInvoiceNumber('SRET-');

      double totalTaxReturn = 0;
      double totalCogsReturn = 0;
      double totalDamagedCogs = 0; // NEW: Track cost of damaged goods returned
      // DEFECT-096: costs per inventory purpose (item type).
      final cogsByPurpose = <String, double>{};
      final damagedByPurpose = <String, double>{};
      // Feature 009 / T031 (Issue 6 / Cluster 021): per-item return fractions
      // for reverseSaleConsumption. Built alongside the existing per-item
      // loop so no extra DB round-trip is needed.
      final itemReturnFractions = <int, double>{};
      // R2/N1: lines whose cost lives in consumed materials (`covered`) and,
      // among them, recipe lines whose finished unit was never deducted
      // (`componentsOnly`). A return restores exactly what the sale took out.
      final coverage = await _db.saleConsumptionCoverage(invoice.id);

      for (final item in invoiceItems) {
        final returnQty = returnQuantities[item.id] ?? 0;
        if (returnQty > 0) {
          final product = productCache[item.productId];
          if (product != null) {
            // Track the fraction so the BOM-reversal pass below can scale
            // each consumption row by it.
            itemReturnFractions[item.id] = returnQty / item.quantity;
            // UOM: Convert return quantity to base units for correct stock adjustment
            final qtyInBase = item.quantityInBase > 0 ? item.quantityInBase : 1.0;
            final stockReturnQty = returnQty * qtyInBase;

            // C-04 FIX: Use adjustStock for proper warehouse-level stock update
            // (handles global stock, warehouse balance, stock movement, FIFO batches)
            // SRET-3 (spec 149 B15): only restock inventory-tracked products — a
            // service / non-stock item has no stock to return, so restocking it
            // would create phantom inventory balances/movements. Tax + COGS
            // reversal below still runs (a service can carry VAT; its costPrice
            // is 0 so the COGS leg is naturally zero). Mirrors purchase_dao.dart's
            // `if (product != null && product.trackInventory)` guard.
            if (product.trackInventory &&
                !coverage.componentsOnly.contains(item.id)) {
              // OWNER DECISION: a sales return NEVER touches the product's
              // average cost. Quantity is restored and the COGS reversal below
              // uses the frozen sale-time cost (item.costPrice); the average
              // stays as is (the gap vs frozen cost is intentionally left).
              await _db.adjustStock(
                productId: item.productId,
                warehouseId: invoice.warehouseId,
                quantity: stockReturnQty, // positive = adding back to stock (in base units)
                type: 'return',
                referenceType: 'sales_return',
                referenceId: invoice.id,
                userId: userId,
                // Same frozen cost, so the per-warehouse average_cost layer
                // lands on the same number as the product-level WAC.
                unitCost: item.costPrice,
                notes: reason != null && reason.isNotEmpty
                    ? 'مرتجع: $reason [$returnVoucherNumber]'
                    : 'مرتجع فاتورة ${invoice.invoiceNumber} [$returnVoucherNumber]',
              );
            }

            // Calculate Tax and COGS for accounting
            // B9 (SRET-2): prorate the FROZEN per-line tax (taxed on the discounted net,
            // not unitPrice*qty*rate) — rounded once, last return takes the remainder.
            final itemTax = lineReturnTax(item, returnQty);
            totalTaxReturn += itemTax;
            // H-08 FIX: Use item.costPrice (from invoice) instead of product.costPrice (stale cache)
            // SAL-1: costPrice is per BASE unit; returnQty is in SALE units — multiply
            // by qtyInBase (already resolved above for the stock-restore leg) so COGS
            // reversal matches the physical stock this return actually restores.
            // N1: covered (recipe) lines are costed from the consumption rows
            // via `reversalCogs`; adding the finished line's own cost too (or
            // replacing one with the other) mis-states the inventory leg.
            final selfCosted = !coverage.covered.contains(item.id);
            if (selfCosted) {
              totalCogsReturn += (item.costPrice * returnQty * qtyInBase);
              final purposeKey = inventoryPurposeForPosting(product.productType);
              cogsByPurpose[purposeKey] = (cogsByPurpose[purposeKey] ?? 0) +
                  item.costPrice * returnQty * qtyInBase;
            }

            if (isDamaged) {
              if (selfCosted) {
                totalDamagedCogs += (item.costPrice * returnQty * qtyInBase);
                final damagedKey = inventoryPurposeForPosting(product.productType);
                damagedByPurpose[damagedKey] = (damagedByPurpose[damagedKey] ?? 0) +
                    item.costPrice * returnQty * qtyInBase;
              }
              // SRET-3: same guard — no stock movement for a service/non-stock item.
              if (product.trackInventory &&
                  !coverage.componentsOnly.contains(item.id)) {
                await _db.adjustStock(
                  productId: item.productId,
                  warehouseId: invoice.warehouseId,
                  quantity: -stockReturnQty, // negative = deduct from stock (in base units)
                  type: 'waste',
                  // ⚠️ **هذا المسارُ يرحّل قيدَه بنفسه** أسفلَ الدالّة
                  // (`Dr inventory_shrinkage / Cr inventory` بـ
                  // `totalDamagedCogs`)، و`waste` صارت الآن ضمن الأنواع التي
                  // يُرحّلها `adjustStock` — فبلا هذا السياج يقع الترحيلُ
                  // **مرّتين** لكلِّ مرتجعٍ تالف.
                  postAdjustmentJournal: false,
                  referenceType: 'sales_return_damaged',
                  referenceId: invoice.id,
                  userId: userId,
                  notes: reason != null && reason.isNotEmpty
                      ? 'إتلاف مرتجع: $reason'
                      : 'إتلاف مباشر مع مرتجع فاتورة ${invoice.invoiceNumber}',
                );
              }
            }
          }
        }
      }

      // Financial Reconciliation — الحسابُ نفسُه الذي فحصه الحارسُ قبل فتح
      // المعاملة (`_refundSplitFor`). نسخةٌ واحدةٌ في `domain/models`، فلا
      // يستطيع الحارسُ أن يعِد بغير ما ينفّذ هذا السطر.
      final arRefund = guardSplit.arRefund;
      final cashRefund = guardSplit.cashRefund;
      final bankRefund = guardSplit.bankRefund;

      // المقاصّةُ أثرٌ جانبيٌّ لا يعرفه الحسابُ الخالص، فتبقى هنا. والشرطُ
      // `arRefund > 0` مكافئٌ حرفيّاً لشرطَي الأصل (عميلٌ موجود + متبقٍّ > 0):
      // `totalReturn > 0` مضمونٌ أعلاه، فمتى وُجد متبقٍّ كان القصُّ موجباً.
      if (arRefund > 0 && invoice.customerId != null) {
        await _db.adjustPartyBalance(invoice.customerId!, -arRefund);
      }

      // Safe Transactions
      //
      // CRITICAL: both blocks below used to call `createSafeTransaction`
      // which (a) decrements the safe balance via SQL arithmetic AND
      // (b) re-adjusts the party balance based on `transactionType`.
      // We already called `updateSafeBalance(newBalance)` above, so the
      // arithmetic decrement would have double-debited the safe. And the
      // party-balance adjustment is plain wrong for a cash/bank refund —
      // the customer didn't owe us anything, so reducing their balance
      // turns them into a creditor by mistake.
      //
      // Additionally, `createSafeTransaction` opens its own nested transaction.
      // That is only a SAVEPOINT on the same connection (no deadlock, no 517 —
      // test/qa_e2e/tx_semantics_test.dart); the reported full-return UI freeze was
      // the double balance mutation / an await outside the transaction zone, not
      // the nesting itself.
      //
      // Fix: write the ledger row with a plain `into(...).insert(...)`
      // so no nested transaction runs and no auto balance mutation fires.
      if (cashRefund > 0) {
        // ح‑٢/ح‑٣: درجُ الورديّة، ورميٌ لا تخطٍّ صامت (كان `if (safe != null)`
        // بلا `else` فيُنتج مرتجعاً كامل الأثر ودرجاً لم يتحرّك). والمُحلِّلُ
        // `resolveRefundSafe`: الأكثرُ حركةً في الورديّة، وبفرعٍ فارغ يسقط إلى
        // فرع المستخدم لا العامّة. والحارسُ أعلاه ضمن ورديّةً مفتوحةً (`ShiftRequiredException`).
        {
          final cashSafe = refundSafeId != null
              ? await _db.getSafeById(refundSafeId)
              : await _db.resolveRefundSafe(userId: userId);
          if (cashSafe == null) {
            throw const NoCashSafeException(
              'لا توجد خزنة نقدية صالحة لصرف المرتجع. اضبط الخزائن من '
              'الإعدادات ← الخزينة (المرتجع لم يُحفظ).',
            );
          }
          // H15 — خصمٌ ذرّيّ. و`newBalance` يبقى لقطةً لـ`balanceAfter`.
          final newBalance = cashSafe.balance - cashRefund;
          await _db.adjustSafeBalance(cashSafe.id, -cashRefund);
          await _db.into(_db.safeTransactions).insert(
            SafeTransactionsCompanion.insert(
              voucherNumber: returnVoucherNumber,
              safeId: cashSafe.id,
              transactionType: 'payment',
              category: 'sales_return',
              amount: cashRefund,
              balanceAfter: newBalance,
              referenceType: const Value('sales_return'),
              referenceId: Value(invoice.id),
              partyId: Value(invoice.customerId),
              description: Value('مرتجع نقدي فاتورة ${invoice.invoiceNumber}'),
              userId: Value(userId),
            ),
          );
        }
      }

      if (bankRefund > 0) {
        // ح‑٢/ح‑٣ للخزنة البنكيّة كذلك — لا ورديّةَ تُشترط لها (لا درجَ لها،
        // ولا تدخل `expectedCash`)، لكنّ الفرعَ والرميَ يسريان.
        {
          final bankSafe = await _db.resolveSafeForOperation(
            safeType: 'bank',
            preferredBranchId: operatingBranchId,
            warehouseId: invoice.warehouseId,
            operationLabel: 'sales-return #${invoice.invoiceNumber} (bank)',
            noSafeMessage:
                'لا توجد خزنة بنكية صالحة لصرف المرتجع. اضبط الخزائن من '
                'الإعدادات ← الخزينة (المرتجع لم يُحفظ).',
          );
          // H15 — نفسُ الشقّ النقديّ أعلاه.
          final newBalance = bankSafe.balance - bankRefund;
          await _db.adjustSafeBalance(bankSafe.id, -bankRefund);
          await _db.into(_db.safeTransactions).insert(
            SafeTransactionsCompanion.insert(
              voucherNumber: returnVoucherNumber,
              safeId: bankSafe.id,
              transactionType: 'payment',
              category: 'sales_return',
              amount: bankRefund,
              balanceAfter: newBalance,
              referenceType: const Value('sales_return'),
              referenceId: Value(invoice.id),
              partyId: Value(invoice.customerId),
              description: Value('مرتجع بنك فاتورة ${invoice.invoiceNumber}'),
              userId: Value(userId),
            ),
          );
        }
      }

      // Record a balance-adjustment memo entry for the customer statement
      // when the return reduced a credit balance (no actual cash refund
      // was issued).
      //
      // CRITICAL: this MUST go in as a plain insert — not through
      // `createSafeTransaction` — because that method unconditionally
      // mutates the safe balance AND the party balance based on
      // `transactionType`. We already did `adjustPartyBalance(-balanceCorrection)`
      // above; letting `createSafeTransaction` do it again causes a
      // double-deduction from the customer's AR and an incorrect safe
      // balance. The direct insert leaves both intact and keeps the
      // memo visible in the customer's statement. This is likely the
      // freeze-on-full-return bug the user reported.
      if (arRefund > 0 && invoice.customerId != null) {
        final arSafe = isBankPaymentMethod(invoice.paymentMethod)
            ? await _db.getDefaultSafeByType('bank')
            : await _db.resolveRefundSafe(userId: userId);
        if (arSafe != null) {
          await _db.into(_db.safeTransactions).insert(
            SafeTransactionsCompanion.insert(
              voucherNumber: returnVoucherNumber,
              safeId: arSafe.id,
              // Use a distinct type so downstream aggregation queries
              // (shift close, treasury reports) skip memo rows instead
              // of double-counting them.
              transactionType: 'memo',
              category: 'sales_return_balance',
              amount: arRefund,
              balanceAfter: arSafe.balance,
              referenceType: const Value('sales_return'),
              referenceId: Value(invoice.id),
              partyId: Value(invoice.customerId),
              description: Value(
                  'تسوية رصيد مرتجع مبيعات فاتورة ${invoice.invoiceNumber}'),
              userId: Value(userId),
              // Spec 136 ISS-7 (symmetry) — give each sales-return memo its own
              // globalId. Multiple partial returns on one invoice therefore get
              // DISTINCT ids (was NULL → the (refType,refId,partyId) Tier-2
              // merge would collapse them if this row ever synced). The server
              // does not currently emit a sales-return memo, so this is
              // standalone-local + future-proofing rather than an active
              // cross-device bug like the purchase-return path.
              globalId: Value(UuidV7.generate()),
            ),
          );
        }
      }

      // v185 — مستندُ المرتجع (صفوفُ SRET) يُختَم بالمندوب والمسار.
      await _db.stampReturnVoucherFromInvoice(
          returnVoucherNumber, invoice.id, invoice.customerId);
      onReturnVoucher?.call(returnVoucherNumber);

      // Feature 009 / T031 (Issue 6 / Cluster 021): if the original sale used
      // BOM auto-deplete, reverse the raw-material consumption at the FROZEN
      // unit_cost_at_sale and feed the cost map into autoPostSalesReturn so
      // the JE uses the original cost instead of the legacy
      // `item.costPrice × returnQty` (which can drift if WAC moved). For
      // sales without auto-deplete consumption rows the call is a silent
      // no-op (empty map → empty result) and the legacy COGS path runs.
      // DEFECT-023: damaged meal ⇒ materials are NOT restocked; their frozen
      // cost is written off to shrinkage below.
      final reverseResult = isDamaged
          ? SaleAutoDepleteResult(
              cogsBreakdown: await _db.writeOffSaleConsumption(
              saleInvoiceId: invoice.id,
              salesReturnId: invoice.id,
              itemReturnFractions: itemReturnFractions,
            ))
          : await _db.reverseSaleConsumption(
              saleInvoiceId: invoice.id,
              salesReturnId: invoice.id,
              itemReturnFractions: itemReturnFractions,
            );
      if (isDamaged) {
        totalDamagedCogs +=
            reverseResult.cogsBreakdown.fold(0.0, (s, l) => s + l.totalCost);
      }

      // Auto-post return journal entry (IFRS 15.B20)
      // R5 (DEFECT-019): a posting failure is a clear accounting_post_failed
      // and rolls the WHOLE return back (stock, safes, party balance, SRET).
      await guardAccountingPost('sales_return', () => _db.autoPostSalesReturn(
        originalInvoice: invoice,
        // المرتجع حدث النهاردة مش في فترة الفاتورة الأصلية. من غير ده كان
        // مرتجع لفاتورة شهر مقفول **بيترفض تماماً** والترانزاكشن كلها ترجع،
        // فالكاشير مش قادر يعمل مرتجع مشروع.
        returnDate: DateTime.now(),
        returnAmount: totalReturn,
        cogsAmount: totalCogsReturn,
        cogsByPurpose: cogsByPurpose,
        cashRefund: cashRefund,
        bankRefund: bankRefund,
        arRefund: arRefund,
        vatAmount: totalTaxReturn,
        reversalCogs: reverseResult.cogsBreakdown.isEmpty
            ? null
            : reverseResult.cogsBreakdown,
        // A-01 (Spec 151): thread the return's own sequential SRET-N voucher as
        // the dedup discriminator so two DISTINCT partial returns of the SAME
        // amount on one invoice don't collide (the JE is now keyed on the
        // shared invoice id — uniqueness rides on the derived globalId).
        returnEventId: returnVoucherNumber,
        loyaltyShortfallValue: la.deducted,
      ));

      // نقاط الولاء: عكسٌ بنسبة المرتجع (idempotent بمفتاح SRET؛ غيرُ مُسقِط).
      await _db.reverseLoyaltyForReturn(
        originalInvoiceId: invoice.id,
        customerId: invoice.customerId,
        returnAmount: totalReturn,
        returnRef: returnVoucherNumber,
        isFull: isFullReturn,
        shortfallDeducted: la.deducted,
      );

      // P0 FIX: If items are returned as damaged, record the inventory loss (waste)
      // to keep GL balanced with actual stock.
      if (isDamaged && totalDamagedCogs > 0) {
        await _db.postSalesReturnDamagedJournal(
          invoice,
          totalDamagedCogs,
          byPurpose: damagedByPurpose,
          materials: reverseResult.cogsBreakdown,
        );
      }

      await _db.updateSalesInvoiceStatus(
        invoice.id,
        isFullReturn ? 'returned' : 'partial_return',
      );

      await _db.logActivity(
        userId: userId,
        userName: userName,
        action: 'refund',
        entityType: 'invoice',
        entityId: invoice.id,
        description: 'مرتجع فاتورة ${invoice.invoiceNumber}',
        amount: totalReturn,
        newValue: returnVoucherNumber,
      );
    }));

    // Note: Client-mode sync is handled in the early-exit block above.
    // Server/standalone mode processes locally and doesn't need to sync.

    return true;
  }

  @override
  Future<List<PurchaseInvoiceData>> getInvoicesForPurchaseReturn({
    required DateTime fromDate,
    required DateTime toDate,
    int? supplierId,
    int? productId,
    String? invoiceNumberLike,
  }) async {
    final invoices = await _db.getPurchasesForDateRange(
      fromDate,
      toDate,
      supplierId: supplierId,
      productId: productId,
      invoiceNumberLike: invoiceNumberLike,
    );
    debugPrint('[ReturnsRepo] getInvoicesForPurchaseReturn: total fetched=${invoices.length}, fromDate=$fromDate, toDate=$toDate');
    final filtered = invoices.where((invoice) {
        if (invoice.total <= 0) return false;            // skip zero/negative total invoices
        if (invoice.status == 'returned') return false;  // already fully returned
        if (invoice.status == 'cancelled') return false; // cancelled invoices
        if (invoice.status == 'voided') return false;    // voided invoices
        return true;  // show all other purchase invoices (completed, pending, partial_return, etc.)
      }).toList();
    debugPrint('[ReturnsRepo] getInvoicesForPurchaseReturn: after filter=${filtered.length} (excluded ${invoices.length - filtered.length} non-returnable)');
    return filtered;
  }

  @override
  Future<List<PurchaseInvoiceItem>> getPurchaseInvoiceItems(int invoiceId) =>
      _db.getPurchaseInvoiceItems(invoiceId);

  @override
  Stream<List<PurchaseReturnRecord>> watchPurchaseReturnRecords({
    DateTime? from,
    DateTime? to,
    Set<int>? branchIds,
    String? search,
  }) =>
      _db.watchPurchaseReturnRecords(
        from: from,
        to: to,
        branchIds: branchIds,
        search: search,
      );

  @override
  Future<List<PurchaseInvoiceData>> getPurchaseReturnHistory({
    required DateTime fromDate,
    required DateTime toDate,
    Set<int>? allowedBranchIds,
  }) async {
    // Spec 151 Track-3: thread the auth branch-scope cap into the query so a
    // branch-restricted user cannot see other branches' purchase returns.
    final invoices = await _db.getPurchasesForDateRange(
      fromDate,
      toDate,
      allowedBranchIds: allowedBranchIds,
    );
    return invoices.where((inv) =>
        inv.status == 'returned' ||
        inv.status == 'partial_return' ||
        inv.total < 0).toList();
  }

  @override
  Future<ReturnPrintData?> getSalesReturnPrintData({
    required String invoiceNumber,
    required double returnTotal,
    SalesInvoiceData? selectedInvoice,
    List<SalesInvoiceItem>? invoiceItems,
    Map<int, ProductEntity>? productCache,
    Map<int, double>? returnQuantities,
  }) async {
    final receiptSettings = await _db.getReceiptSettings();
    final List<InvoiceItem> printableItems = [];

    if (selectedInvoice != null &&
        invoiceItems != null &&
        productCache != null &&
        returnQuantities != null) {
      // Data exists from the current active return session
      for (final item in invoiceItems) {
        final returnQty = returnQuantities[item.id] ?? 0;
        if (returnQty > 0) {
          final product = productCache[item.productId];
          // Recalculate refund for this item (global discount aware)
          double sumItemTotals = invoiceItems.fold(0, (sum, i) => sum + i.total);
          double factor = sumItemTotals > 0
              ? (selectedInvoice.total - selectedInvoice.deliveryFee) /
                  sumItemTotals
              : 1.0;
          final netUnitPrice = (item.total / item.quantity) * factor;
          final itemRefundTotal = returnQty * netUnitPrice;

          // ⚠️ **الخصمُ والضريبةُ يُقسَّطان بنسبة المرتجَع** — لا يُنقلان كما
          //    هما. القيمتان المخزَّنتان تخصّان السطرَ **كاملاً**، ومرتجعُ
          //    صنفَين من عشرةٍ ينقلهما حرفيّاً فيطبع خصماً أكبرَ من قيمة
          //    المرتجَع نفسِه — رقمٌ خاطئٌ على مستندٍ ماليّ. والتقسيطُ هو
          //    عينُ ما يفعله `netUnitPrice` أعلاه بالسعر.
          final returnRatio =
              item.quantity > 0 ? returnQty / item.quantity : 0.0;

          printableItems.add(
            InvoiceItem(
              name: product?.name ?? 'منتج #${item.productId}',
              quantity: returnQty,
              price: netUnitPrice,
              total: itemRefundTotal,
              code: product?.code,
              barcode: product?.barcode,
              unit: item.unitName,
              discount: item.discount * returnRatio,
              tax: item.taxAmount * returnRatio,
            ),
          );
        }
      }
    } else {
      // Data must be fetched for an existing return (from history)
      final invoices = await _db.getSalesByDateRange(
        DateTime.now().subtract(const Duration(days: 30)),
        DateTime.now().add(const Duration(days: 1)),
      );
      final inv = invoices.where((i) => i.invoiceNumber == invoiceNumber).firstOrNull;
      if (inv != null) {
        final items = await _db.getSalesInvoiceItems(inv.id);
        for (final item in items) {
          final product = await _db.getProductById(item.productId);
          // هنا الكمّيّةُ كاملةٌ (مرتجعٌ من السجلّ لا جلسةٌ جزئيّة)، فالخصمُ
          // والضريبةُ يُنقلان كما هما بلا تقسيط.
          printableItems.add(
            InvoiceItem(
              name: product?.name ?? 'منتج #${item.productId}',
              quantity: item.quantity,
              price: item.unitPrice,
              total: item.total,
              code: product?.code,
              barcode: product?.barcode,
              unit: item.unitName,
              discount: item.discount,
              tax: item.taxAmount,
            ),
          );
        }
        selectedInvoice = inv;
      }
    }

    if (selectedInvoice == null) return null;

    String paymentMethod = selectedInvoice.paymentMethod;
    // الإيصالُ يطبع ما تحرّك فعلاً، لا ما كان سيتحرّك لو كانت الفاتورةُ
    // مسدَّدة. الحسابُ السابقُ هنا كان يقسم `returnTotal` كلَّه بلا مقاصّةِ
    // ذمّة، فيطبع للعميل «مرتجع نقدي» بحجم المرتجع على بيعةٍ آجلةٍ لم يخرج
    // فيها من الدرج شيء — ورقةٌ بيده تشهد بقبضٍ لم يقع.
    final refund = await returnReceiptRefund(_db, selectedInvoice.id,
        _refundSplitFor(selectedInvoice, returnTotal));
    final double cashRefund = refund.split.cashRefund;
    final double bankRefund = refund.split.bankRefund;

    String? customerName;
    if (selectedInvoice.customerId != null) {
      final customer = await _db.getPartyById(selectedInvoice.customerId!);
      customerName = customer?.name;
    }

    final returnVoucherNumber = refund.voucherNumber;

    return ReturnPrintData(
      receiptSettings: receiptSettings,
      items: printableItems,
      paymentMethod: paymentMethod,
      cashRefund: cashRefund,
      bankRefund: bankRefund,
      customerName: customerName,
      returnVoucherNumber: returnVoucherNumber,
      loyaltyDetails: await returnReceiptPoints(_db, selectedInvoice.id),
    );
  }

  @override
  Future<void> cancelSalesReturn({
    required SalesInvoiceData invoice,
    required int userId,
    required String userName,
    String? reason,
  }) async {
    await _accountingService.cancelSalesReturn(
      invoice: invoice,
      userId: userId,
      userName: userName,
      reason: reason,
    );
  }

  /// يفوّض إلى `calculateReturnRefundTotal` المشتركة (‏`lib/domain/models/
  /// return_refund_calculator.dart`) — نفسُ الدالّة التي يحسب بها
  /// `PosReturnMode.refundTotal` مبلغَ الاسترداد المعروضَ للكاشير، فيستحيل
  /// أن يفترقا ثانيةً (العطبُ المقيسُ في مراجعة 2026-08-16: كانا يفترقان
  /// بمقدار الضريبة/الخصم لأنّ العرضَ كان يستعمل `unitPrice` بدل
  /// `item.total`).
  double _calculateReturnTotal(
    SalesInvoiceData invoice,
    List<SalesInvoiceItem> items,
    Map<int, double> returnQuantities,
  ) {
    return calculateReturnRefundTotal(
      lines: [
        for (final i in items)
          (id: i.id, quantity: i.quantity, lineTotal: i.total),
      ],
      invoiceTotal: invoice.total,
      invoiceDeliveryFee: invoice.deliveryFee,
      returnQuantities: returnQuantities,
      decimalPlaces: AppConstants.decimalPlaces,
    );
  }
}
