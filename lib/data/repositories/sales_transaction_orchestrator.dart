import 'dart:async';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import '../../core/errors/app_exceptions.dart';
import '../../core/tax/effective_item_tax_rate.dart';
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/entities/sync_dtos.dart';
import '../../domain/models/sales_return_refund_split.dart';
import '../../domain/models/distribution_model.dart' show RepStamp;
import '../../domain/models/quick_sale_policy.dart';
import '../../domain/repositories/sales_repository.dart';
import 'sale_credit_party_guard.dart';
import 'sale_permission_gate.dart';
import 'sale_server_verdict.dart';
import 'client_sale_numbering.dart';
import '../../core/logging/diagnostic_logger.dart';
import '../../core/utils/financial_utils.dart';
import '../../services/accounting_service.dart';
import '../../services/credit_limit_guard.dart';
import '../../services/network_service.dart';
import '../../services/client_write_interceptor.dart';
import '../../services/write_router.dart';
import '../../services/pos_terminal_registration_service.dart';
import '../../services/stock_shortage_policy_service.dart';
import '../../services/sync/mirror_cache_divergence_exception.dart';
import '../../services/sync/mirror_divergence_handler.dart';
import '../../core/utils/uuid_v7.dart';
import '../database/sync_interceptor.dart';
import '../database/database.dart';
import '../database/sale_cost_resolver.dart'
    show CostRequiredException, LoyaltyRedeemLedger;

/// Orchestrator responsible for creating and completing sales transactions.
///
/// Extracted from [SalesRepositoryImpl] to reduce file size and isolate
/// the complex sale-creation logic (ISS-ARCH-02).
///
/// Handles:
///  - Totals calculation
///  - Credit-limit enforcement
///  - UUID-first idempotency
///  - Client/server mode routing (fire-and-forget sync vs. local persistence)
///  - Accounting integration
///
/// وليس من بينها المطبخ: أوامرُ التحضير تُولَد من شاشة الطاولات وحدَها،
/// فسقطت تبعيّةُ `KitchenService` من هنا (2026-08-18).
class SalesTransactionOrchestrator {
  final AppDatabase _db;
  final AccountingService _accountingService;

  SalesTransactionOrchestrator(
    this._db,
    this._accountingService,
  );

  // ──────────────────────────────────────────────────────────────────────────
  // Shared line-construction (Spec 151 · E-01)
  // ──────────────────────────────────────────────────────────────────────────

  /// Build a persisted `sales_invoice_items` companion from the **net-base**
  /// per-line VAT that [completeSalesTransaction]'s two-pass already computed —
  /// net of the line AND invoice discount, gated by `request.taxEnabled`.
  ///
  /// Spec 151 (E-01): BOTH the client/mirror cache path AND the standalone path
  /// build their lines through here so the stored line reconciles with the
  /// invoice header (`SUM(line.taxAmount) == header.tax`; `SUM(line.total) ==
  /// header.total` when there is no invoice-level discount) and, crucially,
  /// `taxEnabled == false ⇒ line.taxAmount == 0`. A later sales RETURN reads the
  /// saved line tax to reverse output-VAT; the old standalone path stored the
  /// raw, pre-discount, ungated, merge-stale `CartItemEntity.taxAmount`, so every
  /// return reversed phantom output-VAT the sale never posted.
  ///
  /// [costPrice] is stamped only on the client/mirror path (which writes via
  /// `insertSalesInvoiceWithoutStock`, bypassing the DAO's WAC auto-stamp). On
  /// the standalone path it is left absent so `SalesMutationsDao.createSalesInvoice`
  /// fills it from the product's current WAC — behaviour unchanged.
  @visibleForTesting
  static SalesInvoiceItemsCompanion buildSalesLineCompanion({
    required CartItemEntity item,
    required double netBeforeTax,
    required double netTax,
    required double netRate,
    double? costPrice,
  }) {
    return SalesInvoiceItemsCompanion.insert(
      invoiceId: 0, // set by the DAO / caller
      productId: item.productId,
      quantity: item.quantity,
      unitName: Value(item.selectedUnitName),
      quantityInBase: Value(item.quantityInBase),
      unitPrice: item.customPrice ?? item.unitPrice,
      total: FinancialUtils.round(netBeforeTax + netTax),
      costPrice: costPrice == null ? const Value.absent() : Value(costPrice),
      taxRate: Value(netRate),
      taxAmount: Value(netTax),
      note: Value(item.note),
    );
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Public API
  // ──────────────────────────────────────────────────────────────────────────

  /// Create a new sales invoice with full orchestration (stock, accounting,
  /// kitchen service). Runs inside a Drift transaction so any accounting
  /// failure rolls back the invoice insert.
  Future<int> createSalesInvoice({
    required int? customerId,
    required int warehouseId,
    required int userId,
    required double subtotal,
    required double discount,
    required double tax,
    required double total,
    required double paid,
    /// فرقُ تقريب الإجماليّ — `total - roundedTotal`، صفرٌ بلا تقريب.
    /// افتراضُه صفرٌ عمداً: كلُّ منادٍ لا يعرف السياسةَ (‏الحجوزاتُ
    /// والتوصيلُ والاستيرادُ) يبقى على سلوكه حرفاً بحرف.
    double roundingAdjustment = 0,
    required String paymentMethod,
    required List<CartItemEntity> items,
    double? cashAmount,
    double? bankAmount,
    double? clickAmount,
    int? cashSafeId,
    int? bankSafeId,
    int? clickSafeId,
    double deliveryFee = 0,
    int? deliveryCompanyId,
    int? courierId,
    String? deliveryStatus,
    String? notes,
    String? saleType,
    int? costCenterId,
    String? platformOrderNumber,
    String? adhocCustomerName,
    String? adhocCustomerPhone,
    String? adhocCustomerNote,
    // Spec 151 (E-01): net-base per-line VAT (before-tax net, tax, rate),
    // index-aligned with [items], as computed by [completeSalesTransaction]'s
    // two-pass. When supplied, each persisted line uses these net values so it
    // reconciles with the header and a return reverses only real output-VAT.
    // When null — the currently-unwired CreateSalesInvoiceUseCase path (E-05) —
    // the raw gross `CartItemEntity.taxAmount` is used verbatim, preserving that
    // path's existing behaviour.
    List<({double beforeTax, double tax, double rate})>? netLines,
    // C2 (v183) — invoice-level «حساب المبيعات»; `null` ⇒ mapped default.
    int? revenueAccountId,
    // I-3 — cloud field document identity (see [SaleRequest.globalId]).
    String? globalId,
    DateTime? invoiceDate,
    RepStamp? repStamp,
    bool cashOutsideDrawer = false,
    Map<int, double> provisionalCosts = const {},
    double loyaltyRedeemValue = 0,
    String? source,
  }) async {
    // Spec 002 (B1): mint the globalId here so the local insert and the
    // post-commit fire-and-forget push share the same identity. Without
    // this, non-POS invoices created on a cashier-mode client never reach
    // the server until an admin manually triggers pushLocalSalesToServer.
    // M3 / MIR-009: local-first write; no console outbox => phantom invoice.
    if (WriteRouter.isMirrorActive) {
      throw MirrorOfflineException.invoiceRefused();
    }
    final saleGlobalId = globalId ?? UuidV7.generate();
    // Spec 007 / FR-005: gate the server push on the broadened
    // `SyncInterceptor.isClientMode` (true for client OR mirror) so mirror
    // admins' invoices reach HQ. The legacy `NetworkService.isClient` was
    // false in mirror mode, silently dropping the entire push branch.
    final isClientMode = SyncInterceptor.isClientMode;

    // ── ح‑١: لا يتحرّك درجٌ إلا وعليه ورديّةٌ مفتوحة ──
    //
    // مواصفة 2026-08-18. يسري على **البيع والمرتجع السريع** كليهما: كلاهما
    // يمرّ من هنا، وكلاهما يحرّك نقداً ماديّاً في درجٍ أمام الجهاز.
    //   * مرتجعٌ سريعٌ بلا ورديّة ⇒ نقدٌ يخرج بلا نافذة ⇒ عجزٌ وهميّ.
    //   * بيعةٌ بلا ورديّة ⇒ نقدٌ يدخل بلا نافذة ⇒ **فائضٌ وهميّ**: يُقيَّد
    //     مدين نقدية / دائن إيراد فائض، والمبلغُ نفسُه قُيِّد بقيد البيعة —
    //     فالنقديةُ في الأستاذ مرّتين وإيرادٌ لا وجودَ له.
    //
    // لا يُحجَب المديرُ: `resolveOpenShiftForDrawer` يقبل ورديّةَ الكاشير على
    // فرعه، ولا يُسأل إلا حين لا ورديّةَ إطلاقاً (ففتحُها الصوابُ الوحيد).
    //
    // وموضعُه هنا لا في `sales_mutations_dao.createSalesInvoice` **عن قصد**:
    // الخادمُ ينادي الـDAO مباشرةً (`api_sales_handler`)، ولا ورديّةَ للخادم،
    // فحارسٌ هناك كان سيرفض كلَّ بيعةٍ ومرتجعٍ يصله من عميل. الأوركستريتر
    // مسارُ الأجهزة التي أمامها درجٌ — standalone والعميل — وهو من يُحرَس.
    //
    // والآجلُ والبنكيُّ و`click` تمرّ بلا عائق: لا درجَ لها.
    final drawerCash = SalesReturnRefundSplit.cashTouchingDrawer(
      paid: paid,
      paymentMethod: paymentMethod,
      cashAmount: cashAmount,
      bankAmount: bankAmount,
    );
    if (!cashOutsideDrawer &&
        drawerCash > 0 &&
        await _db.resolveOpenShiftForDrawer(userId) == null) {
      throw ShiftRequiredException(cashAmount: drawerCash);
    }

    final invoiceId = await _db.transaction(() async {
      // 1. Generate invoice number — Cluster 027 / Issue 5 (counter mix):
      // returns share canonical SRET counter, regular sales use SINV. Without
      // this branch every quick-return ate a number from the SINV sequence
      // (gaps in the displayed sales numbering and zero return numbering).
      final isReturn = saleType == 'return';
      final invoiceNumber = await _db.generateInvoiceNumber(
        isReturn ? 'RET-' : 'INV',
      );

      // 2. Create item companions
      //
      // Spec 151 (E-01): when the POS/standalone caller supplies [netLines]
      // (via completeSalesTransaction), build each line from the net-base
      // per-line VAT so SUM(line.tax)==header.tax, SUM(line.total)==header.total
      // (no invoice discount), and taxEnabled=false ⇒ line tax 0. When null
      // (the unwired CreateSalesInvoiceUseCase path, E-05) fall back to the raw
      // gross CartItemEntity.taxAmount — behaviour unchanged for that dead path.
      final itemCompanions = <SalesInvoiceItemsCompanion>[];
      final useNetLines = netLines != null && netLines.length == items.length;
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        if (useNetLines) {
          final net = netLines[i];
          final returnWac = isReturn // WAC المرتجع
              ? (await _db.getProductById(item.productId))?.costPrice
              : null;
          itemCompanions.add(buildSalesLineCompanion(
            item: item,
            netBeforeTax: net.beforeTax,
            netTax: net.tax,
            netRate: net.rate,
            costPrice: returnWac ?? provisionalCosts[item.productId],
          ));
        } else {
          itemCompanions.add(SalesInvoiceItemsCompanion.insert(
            invoiceId: 0, // Will be set by DAO
            productId: item.productId,
            quantity: item.quantity,
            unitName: Value(item.selectedUnitName),
            quantityInBase: Value(item.quantityInBase),
            unitPrice: item.customPrice ?? item.unitPrice,
            total: (item.customPrice ?? item.unitPrice) * item.quantity +
                item.taxAmount,
            taxRate: Value(item.taxRate),
            taxAmount: Value(item.taxAmount),
            note: Value(item.note),
          ));
        }
      }

      final warehouse = await _db.getWarehouseById(warehouseId);
      final branchId = warehouse?.branchId;
      // Feature 009 / T025: resolve the active shortage policy via the
      // three-tier service (per-terminal → per-branch → global default).
      // The legacy `enable_negative_sales` toggle is now a *fallback*
      // only — if the admin hasn't picked an explicit per-install policy
      // yet, we honour the old toggle so existing installs keep their
      // current behaviour (Constitution I). New deployments rely on the
      // settings-screen entry from T027.
      //
      // Resolved BEFORE the invoice is persisted: the sold item's own stock
      // deduction runs inside `createSalesInvoice`, and it used to consult
      // only `enable_negative_sales` / the product flag — so a sale the
      // configured policy allows failed there before this policy was read.
      final terminalId =
          PosTerminalRegistrationService.instance.getCurrentTerminalId();
      final stockPolicy = await StockShortagePolicyService.resolveForSaleWith(
        get: _db.getSettingValue,
        terminalId: terminalId,
        branchId: branchId,
      );

      final clientRecipe = isClientMode &&
          await _db.anyRecipeComponentsOnly(items.map((i) => i.productId));
      // 3. Persist invoice via DAO
      final invoiceId = await _db.createSalesInvoice(
        globalId: saleGlobalId,
        invoiceNumber: invoiceNumber,
        customerId: customerId,
        warehouseId: warehouseId,
        userId: userId,
        subtotal: subtotal,
        discount: discount,
        tax: tax,
        total: total,
        paid: paid,
        roundingAdjustment: roundingAdjustment,
        paymentMethod: paymentMethod,
        items: itemCompanions,
        saleType: saleType ?? 'default',
        costCenterId: costCenterId,
        cashAmount: cashAmount,
        bankAmount: bankAmount,
        clickAmount: clickAmount,
        cashSafeId: cashSafeId,
        bankSafeId: bankSafeId,
        clickSafeId: clickSafeId,
        deliveryFee: deliveryFee,
        deliveryCompanyId: deliveryCompanyId,
        courierId: courierId,
        deliveryStatus: deliveryStatus,
        notes: notes,
        platformOrderNumber: platformOrderNumber,
        adhocCustomerName: adhocCustomerName,
        adhocCustomerPhone: adhocCustomerPhone,
        adhocCustomerNote: adhocCustomerNote,
        // see SalesMutationsDao.createSalesInvoice → deferAutoPost. 025: client
        // mode + recipe line: the server consumes/posts, so skip both locally.
        deferAutoPost: isReturn ? false : (!isClientMode || clientRecipe),
        recipeComponentsOnly: isReturn ? false : (!isClientMode || clientRecipe),
        allowNegativeStock:
            stockPolicy == StockShortagePolicy.allowNegative,
        revenueAccountId: revenueAccountId,
        invoiceDate: invoiceDate,
        repStamp: repStamp,
        loyaltyRedeemValue: loyaltyRedeemValue,
        source: source,
      );

      // Fetch the generated invoice record
      final invoice = await (_db.select(_db.salesInvoices)
            ..where((s) => s.id.equals(invoiceId)))
          .getSingleOrNull();
      if (invoice == null) return invoiceId; // U-04: Safety guard

      // 4. أوامرُ التحضير **لا** تُولَد هنا — الطاولاتُ وحدَها تُحضَّر.
      //
      // كان هنا نداءٌ لـ`generateKitchenWorkOrder` على كلِّ فاتورةٍ تُنشَأ،
      // بلا شرطٍ على `saleType` رغم أنه متاحٌ في هذه الدالّة نفسِها. فكان:
      //   • المرتجعُ يولّد أمرَ تحضير — أصنافٌ مرتجَعةٌ تُطلَب من الطبّاخ.
      //   • صنفُ الطاولة يُطلَب مرّتين: مرّةً لحظةَ الطلب من شاشة الطاولة،
      //     ومرّةً هنا لأن التحصيل يُنشئ فاتورةَ مبيعات.
      //
      // المصدرُ الوحيدُ لأمر التحضير الآن `table_pos_operations.dart` لحظةَ
      // إرسال الطلب. يحرسه
      // `test/structural/kitchen_work_orders_from_tables_only_test.dart`.

      // 5. Accounting — ATOMIC with invoice (P0-01 fix)
      // No try/catch: an accounting failure MUST propagate to rollback the
      // enclosing transaction so the invoice is never committed without a GL
      // entry.
      final savedItems = await (_db.select(_db.salesInvoiceItems)
            ..where((i) => i.invoiceId.equals(invoiceId)))
          .get();

      String? branchName;
      String? regionName;
      if (branchId != null) {
        final branchRow = await (_db.select(_db.branches)
              ..where((b) => b.id.equals(branchId))
              ..limit(1))
            .getSingleOrNull();
        branchName = branchRow?.name;
        if (branchRow?.regionId != null) {
          final regionRow = await (_db.select(_db.regions)
                ..where((r) => r.id.equals(branchRow!.regionId!))
                ..limit(1))
            .getSingleOrNull();
          regionName = regionRow?.name;
        }
      }

      // 4.5 [Feature 009 / T018] Auto-deplete raw materials for any line
      // whose product has an active auto-deplete BOM. Gated on
      // `!isClientMode` per R4 / Constitution III: in client/mirror mode
      // the SERVER runs the auto-deplete (T020) so we don't double-deduct.
      // The shortage-policy string is currently hard-coded to
      // 'allow_negative' (the schema default); T025 (US2) will resolve it
      // from StockShortagePolicyService.
      List<CogsLine>? cogsBreakdown;
      // Invoice lines whose cost the breakdown already covers — see
      // SaleAutoDepleteResult.coveredSaleItemIds.
      Set<int>? autoDepletedItemIds;
      // `saleType != 'return'` mirrors the guard on the JE at the bottom of
      // this method. A return runs through this same DAO with the quantities
      // POSITIVE, so auto-deplete would consume the raw materials A SECOND
      // TIME instead of giving them back: the finished item is restored to
      // stock and its inputs are deducted again. Returning a BOM meal ate
      // another meal's worth of ingredients.
      //
      // Reversal is a different operation with its own implementation —
      // `reverseSaleConsumption` (manufacturing_dao), which the returns
      // dialog already calls via returns_repository_impl. Auto-deplete simply
      // has no role on a return.
      final isReturnSale = saleType == 'return';
      if (!isClientMode && !isReturnSale) {
        final saleLineRefs = savedItems
            .map((item) => SaleLineRef(
                  saleItemId: item.id,
                  productId: item.productId,
                  // ⚠️ **بوحدة الأساس**، لا بوحدة البيع. `item.quantity`
                  // بالوحدة المباعة و`quantityInBase` معاملُ تحويلها
                  // (‏افتراضُه ١٫٠). ومضاعِفُ قائمة المكوّنات يُشتقّ من هذا
                  // الرقم، فبيعُ «صينيّة ×١٢» كان يستهلك خاماتِ **وجبةٍ
                  // واحدة**: أحدَ عشرَ مثيلاً من الخامات يخرج بلا أثرٍ في
                  // المخزون ولا في التكلفة.
                  // ومسارُ المخزون العاديُّ يضرب المعاملَ منذ البداية
                  // (`sales_mutations_dao`)، فمسارُ المكوّنات وحدَه شذّ.
                  qty: item.quantity *
                      (item.quantityInBase > 0 ? item.quantityInBase : 1.0),
                  warehouseId: warehouseId,
                ))
            .toList();
        try {
          final result = await _db.applyAutoDepleteForSale(
            saleInvoiceId: invoiceId,
            items: saleLineRefs,
            branchId: branchId,
            shortagePolicy: stockPolicy.wireName,
            saleGlobalId: saleGlobalId,
            posTerminalId: terminalId,
          );
          cogsBreakdown = result.cogsBreakdown;
          autoDepletedItemIds = result.coveredSaleItemIds;
        } on InsufficientStockException catch (e) {
          // Feature 009 / T026 (FR-016): rewrap into a plain Exception
          // carrying a clean Arabic message so the POS / sales-invoice
          // screen's generic catch shows a user-friendly toast instead
          // of leaking the type name. The transaction rolls back via
          // the rethrow.
          final shortages = e.shortages;
          final lines = (shortages == null || shortages.isEmpty)
              ? e.message
              : shortages.entries
                  .map((s) =>
                      '• ${s.value.name}: متوفر ${s.value.available}، مطلوب ${s.value.required.toStringAsFixed(2)}')
                  .join('\n');
          throw Exception(
            'تعذّر إتمام الفاتورة بسبب نقص الخامات:\n$lines',
          );
        } on BomCycleException catch (e) {
          throw Exception(
            'دورة فى تعريف قائمة الخامات (BOM) — راجع الإعدادات. '
            'المسار: ${e.path.join(' → ')}',
          );
        } on InvalidPolicyException catch (e) {
          throw Exception(e.message);
        }
      }

      // Cluster 023 / Issue 1 — for saleType='return' the DAO already
      // posted the JE via autoPostSalesReturn (correct contra-revenue
      // direction). Calling generateSalesAccountingEntry here would post
      // a second, wrong-direction JE (Dr Cash / Cr Sales) that the dedup
      // guard might keep instead. So skip the regular sales JE for returns.
      //
      // ALSO skip in client/mirror mode — the mirror of the `!isClientMode`
      // auto-deplete gate above (R4 / Constitution III): "the SERVER runs it
      // so we don't double-post". In client mode the server autoposts the
      // sale's revenue JE when it receives the submitSale POST below
      // (api_sales_handler → autoPostCashSale, keyed on referenceType='sale'
      // + a DETERMINISTIC globalId). This local factory JE instead used
      // referenceType='sales_invoice' + a RANDOM globalId + the client-local
      // invoiceId, so it never deduped against the server's JE and BOTH
      // revenue entries survived in the server GL — the GL-sourced dashboard
      // "revenue" card then read ~2× the invoice-based sales screen. The
      // authoritative JE comes back via DeltaPull, exactly like the POS path
      // (insertSalesInvoiceWithoutStock, which never posts locally).
      if (saleType != 'return' && !isClientMode) {
        await guardAccountingPost('sale', () async => _accountingService.generateSalesAccountingEntry(
          invoiceId: invoiceId,
          invNumber: invoice.invoiceNumber,
           invoiceTotal: total,
          salesDiscount: invoice.discount,
          loyaltyDiscount: loyaltyRedeemValue,
          tax: tax,
          paid: invoice.paid,
          // ⚠️ **الفرقُ يُطرَح هنا ويُمرَّر سطراً هناك.** بدون الطرح تُقرأ
          // بيعةٌ مقرَّبةٌ هبوطاً «عليها باقٍ» فيُفتَح `Dr 1121` وهميّ؛ وبدون
          // التمرير يختلّ القيدُ صعوداً فتُرفَض البيعةُ كاملةً.
          remaining: total - invoice.paid - roundingAdjustment,
          roundingAdjustment: roundingAdjustment,
          paymentMethod: paymentMethod,
          deliveryFee: deliveryFee,
          items: savedItems,
          customerId: invoice.customerId,
          costCenterId: costCenterId,
          branchId: branchId,
          branchName: branchName,
          regionName: regionName,
          invoiceDate: invoice.invoiceDate,
          cogsBreakdown: cogsBreakdown,
          autoDepletedItemIds: autoDepletedItemIds,
          revenueAccount:
              await _db.resolveSalesRevenueAccountOverride(invoiceId),
        ));
      }

      return invoiceId;
    });

    // Spec 002 (B1): push a non-POS invoice to the server at once (client mode;
    // the console is refused above - it has no outbox).
    if (isClientMode) {
      try {
        final invoice = await (_db.select(_db.salesInvoices)
              ..where((s) => s.id.equals(invoiceId)))
            .getSingleOrNull();
        if (invoice != null) {
          final syncItems = <SyncSaleItem>[];
          for (final item in items) {
            final itemSubtotal =
                (item.customPrice ?? item.unitPrice) * item.quantity;
            final itemDiscount = itemSubtotal * (item.discountPercent / 100);
            final product = await _db.getProductById(item.productId);
            syncItems.add(SyncSaleItem(
              productId: item.productId,
              quantity: item.quantity,
              unitPrice: item.unitPrice,
              discount: item.discountPercent,
              taxRate: 0,
              taxAmount: item.taxAmount,
              total: itemSubtotal - itemDiscount + item.taxAmount,
              note: item.note,
              costPrice: product?.costPrice ?? 0,
              quantityInBase: item.quantityInBase,
            ));
          }
          // Look up cashier identity for server-side user resolution
          // (same pattern as completeSalesTransaction lines 286-293).
          String? createdByUsername;
          String? userGlobalId;
          try {
            final cashier = await (_db.select(_db.users)
                  ..where((u) => u.id.equals(userId))
                  ..limit(1))
                .getSingleOrNull();
            createdByUsername = cashier?.username;
            userGlobalId = cashier?.globalId;
          } catch (error, stack) {
            unawaited(DiagnosticLogger.logError(
              'SALE-SYNC',
              'optional sync metadata lookup failed',
              error,
              stack,
            ));
          }

          // Spec 117 (Bug G) — resolve branchId من warehouse للـ syncRequest.
          // قبلاً كان مفقوداً من الـ payload فالـ mirror يرسل branchId=null
          // فالـ server يحفظ الفاتورة بدون فرع → غير منسوبة لـ filters الفروع.
          int? resolvedBranchIdForSync;
          try {
            final wh = await _db.getWarehouseById(warehouseId);
            resolvedBranchIdForSync = wh?.branchId;
          } catch (error, stack) {
            unawaited(DiagnosticLogger.logError(
              'SALE-SYNC',
              'optional sync metadata lookup failed',
              error,
              stack,
            ));
          }

          final syncRequest = {
            'globalId': saleGlobalId,
            'invoiceNumber': invoice.invoiceNumber,
            'clientIpSuffix': 'CL',
            'customerId': customerId,
            'warehouseId': warehouseId,
            'branchId': resolvedBranchIdForSync,
            'userId': userId,
            'createdByUsername': ?createdByUsername,
            if (userGlobalId != null && userGlobalId.isNotEmpty)
              'userGlobalId': userGlobalId,
            'costCenterId': costCenterId,
            'subtotal': subtotal,
            'discount': discount,
            'tax': tax,
            'total': total,
            'paid': paid,
            // نفسُ سببِ الحمولة الأخرى: الحقلُ يُحفَظ محلّيّاً في هذه الدالّة
            // نفسِها، فإسقاطُه من دفعتِها يجعل الخادمَ يبني قيداً مختلفاً.
            'roundingAdjustment': roundingAdjustment,
            'paymentMethod': paymentMethod,
            'deliveryFee': deliveryFee,
            'notes': notes,
            'cashAmount': cashAmount,
            'bankAmount': bankAmount,
            'saleType': saleType,
            'items': syncItems.map((i) => i.toJson()).toList(),
            'invoiceDate': invoice.invoiceDate.toIso8601String(),
            'adhocCustomerName': adhocCustomerName,
            'adhocCustomerPhone': adhocCustomerPhone,
            'adhocCustomerNote': adhocCustomerNote,
            'cashSafeId': cashSafeId,
            'bankSafeId': bankSafeId,
            'clickSafeId': clickSafeId,
            'clickAmount': clickAmount,
            'deliveryCompanyId': deliveryCompanyId,
            'courierId': courierId,
            'deliveryStatus': deliveryStatus,
            // C2: the server posts the authoritative JE — it must credit the
            // same revenue account the client stored.
            'revenueAccountId': ?revenueAccountId,
          };

          debugPrint(
              '[SALE-SYNC] Submitting non-POS sale to server (fire-and-forget)...');
          unawaited(DiagnosticLogger.log('SALE-SYNC',
              'submit non-POS invoice=${invoice.invoiceNumber} userId=$userId '
              'total=$total globalId=$saleGlobalId'));
          await ClientWriteInterceptor.dispatchWrite(
            () => ClientWriteInterceptor.submitSale(syncRequest).then((serverId) {
              debugPrint('[SALE-SYNC] Server response: serverId=$serverId');
              unawaited(DiagnosticLogger.log('SALE-SYNC',
                  serverId != null
                      ? '✓ accepted non-POS invoice=${invoice.invoiceNumber} → '
                          'serverId=$serverId'
                      : '⏳ queued offline non-POS invoice=${invoice.invoiceNumber} '
                          '(server unreachable, will retry from sync_outbox)'));
              return serverId;
            }, onError: (Object e) {
              unawaited(DiagnosticLogger.log('SALE-SYNC',
                  '❌ sync error non-POS invoice=${invoice.invoiceNumber}: $e'));
              throw e;
            }),
            tag: 'SALE-SYNC',
            surfaceRejection: true,
          );
        }
      } on ServerRejectedException {
        rethrow; // DEFECT-030: show HQ's refusal, not a "setup failure"
      } catch (e) {
        debugPrint('[SALE-SYNC] Non-POS sync setup failed: $e');
        unawaited(DiagnosticLogger.log('SALE-SYNC',
            '❌ non-POS setup failed invoiceId=$invoiceId: $e'));
      }
    }

    return invoiceId;
  }

  /// Complete a full sales transaction — validates, calculates totals, enforces
  /// credit limits, then routes to either the client-sync path or the local
  /// standalone path.
  Future<SaleResult> completeSalesTransaction(SaleRequest request) async {
    // Spec 007: broadened predicate (mirror-mode pushes too).
    // DEFECT-001/002 — إنفاذ الصلاحيات في القمع الواحد قبل أيّ أثر.
    final denied = await SalePermissionGate(_db).check(request);
    if (denied != null) return SaleResult.failure(denied.message);

    final isClientMode = SyncInterceptor.isClientMode;
    final syncInterceptorActive = SyncInterceptor.isClientMode;
    debugPrint('[SALE] Mode: ${NetworkService.instance.mode}, isClient: $isClientMode, '
        'syncInterceptor: $syncInterceptorActive, '
        'interceptorInstance: ${SyncInterceptor.instance != null}');

    // Spec 131 (FR-005) — sale-time pre-flight check. On mirror/client mode
    // verify that every direct master-data foreign key referenced by the
    // sale exists in the local cache. Any miss throws
    // MirrorCacheDivergenceException, which the catch at the top of this
    // method converts to the Fatal-screen path (Spec 131 FR-006). Server
    // and standalone modes bypass — they're authoritative against their
    // own DB.
    await _preflightSaleParity(request);

    // 1. Calculate Totals (once for both Sync and Local)
    // Cluster 034 follow-up — every monetary value goes through
    // FinancialUtils.round (half-up at AppConstants.decimalPlaces) so
    // accumulated floating-point drift can't leak into the DB or the
    // server submit. Without rounding, totals like `2.1033599999999995`
    // appeared in the field log instead of `2.10`, producing piastre-
    // level mismatches across invoices and POS receipts.
    //
    // B3 (owner decision) — an item flagged `products.tax_exempt` is taxed at
    // 0 %. The flag is read from the DB here (authoritative for every caller:
    // POS, sales invoice, exchange, mirror) and OR-ed with the line's own
    // flag; the rate rule itself lives in `effectiveItemTaxRate`.
    final exemptProductIds = await _db.getTaxExemptProductIds(
      request.items.map((item) => item.productId),
    );
    double lineRate(CartItemEntity item) => request.taxEnabled
        ? effectiveItemTaxRate(
            rate: item.taxRate,
            exempt:
                item.taxExempt || exemptProductIds.contains(item.productId),
            companyDefault: request.taxPercent,
          )
        : 0.0;
    final lineDiscounts = request.items
        .map((item) => FinancialUtils.round(
            (item.customPrice ?? item.unitPrice) * item.quantity *
                (item.discountPercent / 100)))
        .toList();
    final itemDiscountTotal = lineDiscounts.fold<double>(0, (sum, value) => sum + value);
    final subtotalBeforeDiscount = request.items.fold<double>(
      0,
      (sum, item) => sum + (item.customPrice ?? item.unitPrice) * item.quantity,
    );
    // استبدال النقاط (خصم قبل الضريبة): رفضٌ مبكر.
    final loyDenied = await _db.loyaltyRedeemDenial(
        customerId: request.customerId,
        value: request.loyaltyRedeemValue,
        net: FinancialUtils.round(subtotalBeforeDiscount - itemDiscountTotal) -
            request.manualInvoiceDiscountOn(
                subtotalBeforeDiscount - itemDiscountTotal));
    if (loyDenied != null) return SaleResult.failure(loyDenied);
    final totals = FinancialUtils.calculateInvoiceTotals(
      items: request.items
          .map((item) => (
                quantity: item.quantity,
                unitPrice: item.customPrice ?? item.unitPrice,
                taxRatePercent: lineRate(item),
              ))
          .toList(),
      globalDiscountAmount:
          request.invoiceDiscountOn(subtotalBeforeDiscount - itemDiscountTotal),
      lineDiscountAmounts: lineDiscounts,
      deliveryFee: request.deliveryFee,
      pricesIncludeTax: request.pricesIncludeTax,
    );
    final totalTax = totals.totalTax;
    // Inclusive line prices already contain VAT; exclude the extracted tax
    // from the display subtotal so subtotal - discount + tax + delivery balances.
    final subtotal = request.pricesIncludeTax
        ? FinancialUtils.round(totals.subtotal - totalTax)
        : totals.subtotal;
    final totalDiscountValue = totals.totalDiscount;
    final perLineTax = totals.lineTaxes;
    final perLineBeforeTax = totals.lineNets;
    final perLineRate = request.items.map(lineRate).toList();
    final syncItems = <SyncSaleItem>[];

    for (var i = 0; i < request.items.length; i++) {
      final item = request.items[i];
      final lineTax = perLineTax[i];

      // ALWAYS build sync items in client mode (even if SyncService is null)
      if (isClientMode) {
        // M-07 FIX: Look up actual cost price instead of hardcoding 0
        final product = await _db.getProductById(item.productId);
        syncItems.add(SyncSaleItem(
          productId: item.productId,
          quantity: item.quantity,
          unitPrice: item.unitPrice,
          discount: item.discountPercent,
          taxRate: perLineRate[i],
          taxAmount: lineTax,
          total: FinancialUtils.round(perLineBeforeTax[i] + lineTax),
          note: item.note, // POS-6 FIX: Include item notes
          costPrice: product?.costPrice ?? 0, // M-07 FIX: Use actual WAC cost price
          quantityInBase: item.quantityInBase,
        ));
      }
    }

    final finalDiscount = totalDiscountValue;
    final finalTotal = totals.grandTotal;

    // 2a. Cluster 035 / Issue 3 — business rule: sales to a delivery-company
    // party are ALWAYS credit/آجل, regardless of what the cashier typed in the
    // payment-method dropdown. Without this override, a delivery_company
    // accidentally rung up as "cash" creates a phantom cash receipt in the
    // company's ledger while the real-world balance still owes the merchant
    // the full amount. The rule was confirmed by the user as "متفق عليه من
    // البداية" on 2026-05-12 (memory: delivery_companies_credit_default).
    //
    // Implemented as local `effective*` variables instead of mutating
    // SaleRequest (which is immutable) — every reference below to
    // payment/paid/cash/bank/click now flows through these vars.
    String effectivePaymentMethod = request.paymentMethod;
    double effectivePaid = request.paidAmount;
    double? effectiveCash = request.cashAmount;
    double? effectiveBank = request.bankAmount;
    double? effectiveClick = request.clickAmount;

    // ── الإجماليُّ المقرَّب حسب السياسة — يُقرأ **قبل** فحص الحدّ الائتمانيّ ──
    //
    // الفحصُ أدناه يقارن `finalTotal - effectivePaid`، وبيعةٌ نقديّةٌ مقرَّبةٌ
    // هبوطاً تُظهر «باقياً» وهميّاً بمقدار الفرق — فتُرفَض على عميلٍ بلغ حدَّه
    // الائتمانيَّ بسبب ثلاثةِ قروشٍ ليست ديناً أصلاً.
    final storedRounding = await _db.getSettingValue('pos_total_rounding');
    final roundingStep = quickSaleRoundingStep(QuickSalePolicyValues(
      storedRounding == null
          ? const <String, String>{}
          : <String, String>{'pos_total_rounding': storedRounding},
    ));
    final policyRoundedTotal = roundingStep > 0
        ? FinancialUtils.round(
            quickSaleRoundedTotal(total: finalTotal, step: roundingStep))
        : finalTotal;

    /// هل سُدِّدت الفاتورةُ بالكامل — مع اعتبارِ فرق التقريب **ليس ديناً**؟
    double outstandingAfterRounding() =>
        FinancialUtils.isSettlementDust(effectivePaid - policyRoundedTotal)
            ? 0.0
            : finalTotal - effectivePaid;

    // DEFECT-010: لا ذمّة بلا عميل.
    final noParty = await SaleCreditPartyGuard(_db)
        .check(request, outstanding: outstandingAfterRounding());
    if (noParty != null) return SaleResult.failure(noParty);
    // 2b. Credit limit enforcement + delivery-company override.
    // Merged into a single block to avoid double-fetching the party.
    if (!request.isReturn && request.customerId != null) {
      final customer = await _db.getPartyById(request.customerId!);

      if (customer != null && customer.isDeliveryCompany) {
        unawaited(DiagnosticLogger.log(
            'SALE-POLICY',
            'forced credit for delivery_company customerId=${request.customerId} '
                'name=${customer.name} '
                '(original paymentMethod=${request.paymentMethod} '
                'paid=${request.paidAmount})'));
        effectivePaymentMethod = 'credit';
        effectivePaid = 0;
        effectiveCash = 0;
        effectiveBank = 0;
        effectiveClick = 0;
      }

      // Use the effective paid value so the credit-limit check applies
      // after the delivery-company override (otherwise paid==full bypasses
      // the limit entirely).
      //
      // وفرقُ التقريب لا يُعَدّ ديناً — انظر `outstandingAfterRounding` أعلاه.
      // وتجاوزُ شركة التوصيل يصفّر المقبوضَ فلا ينطبق شرطُ التقريب ويعود
      // الباقي كاملاً، وهو المطلوب.
      final remaining = outstandingAfterRounding();
      if (remaining > 0.01) {
        // فحصٌ مبكّر بلا تدقيق (المسجِّل هو الـDAO عند الإصدار الفعليّ).
        try {
          await enforceCreditLimit(
            _db,
            partyId: request.customerId,
            newCredit: remaining,
            userId: request.userId,
            isSupplier: false,
            audit: false,
          );
        } on CreditLimitExceededException catch (e) {
          return SaleResult.failure(e.toString());
        }
      }
    }

    // ── تقريبُ الإجماليّ (`pos_total_rounding`) ─────────────────────────────
    //
    // **الفاتورةُ تبقى بإجماليها الحقيقيّ، والمقبوضُ وحدَه يُقرَّب**، والفرقُ
    // يُحمَل على `4319 فروق تقريب` بسطرٍ صريحٍ في القيد. والأشكالُ الثلاثةُ
    // البديلةُ كلُّها معطوبةٌ ومقيسة (‏تدقيقٌ محاسبيٌّ 2026-08-30):
    //
    //   • تقريبُ المقبوض **صعوداً** بلا سطرٍ مقابل ⇒ «المدين لا يساوي
    //     الدائن» فيُرمى القيدُ ويصير dead-letter دائماً — وقد خرج المخزونُ
    //     ودخل النقدُ الدرجَ فعلاً، لأنّ الترحيل يقع **خارج** معاملة الفاتورة.
    //   • تقريبُه **هبوطاً** ⇒ ذمّةٌ مدينةٌ وهميّةٌ تتراكم على حساب المراقبة
    //     لزبونٍ عابرٍ بلا حسابٍ فرعيّ، والفاتورةُ تبقى `pending` أبداً.
    //   • تقريبُ `total` نفسِه ⇒ **يتّزن ويكذب**، وهو الأخطرُ لأنّه لا يصرخ:
    //     `_deriveBalancedLegs` تشتقّ الأطرافَ من `sale.total` فتتوازن
    //     بالبناء مهما كان الرقم، فيُبتلَع الفرقُ في `4121 مبيعات` أو في
    //     `4212 خصم المبيعات` بلا سطرٍ ولا تشخيص — والميزانُ يقفل والمدقّقُ
    //     لا يجد شيئاً. (‏٤٠٠ فاتورة/يوم × ٣٠٠ يوم × ٠٫٠١٢٥ ≈ ١٥٠٠ ج.م سنويّاً)
    //
    // ⚠️ **ونقداً خالصاً وحدَه.** وصفُ الإعداد نفسُه «لأقرب وحدة عملة متاحة
    // فعلاً في الدرج» — فالقيدُ ماديٌّ في الدرج لا في الحساب. البطاقةُ
    // والتحويلُ يسدّدان القرشَ بالضبط، فتقريبُهما يخترع فرقاً لا وجودَ له.
    //
    // ⚠️ **وعلى المسدَّد بالكامل وحدَه.** البيعةُ الآجلةُ أو المسدَّدةُ جزئيّاً
    // باقيها دَينٌ حقيقيّ، وتقريبُه كان سيخلط فرقَ التقريب بالدَّين فيضيع
    // الاثنان.
    //
    // ⚠️ **وبعد تجاوزِ شركة التوصيل عمداً**: التجاوزُ يصفّر المقبوض ويحوّل
    // البيعةَ إلى `credit`، فحسابُ التقريب قبلَه كان سيُقرِّب بيعةً لا تمسّ
    // درجاً أصلاً.
    // ⚠️⚠️ **يُشتقُّ ممّا قُبض فعلاً — ولا يُعاد كتابةُ `paid` بحالٍ.**
    //
    // النسخةُ الأولى كانت تُقرِّب `effectivePaid` **هنا**، أي **بعد** أن
    // عدّ الكاشيرُ النقدَ وأعاد الباقيَ على الإجماليِّ غيرِ المقرَّب (‏حوارُ
    // `PosCashTenderingDialog` يستقبل الإجماليَّ الخام). فالدرجُ يحوي ١١٤٫٠٨
    // والدفترُ يقول ١١٤٫٠٠ ⇒ **فرقُ ورديّةٍ يخلقه الإعدادُ الذي وُجد ليمنعه**،
    // بمقدار ٠٫٠٨ لكلِّ بيعةٍ — ٤٠٠ بيعة/يوم عند خيار الجنيه تكسر كلَّ سقوف
    // `diffmax` وتفرض تبريراً مكتوباً كلَّ ورديّة.
    // (‏بلاغُ التدقيق المحاسبيّ 2026-08-30 · BLOCKER-1)
    //
    // فالقرارُ يقع **مرّةً واحدةً في شاشة الكاشير** قبل عدِّ النقد، وهنا
    // يُتحقَّق منه فحسب: إن كان المقبوضُ يساوي المقرَّبَ فالفرقُ فرقُ تقريب.
    // ومنادٍ لم يُقرِّب (‏الـAPI · UralCash · الحجوزات) يصل بـ`paid` مساوياً
    // للإجماليِّ الحقيقيّ فلا ينطبق الشرطُ ويبقى سلوكُه حرفاً بحرف.
    double roundingAdjustment = 0;
    if (!request.isReturn) {
      // `== 'cash'` صراحةً لا «لا بنكَ ولا كليك»: بيعةُ البطاقة تمرّ بـ
      // `bankAmount == null` كذلك، فالفحصُ السلبيُّ وحدَه كان يعدّها نقداً.
      final isPureCash = effectivePaymentMethod == 'cash' &&
          (effectiveBank ?? 0) == 0 &&
          (effectiveClick ?? 0) == 0;
      // ⚠️ **وبيعةُ التوصيل غيرِ المسلَّمة تُستثنى.** `autoPostCashSale`
      // تحوّلها إلى `_autoPostDeferredRevenue` **قبل** أن تبلغ سطرَ ٤٣١٩،
      // وذلك المسارُ لا يعرف التقريب: المقرَّبُ صعوداً يُنتج مديناً يفوق
      // الدائنَ بفارقٍ فوق السقف فيُرمى القيدُ ويصير dead-letter، والمقرَّبُ
      // هبوطاً يفتح ذمّةً مدينةً صامتة. (‏BLOCKER-2)
      final isImmediateRevenue = request.deliveryStatus == null ||
          request.deliveryStatus!.isEmpty ||
          request.deliveryStatus == 'delivered';
      if (roundingStep > 0 && isPureCash && isImmediateRevenue) {
        if ((effectivePaid - policyRoundedTotal).abs() <= 0.01 &&
            policyRoundedTotal != finalTotal) {
          roundingAdjustment =
              FinancialUtils.round(finalTotal - policyRoundedTotal);
          unawaited(DiagnosticLogger.log(
              'SALE-ROUNDING',
              'total=$finalTotal collected=$effectivePaid '
              'adj=$roundingAdjustment step=$roundingStep'));
        }
      }
    }

    // ── ح‑١ لمسار نقطة البيع ── قبل تفرّعِ `isClientMode` عمداً (شقُّ العميل
    // لا يمرّ بـ`createSalesInvoice`)، ويُقاس على المبالغ **الفعليّة** بعد
    // تجاوز شركة التوصيل (بيعةٌ لا تمسّ درجاً لا تستلزم ورديّة).
    final drawerCash = SalesReturnRefundSplit.cashTouchingDrawer(
      paid: effectivePaid,
      paymentMethod: effectivePaymentMethod,
      cashAmount: effectiveCash,
      bankAmount: effectiveBank,
    );
    if (!request.cashOutsideDrawer &&
        drawerCash > 0 &&
        await _db.resolveOpenShiftForDrawer(request.userId) == null) {
      throw ShiftRequiredException(cashAmount: drawerCash);
    }

    // 3. UUID-First — mint one globalId shared between server and local cache
    final saleGlobalId = request.globalId ?? UuidV7.generate(); // R3 retry-stable

    // ── رقمٌ واحدٌ للبيعة الواحدة ───────────────────────────────────────────
    // ⚠️ كان يُولَّد **مرّتين** بمقدّمتَين مختلفتَين: الرقمُ المُرسَل للسيرفر
    // ببادئة `Receipt` (عدّاد POS)، والرقمُ المحفوظُ محلياً **والمطبوع**
    // ببادئة `INV` (عدّاد SINV). فالورقةُ في يد العميل تحمل رقماً لا يعرفه
    // السيرفر، وعدّادان يتقدّمان لكلّ بيعة ⇒ فجواتٌ دائمةٌ في السلسلتَين
    // (وفجوةُ الترقيم مسألةٌ ضريبيةٌ لا تجميلية، ويرصدها `auditNumberingGaps`).
    //
    // وأسوأُ منه: السحبُ التالي يطابق بـ`global_id` ويستبدل `invoice_number`
    // المحليَّ بما عند السيرفر — فالرقمُ المطبوعُ لا يعود موجوداً في أيّ مكان.
    //
    // والتعليقُ عند الإدخال المحليّ يقول صراحةً «المخبأُ المحليُّ يعكس البادئةَ
    // التي سيسندها السيرفر» — والكودُ كان يفعل عكسَه. فالإصلاحُ يحقّق النيّةَ
    // المكتوبة: يُولَّد **مرّةً** ويُستعمل في الاثنين.
    String? clientSaleNumber;

    // 4. Client Mode: fire-and-forget sync to server
    if (isClientMode) {
      // Cluster 027 / Issue 5 — same branching as the standalone path above:
      // returns advance the SRET counter, sales advance the POS counter.
      final isReturn = request.isReturn || request.saleType == 'return';
      // Keep allocation transactional so a failed request can retry safely.
      // NUM-R6: بصيغة التخزين على الخادم ⇒ المطبوع = المخزَّن.
      final localInvoiceNumber = await stampSaleNumberForServer(
          _db,
          request.invoiceNumber ??
              await _db.transaction(() =>
                  _db.generateInvoiceNumber(isReturn ? 'RET-' : 'Receipt')),
          request.branchId,
          terminalId: PosTerminalRegistrationService.instance
              .getCurrentTerminalId());
      // يُحتفظ به ليستعمله الإدخالُ المحليُّ أدناه بدل توليدِ رقمٍ ثانٍ.
      clientSaleNumber = localInvoiceNumber;

      // P5 (Issue #6): Look up the cashier's username/globalId so the server
      // can resolve the user even when client/server IDs diverge — typical
      // when a cashier was created on the client (locally minted id=2) and
      // the server hasn't seen them yet. Without this fallback, the server's
      // _resolveUserId returns null and the sale either gets attributed to
      // admin or fails outright. Username is the deterministic key.
      String? createdByUsername;
      String? userGlobalId;
      try {
        final cashier = await (_db.select(_db.users)
              ..where((u) => u.id.equals(request.userId))
              ..limit(1))
            .getSingleOrNull();
        createdByUsername = cashier?.username;
        userGlobalId = cashier?.globalId;
      } catch (error, stack) {
            unawaited(DiagnosticLogger.logError(
              'SALE-SYNC',
              'optional sync metadata lookup failed',
              error,
              stack,
            ));
          }

      // v185 — the rep + route this device stamps; the server keeps it.
      final repStamp = await _db.resolveRepStamp(request.customerId);
      final syncRequest = {
        'globalId': saleGlobalId,
        'invoiceNumber': localInvoiceNumber,
        'clientIpSuffix': 'CL',
        'terminalId': ?PosTerminalRegistrationService.instance.getCurrentTerminalId(),
        'customerId': request.customerId,
        'warehouseId': request.warehouseId,
        'userId': request.userId,
        'createdByUsername': ?createdByUsername,
        if (userGlobalId != null && userGlobalId.isNotEmpty)
          'userGlobalId': userGlobalId,
        'branchId': request.branchId,
        'costCenterId': request.costCenterId,
        'subtotal': subtotal,
        'discount': finalDiscount,
        if (request.loyaltyRedeemValue > 0)
          'loyaltyRedeemValue': request.loyaltyRedeemValue,
        'tax': totalTax,
        'total': finalTotal,
        'paid': effectivePaid,
        // ⚠️ **بلا هذا المفتاح يُرحّل الخادمُ قيداً مخالفاً لقيد العميل.**
        // الخادمُ يعيد بناءَ القيد من الحمولة، فغيابُ الفرق يجعله يرى
        // `total > paid` فيفتح ذمّةً مدينةً لا وجودَ لها.
        'roundingAdjustment': roundingAdjustment,
        'paymentMethod': effectivePaymentMethod,
        'deliveryFee': request.deliveryFee,
        'notes': request.notes,
        'cashAmount': effectiveCash,
        'bankAmount': effectiveBank,
        'saleType': request.saleType,
        'items': syncItems.map((i) => i.toJson()).toList(),
        'invoiceDate': DateTime.now().toIso8601String(),
        'adhocCustomerName': request.adhocCustomerName,
        'adhocCustomerPhone': request.adhocCustomerPhone,
        'adhocCustomerNote': request.adhocCustomerNote,
        'cashSafeId': request.cashSafeId,
        'bankSafeId': request.bankSafeId,
        'clickSafeId': request.clickSafeId,
        'clickAmount': effectiveClick,
        'deliveryCompanyId': request.deliveryCompanyId,
        'courierId': request.courierId,
        'deliveryStatus': request.deliveryStatus,
        // C2: the server's JE must credit the invoice's chosen account.
        'revenueAccountId': ?request.revenueAccountId,
        'repEmployeeId': ?repStamp.repEmployeeId,
        'routeId': ?repStamp.routeId,
      };

      // Client: never block the local save on the network, but log each
      // outcome to DiagnosticLogger (release builds hide debugPrint).
      debugPrint('[SALE-SYNC] Submitting sale to server...');
      unawaited(DiagnosticLogger.log('SALE-SYNC',
          'submit invoice=$localInvoiceNumber userId=${request.userId} '
          'total=$finalTotal globalId=$saleGlobalId'));
      // Local persistence (step 5, below) runs AFTER this point, which is what
      // lets the mirror branch abort cleanly: a rejected sale leaves no local
      // invoice at all. Client mode keeps fire-and-forget — the cashier must
      // be able to sell while the server is down.
      // DEFECT-030: an HQ rejection aborts here — nothing saved or queued.
      final rejected = await submitSaleAwaitingVerdict(
        () => request.loyaltyRedeemValue > 0
            ? ClientWriteInterceptor.submitSaleOnlineOnly(syncRequest)
            : ClientWriteInterceptor.submitSale(syncRequest),
        invoice: localInvoiceNumber,
        onlineOnly: request.loyaltyRedeemValue > 0,
      );
      if (rejected != null) return SaleResult.failure(rejected);
    } else {
      // Not in client mode — make this visible too. If the operator
      // expected client mode but isClientMode came back false, the sale
      // would silently never push (the symptom: "saved locally but didn't
      // reach the server"). With this log, the cause is unambiguous.
      unawaited(DiagnosticLogger.log('SALE-SYNC',
          '⚠ NOT client mode — sale stays local '
          '(networkMode=${NetworkService.instance.mode}, '
          'syncInterceptor=$syncInterceptorActive, '
          'instance=${SyncInterceptor.instance != null})'));
    }

    // 5. Local Persistence
    // Cluster 034 follow-up — every step is logged to diagnostic.log (release
    // builds hide debugPrint) to diagnose FK / id-collision local-save failures.
    unawaited(DiagnosticLogger.log('SALE-LOCAL',
        'starting local persistence isClient=$isClientMode '
        'warehouseId=${request.warehouseId} requestBranchId=${request.branchId} '
        'globalId=$saleGlobalId'));
    try {
      int invoiceId;
      if (isClientMode) {
        // Build lightweight companions for local cache only
        // Cluster 027 / Issue 5 — same branching as above so the local
        // cache mirrors the prefix the server will assign.
        final isReturn = request.isReturn || request.saleType == 'return';
        // 066 (D5-001): wrap counter advance + downstream local insert in
        // one outer transaction. insertSalesInvoiceWithoutStock has its own
        // inner transaction() — Drift makes that a SAVEPOINT under this
        // outer txn so counter + invoice + items roll back together.
        invoiceId = await _db.transaction(() async {
        // نفسُ الرقم المُرسَل للسيرفر — لا رقمٌ ثانٍ من عدّادٍ آخر.
        // و`??` احتياطٌ لا أكثر: المسارُ الوحيدُ الذي يبلغ هنا يمرّ بكتلة
        // العميل أعلاه فيُسند القيمة.
        final invoiceNumber = clientSaleNumber ??
            await _db.generateInvoiceNumber(isReturn ? 'RET-' : 'Receipt');
        // ⚠️ فرقُ التقريب يُطرَح — توأمُ `sales_mutations_dao`، وإلا بقيت
        // البيعةُ النقديّةُ المقرَّبة `pending`. (MAJOR-3 · 2026-08-30)
        final remaining = finalTotal - effectivePaid - roundingAdjustment;
        final status = remaining <= 0.01 ? 'completed' : 'pending';

        final itemCompanions = <SalesInvoiceItemsCompanion>[];
        for (var i = 0; i < request.items.length; i++) {
          final item = request.items[i];
          // Feature 016 — stamp cost_price from the local product WAC at
          // sale time, exactly like SalesMutationsDao.createSalesInvoice
          // does on the standalone path. Without this, the mirror's
          // sales_invoice_items.cost_price stays at 0, the analytics
          // COGS query (`SUM(quantity * cost_price)`) returns 0, and
          // صافي الربح comes out inflated by the missing COGS.
          //
          // Per-base-unit convention: cost_price is the WAC of ONE base
          // unit (the same units `quantity` is stored in after unit
          // conversion). The standalone DAO copies `product.costPrice`
          // verbatim with no multiplier — match that exactly.
          final product = await _db.getProductById(item.productId);
          final localWac = product?.costPrice ?? 0.0;

          // Spec 137 P2 / Spec 151 E-01: persist the net-base per-line
          // tax/rate/total from the two-pass (matching the header + SyncSaleItem),
          // NOT the stale gross item.taxAmount, so SUM(line.tax) reconciles with
          // the invoice header. Shared with the standalone path via
          // buildSalesLineCompanion; the client cache path additionally stamps
          // the local WAC because it writes through insertSalesInvoiceWithoutStock
          // (no DAO WAC auto-stamp).
          itemCompanions.add(buildSalesLineCompanion(
            item: item,
            netBeforeTax: perLineBeforeTax[i],
            netTax: perLineTax[i],
            netRate: perLineRate[i],
            costPrice: localWac > 0
                ? localWac
                : request.provisionalCosts[item.productId] ?? localWac,
          ));
        }

        // L3 (2026-04-28): Resolve branchId for direct stamping on the invoice.
        // Prefer the request's branchId (if explicitly set), otherwise derive
        // from the warehouse — so invoices saved offline still carry the
        // correct branch even when the request didn't specify one.
        //
        // Cluster 034 follow-up — also detect cross-branch mismatch (cashier's
        // branch differs from warehouse's branch). Server rejects this combo
        // with `Cross-branch operation denied`, so log it loudly here. The
        // local save still proceeds with the warehouse's branch (the only
        // one that satisfies local FK + matches what the server expects),
        // preventing data loss when the cashier's user_branch_access points
        // at a different branch than the POS terminal's warehouse.
        int? resolvedBranchId = request.branchId;
        int? warehouseBranchId;
        try {
          final wh = await _db.transaction(() => _db.getWarehouseById(request.warehouseId));
          warehouseBranchId = wh?.branchId;
        } catch (error, stack) {
           unawaited(DiagnosticLogger.logError(
             'SALE-SYNC',
             'warehouse branch lookup failed',
             error,
             stack,
           ));
         }
        if (resolvedBranchId == null) {
          resolvedBranchId = warehouseBranchId;
        } else if (warehouseBranchId != null &&
            warehouseBranchId != resolvedBranchId) {
          // Mismatch — log loudly. Prefer the warehouse's branch for the
          // saved row so it matches the server's authz check on retry.
          unawaited(DiagnosticLogger.log('SALE-LOCAL',
              '⚠ branch mismatch — request says branchId=$resolvedBranchId '
              'but warehouse ${request.warehouseId} belongs to branch '
              '$warehouseBranchId. Using warehouse branch to match server.'));
          resolvedBranchId = warehouseBranchId;
        }

        unawaited(DiagnosticLogger.log('SALE-LOCAL',
            'inserting invoice=$invoiceNumber items=${itemCompanions.length} '
            'resolvedBranchId=$resolvedBranchId total=$finalTotal '
            'status=$status'));

        final localInvoiceId = await _db.insertSalesInvoiceWithoutStock(
          invoice: SalesInvoicesCompanion(
            globalId: Value(saleGlobalId),
            invoiceNumber: Value(invoiceNumber),
            customerId: Value(request.customerId),
            warehouseId: Value(request.warehouseId),
            branchId: Value(resolvedBranchId),
            userId: Value(request.userId),
            subtotal: Value(subtotal),
            discount: Value(finalDiscount),
            tax: Value(totalTax),
            total: Value(finalTotal),
            paid: Value(effectivePaid),
            roundingAdjustment: Value(roundingAdjustment),
            status: Value(status),
            paymentMethod: Value(effectivePaymentMethod),
            notes: Value(request.notes),
            adhocCustomerName: Value(request.adhocCustomerName),
            adhocCustomerPhone: Value(request.adhocCustomerPhone),
            adhocCustomerNote: Value(request.adhocCustomerNote),
            invoiceDate: Value(DateTime.now()),
            deliveryFee: Value(request.deliveryFee),
            costCenterId: Value(request.costCenterId),
  // ignore: dead_code
            saleType: Value(request.saleType ?? 'default'),
            originClientId: Value(_deviceName()),
          ),
          items: itemCompanions,
        );
        if (request.revenueAccountId != null) {
          await _db.setSalesInvoiceRevenueAccountId(
              localInvoiceId, request.revenueAccountId);
        }
        await _db.stampDocumentRep(
            'sales_invoices', localInvoiceId, request.customerId);
        return localInvoiceId;
        }); // 066: end client-mode atomic txn
      } else {
        // Spec 151 (E-01): thread the net-base per-line VAT (already net of the
        // line + invoice discount and gated by taxEnabled by the two-pass above)
        // into the standalone line build so SUM(line.tax)==header.tax and
        // taxEnabled=false ⇒ line tax 0. Previously this path passed raw
        // request.items, persisting the gross, pre-discount, ungated
        // CartItemEntity.taxAmount — which every sales RETURN then reversed as
        // phantom output-VAT the sale never posted (orphan negative VAT in GL).
        final netLines = [
          for (var i = 0; i < request.items.length; i++)
            (
              beforeTax: perLineBeforeTax[i],
              tax: perLineTax[i],
              rate: perLineRate[i],
            ),
        ];
        invoiceId = await createSalesInvoice(
          customerId: request.customerId,
          warehouseId: request.warehouseId,
          userId: request.userId,
          subtotal: subtotal,
          discount: finalDiscount,
          tax: totalTax,
          total: finalTotal,
          paid: effectivePaid,
          roundingAdjustment: roundingAdjustment,
          paymentMethod: effectivePaymentMethod,
          items: request.items,
          netLines: netLines,
          cashAmount: effectiveCash,
          bankAmount: effectiveBank,
          clickAmount: effectiveClick,
          cashSafeId: request.cashSafeId,
          bankSafeId: request.bankSafeId,
          clickSafeId: request.clickSafeId,
          deliveryFee: request.deliveryFee,
          deliveryCompanyId: request.deliveryCompanyId,
          courierId: request.courierId,
          deliveryStatus: request.deliveryStatus,
          notes: request.notes,
          saleType: request.saleType,
          costCenterId: request.costCenterId,
          platformOrderNumber: request.platformOrderNumber,
          adhocCustomerName: request.adhocCustomerName,
          adhocCustomerPhone: request.adhocCustomerPhone,
          adhocCustomerNote: request.adhocCustomerNote,
          revenueAccountId: request.revenueAccountId,
          globalId: request.globalId,
          invoiceDate: request.invoiceDate,
          repStamp: request.repEmployeeId == null && request.routeId == null
              ? null
              : RepStamp(
                  repEmployeeId: request.repEmployeeId,
                  routeId: request.routeId),
          cashOutsideDrawer: request.cashOutsideDrawer,
          provisionalCosts: request.provisionalCosts,
          loyaltyRedeemValue: request.loyaltyRedeemValue,
          source: request.source,
        );
      }

      unawaited(DiagnosticLogger.log('SALE-LOCAL',
          '✓ insert returned invoiceId=$invoiceId — reading back'));
      // Spec 136 ISS-12 — time the readback (pins the ~7s post-insert gap).
      final rbSw = Stopwatch()..start();
      final invoice = await (_db.select(_db.salesInvoices)
            ..where((s) => s.id.equals(invoiceId)))
          .getSingleOrNull();
      rbSw.stop();
      if (invoice == null) {
        unawaited(DiagnosticLogger.log('SALE-LOCAL',
            '❌ readback returned null for invoiceId=$invoiceId'));
        return SaleResult.failure('لم يتم العثور على الفاتورة بعد الحفظ');
      }
      unawaited(DiagnosticLogger.log('SALE-LOCAL',
          '✓ local persistence complete invoiceNumber=${invoice.invoiceNumber} '
          'readbackMs=${rbSw.elapsedMilliseconds}'));

      // Fire-and-forget: don't block the sale on activity logging
      _db.logActivity(
        userId: request.userId,
        userName: 'System',
        action: 'create',
        entityType: 'invoice',
        entityId: invoiceId,
        description: 'إنشاء فاتورة مبيعات ${invoice.invoiceNumber}',
        amount: finalTotal,
      );

      return SaleResult.success(
        invoiceId: invoiceId,
        invoiceNumber: invoice.invoiceNumber,
        totals: null,
      );
    } on CostRequiredException catch (e) {
      // صنفٌ بلا تكلفةٍ معروفة: فشلٌ مُهيكَل تسأل عنه الواجهةُ وتعيد المحاولة.
      return SaleResult.failure(e.toString(),
          costRequiredProductId: e.productId,
          costRequiredProductName: e.productName);
    } on MirrorCacheDivergenceException catch (e) {
      // Spec 131 (FR-006) — pre-flight raised divergence. Surface the
      // Fatal screen immediately (no 3-retry policy applies on this path)
      // and propagate a friendly error so callers can stop their UI flow.
      unawaited(MirrorDivergenceHandler.surface(
        exception: e,
        origin: 'pre-flight',
      ));
      return SaleResult.failure(
        'تعارض فى بيانات المرآة — تم فتح شاشة استعادة المزامنة. '
        'سيتم إعادة المحاولة بعد إعادة المزامنة مع السيرفر.',
      );
    } catch (e, st) {
      // Spec 131 (FR-006) — server-side "Strict Mapping Violation". The
      // existing 3-retry policy on submitSale fires this catch; we
      // short-circuit it by detecting the marker phrase in the error text
      // and routing through the same Fatal-screen path as the pre-flight.
      // Note: detection by phrase is fragile but the server emits this
      // exact text from ApiSalesHandler._resolveWarehouseId — pinned by
      // the diagnostic-breadcrumb test (US4).
      if (e.toString().contains('Strict Mapping Violation')) {
        final synthetic = MirrorCacheDivergenceException(
          kind: MirrorMasterDataKind.warehouse,
          requestedId: -1, // server didn't echo the id back
          cachedIds: const [],
          serverResponse: e.toString(),
        );
        unawaited(DiagnosticLogger.log(
          'MIRROR-CACHE-DIVERGENCE',
          'kind=warehouse_missing '
              'requested=-1 cached=[] '
              'server_response=${e.toString()} '
              'origin=server-500',
        ));
        unawaited(MirrorDivergenceHandler.surface(
          exception: synthetic,
          origin: 'server-500',
        ));
        return SaleResult.failure(
          'رفض السيرفر البيع بسبب تعارض فى البيانات — '
          'تم فتح شاشة استعادة المزامنة.',
        );
      }
      debugPrint('CRITICAL ERROR in completeSalesTransaction: $e');
      debugPrint('StackTrace: $st');
      // Cluster 034 follow-up — surface the actual error in
      // diagnostic.log too. Without this the operator only sees the
      // toast "فشل في حفظ الفاتورة محلياً" and we have no way to know
      // whether it was a FK constraint, an id-collision, or a DB lock.
      final stStr = st.toString();
      final shortSt = stStr.length > 1200
          ? '${stStr.substring(0, 1200)}…[truncated]'
          : stStr;
      unawaited(DiagnosticLogger.log('SALE-LOCAL',
          '❌ local persistence THREW: $e\nstack=$shortSt'));
      return SaleResult.failure('فشل في حفظ الفاتورة محلياً: $e');
    }
  }

  String _deviceName() {
    try {
      return Platform.localHostname;
    } catch (_) {
      return 'unknown';
    }
  }

  // ═════════════════════════════════════════════════════════════════════════
  // Spec 131 — Mirror Cache Integrity pre-flight (FR-005)
  // ═════════════════════════════════════════════════════════════════════════

  /// On mirror/client mode, verify every direct sale-header master-data
  /// foreign key exists in the local cache BEFORE any DB write. First-miss
  /// wins — throws [MirrorCacheDivergenceException] identifying which table
  /// the missing id belonged to. The orchestrator's catch wraps the
  /// exception into the Spec 130 Fatal-screen contract
  /// (kind=mirrorCacheDivergence).
  ///
  /// Server and standalone modes bypass: they're authoritative against
  /// their own DB and can't be in cache-divergence by definition.
  ///
  /// Performance: 5 indexed PK lookups against in-process SQLite, ~5 ms
  /// total on a populated install. Negligible compared to the 50–200 ms
  /// sale-write transaction this guards.
  Future<void> _preflightSaleParity(SaleRequest req) async {
    if (!SyncInterceptor.isClientMode) return;

    // Emit one breadcrumb per sale-attempt, regardless of pass/fail, so a
    // field-debug log line for every sale is easy to grep.
    final invoiceTag = req.invoiceNumber ?? 'pending';

    // Build the list of (field, id) checks to run. Skip optional fields
    // when their id is null or when an adhoc customer is in play.
    final checks = <(MirrorMasterDataKind, String, int)>[
      (MirrorMasterDataKind.warehouse, 'warehouses', req.warehouseId),
      if (req.branchId != null)
        (MirrorMasterDataKind.branch, 'branches', req.branchId!),
      if (req.customerId != null &&
          (req.adhocCustomerName == null || req.adhocCustomerName!.isEmpty))
        (MirrorMasterDataKind.customer, 'parties', req.customerId!),
      if (req.costCenterId != null)
        (MirrorMasterDataKind.costCenter, 'cost_centers', req.costCenterId!),
      // Safe checks: per-payment-method ids may each carry a value.
      if (req.cashSafeId != null)
        (MirrorMasterDataKind.safe, 'safes', req.cashSafeId!),
      if (req.bankSafeId != null)
        (MirrorMasterDataKind.safe, 'safes', req.bankSafeId!),
      if (req.clickSafeId != null)
        (MirrorMasterDataKind.safe, 'safes', req.clickSafeId!),
    ];

    for (final check in checks) {
      final (kind, table, id) = check;
      final exists = await _existsInMasterTable(table, id);
      if (!exists) {
        // FR-007 breadcrumbs — one MASTERDATA-CHECK (failed) + one
        // CACHE-DIVERGENCE before throwing.
        unawaited(DiagnosticLogger.log(
          'MIRROR-MASTERDATA-CHECK',
          'sale=$invoiceTag '
              'warehouse=${req.warehouseId} '
              'branch=${req.branchId ?? '-'} '
              'customer=${req.customerId ?? '-'} '
              'cost_center=${req.costCenterId ?? '-'} '
              'cash_safe=${req.cashSafeId ?? '-'} '
              'bank_safe=${req.bankSafeId ?? '-'} '
              'click_safe=${req.clickSafeId ?? '-'} '
              'all_resolved=false',
        ));
        final cached = await _sampleMasterTableIds(table);
        unawaited(DiagnosticLogger.log(
          'MIRROR-CACHE-DIVERGENCE',
          'kind=${kind.breadcrumbName}_missing '
              'requested=$id '
              'cached=$cached '
              'server_response=- '
              'origin=pre-flight',
        ));
        throw MirrorCacheDivergenceException(
          kind: kind,
          requestedId: id,
          cachedIds: cached,
        );
      }
    }

    unawaited(DiagnosticLogger.log(
      'MIRROR-MASTERDATA-CHECK',
      'sale=$invoiceTag '
          'warehouse=${req.warehouseId} '
          'branch=${req.branchId ?? '-'} '
          'customer=${req.customerId ?? '-'} '
          'cost_center=${req.costCenterId ?? '-'} '
          'cash_safe=${req.cashSafeId ?? '-'} '
          'bank_safe=${req.bankSafeId ?? '-'} '
          'click_safe=${req.clickSafeId ?? '-'} '
          'all_resolved=true',
    ));
  }

  Future<bool> _existsInMasterTable(String table, int id) async {
    final row = await _db
        .customSelect(
          'SELECT 1 AS p FROM $table WHERE id = ? LIMIT 1',
          variables: [Variable.withInt(id)],
        )
        .getSingleOrNull();
    return row != null;
  }

  Future<List<int>> _sampleMasterTableIds(String table) async {
    final rows = await _db
        .customSelect('SELECT id FROM $table ORDER BY id LIMIT 20')
        .get();
    return rows.map((r) => r.read<int>('id')).toList();
  }
}
