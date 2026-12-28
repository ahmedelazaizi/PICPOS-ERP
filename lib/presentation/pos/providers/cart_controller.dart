import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/number_utils.dart';
import '../../../domain/entities/cart_item_entity.dart';
import '../../../domain/usecases/sales/sales_usecases.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/entities/product_entity.dart';
import '../../../domain/models/offer_bundle_pricing.dart';
import '../../../domain/models/offer_rules.dart';
import '../../../domain/repositories/offers_repository.dart';
import '../../../domain/repositories/i_products_repository.dart';
import '../../../core/logging/app_logger.dart';
import '../../../services/invoice_generator.dart';
import '../../../domain/usecases/sales/hold_order_usecase.dart';
import '../../../application/services/cart_pricing_service.dart';
import '../widgets/modifier_selection_dialog.dart';
import 'cart_customer_switch.dart';
import 'cart_note_helpers.dart';
import 'cart_return_lines.dart';
import 'checkout_controller.dart';
export 'cart_invoice_discount.dart';
export 'cart_note_helpers.dart';
export 'cart_return_lines.dart';
part 'cart_offer_appliers.dart';
part 'cart_undo.dart';

/// نتيجة [CartController.applyOffer].
///
/// ── ليه مش `void` ──────────────────────────────────────────────────────────
/// كل حالات الرفض كانت بترجع `void` وتكتفي بـ`debugPrint`، والواجهة كانت
/// بتخمّن اللي حصل من فرق عدد الأصناف قبل/بعد — فأي رفض بيطلع بنفس رسالة
/// «العرض مضاف بالفعل» حتى لو السبب مختلف تماماً. الكاشير بيقف قدام شاشة
/// بتقول حاجة غلط، أو ما بتقولش حاجة أصلاً.
enum ApplyOfferOutcome {
  /// اتضاف للسلة فعلاً (الطلب التاني لنفس العرض بيزوّد طقم).
  added,

  /// موقوف.
  inactive,

  /// تاريخ بدايته لسه ما جاش.
  notStarted,

  /// عدّى تاريخ نهايته.
  expired,

  /// برّه ساعاته اليومية.
  outsideHours,

  /// بلغ الحد الأقصى للاستخدام، محسوباً معه اللي في السلة.
  exhausted,

  /// العرض من غير أصناف صالحة للتسعير.
  noItems,

  /// سعر العرض ≥ مجموع أسعار بيع أصنافه — عرض مقلوب، اترفض.
  notADiscount,

  /// لا تُرجَع: الطلبُ المكرَّر يزيد طقماً. باقيةٌ لأن الحوارَ المجمَّد
  /// `pos_offers_dialog.dart` يذكرها.
  alreadyInCart,
}

class CartState {
  final List<CartItemEntity> items;
  final List<CartItemEntity> deletedItems;

  // Sale Session Data
  final double discountPercent;

  /// خصمُ فاتورة بمبلغٍ ثابت: يتقدّم على [discountPercent] ولا يجتمعان.
  final double? invoiceDiscountAmount;

  /// خصمُ نقاط الولاء (قبل الضريبة) المختار لهذه الفاتورة؛ 0 ⇒ لا استبدال.
  /// يمرّ من خصم الفاتورة نفسِه في [totals]، ويُصفَّر بتغيير العميل.
  final double loyaltyRedeemValue;
  final bool taxEnabled;
  final double taxRate;

  /// إعدادُ «الأسعار شاملة الضريبة»: يُعرض ما ستحمله الفاتورةُ لا أكثر منه.
  final bool pricesIncludeTax;
  final int? selectedCustomerId;
  final String? selectedCustomerName;
  final double deliveryFee;
  final int? deliveryCompanyId;
  final int? courierId;
  final String? deliveryStatus;
  final String? orderNote;
  final String paymentMethod;
  final int? bankSafeId; // Selected bank safe for bank payments (multi-branch)
  final String priceLevel;
  final int? linkedQuotationId;

  // Phase 3: Kitchen order type
  final String orderType; // 'internal' (داخلي) or 'delivery' (توصيل)

  // Phase 4: Delivery platform order number
  final String? platformOrderNumber;

  // Phase 4: Ad-hoc customer info (text-only, not saved to DB customer table)
  final String? adhocCustomerName;
  final String? adhocCustomerPhone;
  final String? adhocCustomerNote;

  // Multi-payment split amounts
  final double splitCashAmount;
  final double splitBankAmount;
  final double splitClickAmount;

  /// يسمح بإضافة صنف مخزونه صفر أو أقل **لهذه الفاتورة فقط**.
  ///
  /// ── ليه علم مستقل ────────────────────────────────────────────────────────
  /// تخطي «غير متوفر» كان مربوط بـ `paymentMethod == 'credit'`: الكاشير كان
  /// بيضغط «آجل» قبل السحب فيتخطى الرفض. ده كان **أثر جانبي** لقرار تاني خالص
  /// — «إزاي بتتدفع» و«مسموح أبيع بالسالب» حاجتين مختلفتين، ولمّا شاشة PicPos
  /// شالت أزرار طرق الدفع من اللوحة (طلب ٢) القدرة دي ضاعت معاها.
  ///
  /// العلم ده بيرجّعها باسمها الصريح. وبيتصفّر تلقائياً مع `clearCart` لأنها
  /// بتبني `CartState` جديدة — فهو صلاحية **لفاتورة واحدة**، مش مود بيفضل
  /// مفتوح على التِل.
  ///
  /// شرط `credit` القديم **باقي** في الحارس: كاشير UralCash لسه عنده أزرار
  /// الطرق وده مسار شغّال عنده، ومش من حقنا نشيله.
  final bool allowOversell;

  const CartState({
    this.items = const [],
    this.deletedItems = const [],
    this.discountPercent = 0,
    this.invoiceDiscountAmount,
    this.loyaltyRedeemValue = 0,
    this.taxEnabled = false,
    this.taxRate = 0.16,
    this.pricesIncludeTax = false,
    this.selectedCustomerId,
    this.selectedCustomerName,
    this.deliveryFee = 0,
    this.deliveryCompanyId,
    this.courierId,
    this.deliveryStatus,
    this.orderNote,
    this.paymentMethod = 'cash',
    this.bankSafeId,
    this.priceLevel = 'retail',
    this.linkedQuotationId,
    this.orderType = 'internal',
    this.platformOrderNumber,
    this.adhocCustomerName,
    this.adhocCustomerPhone,
    this.adhocCustomerNote,
    this.splitCashAmount = 0,
    this.splitBankAmount = 0,
    this.splitClickAmount = 0,
    this.allowOversell = false,
  });

  /// Would the POS stock guard refuse adding [product] to this cart?
  ///
  /// Lives on the STATE, not the controller, so it is a pure function of
  /// (product, cart, install setting) and testable without a ProviderContainer.
  /// [CartController.addItem] and the PicPos "may I oversell?" prompt both read
  /// it, which is what keeps the offer and the guard from disagreeing about
  /// what is blocked.
  ///
  /// Pass [globalNegativeSales] from `enableNegativeSalesProvider`.
  bool blocksAdd(
    ProductEntity product, {
    required bool globalNegativeSales,
  }) {
    return product.trackInventory &&
        !product.allowNegativeSale &&
        !globalNegativeSales &&
        product.currentStock <= 0 &&
        // UralCash workflow: pre-selecting «آجل» unlocks the oversell. Kept as
        // it is — that till still has its payment buttons.
        paymentMethod != 'credit' &&
        // PicPos workflow: an explicit, per-invoice permission.
        !allowOversell;
  }

  /// Computed: Financial Totals using domain logic
  InvoiceTotals get totals => CalculateInvoiceTotalsUseCase().execute(
    items: items,
    invoiceDiscountPercent: discountPercent,
    invoiceDiscountAmount: invoiceDiscountAmount,
    loyaltyDiscountAmount: loyaltyRedeemValue,
    taxPercent: taxEnabled ? taxRate * 100 : 0,
    taxEnabled: taxEnabled,
    pricesIncludeTax: pricesIncludeTax,
  );

  double get subtotal => totals.subtotal;

  /// المجموعُ قبل الضريبة كما في رأس الفاتورة: [subtotal] بلا الضريبة التي فيه.
  double get netSubtotal => pricesIncludeTax
      ? NumberUtils.roundCurrency(totals.subtotal - totals.taxAmount)
      : totals.subtotal;
  double get total => totals.total + deliveryFee;
  bool get isNegative => total < 0;

  // Sentinel for distinguishing "not provided" from "set to null"
  static const _unset = Object();

  CartState copyWith({
    List<CartItemEntity>? items,
    List<CartItemEntity>? deletedItems,
    double? discountPercent,
    Object? invoiceDiscountAmount = _unset,
    double? loyaltyRedeemValue,
    bool? taxEnabled,
    double? taxRate,
    bool? pricesIncludeTax,
    Object? selectedCustomerId = _unset,
    Object? selectedCustomerName = _unset,
    double? deliveryFee,
    Object? deliveryCompanyId = _unset,
    Object? courierId = _unset,
    Object? deliveryStatus = _unset,
    Object? orderNote = _unset,
    String? paymentMethod,
    Object? bankSafeId = _unset,
    String? priceLevel,
    Object? linkedQuotationId = _unset,
    String? orderType,
    Object? platformOrderNumber = _unset,
    Object? adhocCustomerName = _unset,
    Object? adhocCustomerPhone = _unset,
    Object? adhocCustomerNote = _unset,
    double? splitCashAmount,
    double? splitBankAmount,
    double? splitClickAmount,
    bool? allowOversell,
  }) {
    return CartState(
      items: items ?? this.items,
      deletedItems: deletedItems ?? this.deletedItems,
      discountPercent: discountPercent ?? this.discountPercent,
      invoiceDiscountAmount: invoiceDiscountAmount == _unset
          ? this.invoiceDiscountAmount
          : invoiceDiscountAmount as double?,
      loyaltyRedeemValue: loyaltyRedeemValue ?? this.loyaltyRedeemValue,
      taxEnabled: taxEnabled ?? this.taxEnabled,
      taxRate: taxRate ?? this.taxRate,
      pricesIncludeTax: pricesIncludeTax ?? this.pricesIncludeTax,
      selectedCustomerId: selectedCustomerId == _unset ? this.selectedCustomerId : selectedCustomerId as int?,
      selectedCustomerName: selectedCustomerName == _unset ? this.selectedCustomerName : selectedCustomerName as String?,
      deliveryFee: deliveryFee ?? this.deliveryFee,
      deliveryCompanyId: deliveryCompanyId == _unset ? this.deliveryCompanyId : deliveryCompanyId as int?,
      courierId: courierId == _unset ? this.courierId : courierId as int?,
      deliveryStatus: deliveryStatus == _unset ? this.deliveryStatus : deliveryStatus as String?,
      orderNote: orderNote == _unset ? this.orderNote : orderNote as String?,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      bankSafeId: bankSafeId == _unset ? this.bankSafeId : bankSafeId as int?,
      priceLevel: priceLevel ?? this.priceLevel,
      linkedQuotationId: linkedQuotationId == _unset ? this.linkedQuotationId : linkedQuotationId as int?,
      orderType: orderType ?? this.orderType,
      platformOrderNumber: platformOrderNumber == _unset ? this.platformOrderNumber : platformOrderNumber as String?,
      adhocCustomerName: adhocCustomerName == _unset ? this.adhocCustomerName : adhocCustomerName as String?,
      adhocCustomerPhone: adhocCustomerPhone == _unset ? this.adhocCustomerPhone : adhocCustomerPhone as String?,
      adhocCustomerNote: adhocCustomerNote == _unset ? this.adhocCustomerNote : adhocCustomerNote as String?,
      splitCashAmount: splitCashAmount ?? this.splitCashAmount,
      splitBankAmount: splitBankAmount ?? this.splitBankAmount,
      splitClickAmount: splitClickAmount ?? this.splitClickAmount,
      allowOversell: allowOversell ?? this.allowOversell,
    );
  }
}

/// Record of the most-recent scale-weight add for a product in the cart.
/// Used to detect when the cashier registers the SAME weight for the SAME
/// product within a short window (likely forgot to change weight on scale).
class _RecentWeight {
  final double weightKg;
  final DateTime at;
  _RecentWeight(this.weightKg, this.at);
}

class CartController extends Notifier<CartState> with _CartUndo {
  final _addToCartUseCase = AddToCartUseCase();
  bool _isApplyingOffers = false; // Guard against recursive offer application
  final _removeFromCartUseCase = RemoveFromCartUseCase();
  final _updateQuantityUseCase = UpdateCartQuantityUseCase();
  final _updatePriceUseCase = UpdateCartPriceUseCase();

  /// Tracks the last scale-weight add per product for duplicate-detection.
  /// Cleared on clearCart(). Entries expire after 30 seconds.
  final Map<int, _RecentWeight> _lastWeightByProduct = {};

  /// Duplicate-weight threshold: readings within 1g of the last reading for
  /// the same product count as "same weight" (standard scale readings are
  /// discrete to 5-10g, so 1g tolerance catches exact-match only).
  static const double _weightDuplicateTolerance = 0.001; // 1 gram

  /// Time window: if more than this has elapsed since the last weight add,
  /// the cashier is probably weighing a new item even at the same reading.
  static const Duration _weightDuplicateWindow = Duration(seconds: 30);

  /// Returns true if [product.id] was added with this exact [weightKg] within
  /// the last 30 seconds. ALWAYS updates the tracker (so the next check sees
  /// this newest reading). Used by POS to show a non-blocking "duplicate
  /// weight" warning — the add itself is NOT blocked.
  bool isDuplicateWeightAdd(int productId, double weightKg) {
    final now = DateTime.now();
    final last = _lastWeightByProduct[productId];
    final isDup = last != null &&
        now.difference(last.at) <= _weightDuplicateWindow &&
        (weightKg - last.weightKg).abs() < _weightDuplicateTolerance;
    _lastWeightByProduct[productId] = _RecentWeight(weightKg, now);
    return isDup;
  }

  @override
  CartState build() {
    // Watch for default tax rate and update state when it's available
    // This ensures that even if the cart is already open, change in settings will reflect
    ref.listen(posDefaultTaxRateProvider, (prev, next) {
      if (next is AsyncData<double>) {
        state = state.copyWith(taxRate: next.value);
      }
    });
    ref.listen(pricesIncludeTaxProvider, (prev, next) {
      if (next is AsyncData<bool>) {
        state = state.copyWith(pricesIncludeTax: next.value);
      }
    });

    // Try to get initial value if already loaded
    final initialTax = ref.read(posDefaultTaxRateProvider).value ?? 0.16;

    return CartState(
      taxRate: initialTax,
      pricesIncludeTax: ref.read(pricesIncludeTaxProvider).value ?? false,
    );
  }

  /// Would the stock guard refuse [product]? Delegates to [CartState.blocksAdd]
  /// so callers that only hold the controller don't need to reach for `state`.
  bool isBlockedByStock(
    ProductEntity product, {
    required bool globalNegativeSales,
  }) =>
      state.blocksAdd(product, globalNegativeSales: globalNegativeSales);

  /// يفتح/يقفل السماح بالبيع بالسالب لهذه الفاتورة. اقرا [CartState.allowOversell].
  void setAllowOversell(bool value) {
    if (state.allowOversell == value) return;
    state = state.copyWith(allowOversell: value);
    if (value) {
      _logAction('cart_allow_oversell', 0,
          tr('سمح ببيع أصناف غير متوفرة في هذه الفاتورة'), 0);
    }
  }

  void addItem(
    ProductEntity product, {
    double quantity = 1,
    double? customPrice,
    bool forceNewEntry = false,
    bool mergeWeight = false,
    double? taxRate,
    String? note,
  }) {
    // Stock validation: block adding if out of stock and negative sale disabled
    // Exception: allow for credit payment (آجل) and exchange mode
    // Cluster 024 / Issue 2 — also honour the install-wide
    // `enable_negative_sales` setting. The previous guard only checked the
    // per-product flag, so even with the global toggle ON the operator
    // couldn't add an out-of-stock item from the POS grid.
    final globalNegativeSales =
        ref.read(enableNegativeSalesProvider).value ?? false;
    if (state.blocksAdd(product, globalNegativeSales: globalNegativeSales)) {
      return; // Silently refuse — product card already shows "غير متوفر"
    }

    // الكميات **موجبة دايماً**. الاتجاه بييجي من `saleType` على المستند
    // (`sales_mutations_dao.dart:311`) — مش من إشارة السطر. كان فيه هنا
    // `state.isExchangeMode ? -quantity.abs() : quantity` وده كان بيقلب
    // اتجاه المخزون: سالب × مستند مرتجع = المخزون ينقص بدل ما يزيد.
    final finalQuantity = quantity;

    // Resolve effective price based on the customer's price level
    final effectivePrice = _resolvePrice(product);

    final updatedItems = _addToCartUseCase.execute(
      currentCart: state.items,
      productId: product.id,
      productName: product.name,
      productCode: product.code,
      unitPrice: effectivePrice,
      quantity: finalQuantity,
      customPrice: customPrice ?? effectivePrice,
      taxRate: taxRate ?? product.taxRate,
      taxExempt: product.taxExempt,
      categoryId: product.categoryId,
      isSoldByWeight: product.isSoldByWeight,
      forceNewEntry: forceNewEntry,
      mergeWeight: mergeWeight,
    );
    state = state.copyWith(items: updatedItems);

    // Clear previous checkout errors when user modifies cart
    ref.read(checkoutControllerProvider.notifier).clearError();

    // Activity log - non-blocking
    _logAction(
      'cart_add',
      product.id,
      tr('إضافة للسلة: {p0} × {quantity}', {'p0': product.name, 'quantity': quantity}),
      (customPrice ?? effectivePrice) * quantity,
    );

    // Auto-apply offers after adding item
    _tryAutoApplyOffers();
  }

  /// Resolve the effective sale price based on the current customer's price level.
  /// Falls back to salePrice if the specific price is 0 or unset.
  static double resolveProductPrice(ProductEntity product, String level) =>
      productPriceAtLevel(product, level);

  double _resolvePrice(ProductEntity product) {
    return resolveProductPrice(product, state.priceLevel);
  }

  void updatePrice(int index, double newPrice) {
    if (index < 0 || index >= state.items.length) return;
    final item = state.items[index];
    final oldPrice = item.effectivePrice;
    final wasOffer = isAutoOfferLine(item);

    final updatedItems = _updatePriceUseCase.execute(
      // السعرُ اليدويُّ يفكّ السطرَ من عرضه؛ بقيّةُ الطقم يُعاد حسابُها أدناه.
      currentCart: wasOffer
          ? ([...state.items]..[index] = detachOffer(item))
          : state.items,
      index: index,
      newPrice: newPrice,
    );
    state = state.copyWith(items: updatedItems);

    if (oldPrice != newPrice) {
      _logAction(
        'price_edit',
        item.productId,
        tr('تعديل سعر: {p0}', {'p0': item.productName}),
        newPrice * item.quantity,
      );
    }
    if (wasOffer) _tryAutoApplyOffers();
  }

  /// ⛔ `toggleItemType` اتشالت مع «وضع الاستبدال» — كانت بتخزّن كمية سالبة
  /// للسطر المرتجع، وده كان بيقلب اتجاه المخزون. المرتجع بقى عبر
  /// `convertToQuickReturn` بكميات موجبة.

  /// Debounced auto-apply wrapper — prevents recursive calls.
  /// If called while already running, schedules a re-run after completion.
  bool _pendingAutoApply = false;
  int _autoApplyGeneration = 0; // tracks which snapshot we started with

  Future<void>? _offersRun;

  /// ينتظر الجولةَ الشغّالة وكلَّ إعادةٍ مجدولةٍ بعدها.
  Future<void> _offersSettled() async {
    while (_isApplyingOffers) {
      await _offersRun;
    }
  }

  @override
  void _tryAutoApplyOffers() {
    if (_isApplyingOffers) {
      // كل نداء هنا معناه إن السلة اتغيّرت **جوّه** نافذة الـ await بتاعة الجولة
      // الشغّالة، فلقطتها بقت قديمة. رفع الجيل هو اللي بيخلّي حارس القِدَم
      // (:509 و:545) يضرب فعلاً فترجع الجولة من غير ما تكتب — من غير الرفع ده
      // كانت بتكتب لقطتها القديمة فوق الحالة الحالية وتمسح الكمية اللي اتضافت.
      // الدمج بالـ productId ما بيحميش من ده لأن الصنف نفسه موجود في اللقطة،
      // اللي اتغيّر هو كميته.
      ++_autoApplyGeneration;
      _pendingAutoApply = true; // will re-run after current completes
      return;
    }
    _isApplyingOffers = true;
    _pendingAutoApply = false;
    _offersRun = _autoApplyOffers().whenComplete(() {
      _isApplyingOffers = false;
      if (_pendingAutoApply) {
        _pendingAutoApply = false;
        _tryAutoApplyOffers(); // re-run with latest state
      }
    });
  }

  /// هل السلة اتغيّرت من ساعة ما اللقطة [snapshotRef] اتاخدت؟
  ///
  /// ── ليه مقارنة هوية القايمة، مش تبليغ من كل mutator ────────────────────
  /// رفع الجيل من `_tryAutoApplyOffers` بيغطّي الأربع مسارات اللي بتناديه بس.
  /// لكن **١٤ دالة** في الكلاس ده بتبدّل `state.items` — `clearCart` و
  /// `updatePrice` و`applyOffer` و`retrieveHeldOrder` و`loadFromQuotation`
  /// وغيرهم — ومفيش فيهم واحد بيبلّغ. أخطرهم `clearCart`: الكاشير يمسح السلة
  /// والجولة الشغّالة تكتب اللقطة اللي قبل المسح، فالسلة الممسوحة **ترجع**
  /// بأسعارها الأساسية. وفي `applyOffer` سطور العرض اليدوي بتتبلع في دمج
  /// الـ productId فالعرض يتطبّق وبعدين يختفي.
  ///
  /// أي مسار بيبدّل الأصناف بيحط List **جديدة** في `copyWith`، والمسارات اللي
  /// بتغيّر حاجة تانية بس (ضريبة، عميل، طريقة دفع) بتمرّر نفس القايمة. يعني
  /// مقارنة الهوية بتمسك كل المسارات — الموجودة والجاية — من غير ما أي واحد
  /// فيهم يفتكر يعمل حاجة. حراسة معتمدة على انضباط ١٤ نقطة نداء بتصدّي مع
  /// أول مسار جديد.
  ///
  /// لما تضرب بنجدول إعادة: الجولة بترجع من غير كتابة، والإعادة بتحسب من
  /// حالة طازجة. الإعادة بتاخد لقطتها بنفسها فما بتبطّلش نفسها — مفيش حلقة.
  bool _cartChangedSince(List<CartItemEntity> snapshotRef) {
    if (identical(state.items, snapshotRef)) return false;
    _pendingAutoApply = true;
    return true;
  }

  /// Core offer auto-application logic for the main POS.
  /// Resets old auto-applied items to base price, then re-evaluates all active offers.
  Future<void> _autoApplyOffers() async {
    try {
      // ISS-06: Route through offersRepositoryProvider instead of direct DB access
      final offersRepo = ref.read(offersRepositoryProvider);
      final productRepo = ref.read(productRepositoryProvider);
      final generation = ++_autoApplyGeneration;

      // 1) Take a snapshot of current items for processing.
      // `snapshotRef` هي هوية القايمة نفسها وقت اللقطة — بنقارن بيها قبل أي
      // كتابة عشان نعرف إذا كان حد بدّل السلة أثناء الـ await. اقرا
      // [_cartChangedSince].
      final snapshotRef = state.items;
      // سطرُ مرتجعٍ بلا فاتورة يوقف العروض (مطابقتُها بالصنف تخصم سعرَ المرتجع).
      if (state.hasReturnLines) return;
      final snapshotItems = List<CartItemEntity>.from(snapshotRef);

      // المخصومُ تلقائياً يعود لسعره السابق (بكميته)، والمجانيُّ الذي أضافته
      // الجولةُ السابقة يُحذَف كي لا يصير مدفوعاً؛ اليدويُّ لا يُلمَس.
      final baseItems = stripAutoOffers(snapshotItems);
      final requested = requestedOfferSets(snapshotItems);

      // 2) Fetch active offers with date + time-window filtering. ترتيبٌ ثابتٌ
      // بالمعرّف: النتيجةُ لا تتبع ترتيبَ القراءة ولا ترتيبَ المسح.
      final activeOffers = [...await offersRepo.getActiveOffers()]
        ..sort((a, b) => a.id.compareTo(b.id));
      debugPrint('[AutoApplyOffers] baseItems=${baseItems.length}, activeOffers=${activeOffers.length}');

      // Check if generation is stale (a newer auto-apply was triggered)
      if (generation != _autoApplyGeneration) return;
      if (_cartChangedSince(snapshotRef)) return;

      final hadOfferLines = snapshotItems.any(isAutoOfferLine);
      if (activeOffers.isEmpty && !hadOfferLines) return;

      final List<CartItemEntity> resultItems = List.from(baseItems);
      int usesLeft(Offer offer) =>
          offer.maxUses == null ? 1 << 30 : offer.maxUses! - offer.currentUses;

      // المطلوبُ بالاسم أوّلاً: عرضٌ آخرُ يشترك معه في صنفٍ لا يكسر أطقمَه.
      // وبترتيب المعرّف كي لا تتبع النتيجةُ ترتيبَ الطلب.
      final byId = requested.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      for (final MapEntry(key: id, value: sets) in byId) {
        final db = ref.read(databaseProvider);
        final offer = await db.getOfferById(id);
        if (offer == null || offer.offerType != 'bundle') continue;
        final now = DateTime.now();
        if (offerStatus(offer,
                now: now, withinTimeWindow: isOfferWithinHours(offer, now)) !=
            OfferStatus.live) {
          continue;
        }
        final left = usesLeft(offer);
        await _applyBundleOffer(
          productRepo,
          offer,
          await db.getOfferItems(id),
          resultItems,
          priceLevel: state.priceLevel,
          maxSets: sets < left ? sets : left,
          requested: sets,
        );
      }

      for (final offer in activeOffers) {
        // Time window check
        if (!offersRepo.isOfferWithinTimeWindow(offer)) continue;
        // Usage limit check
        if (usesLeft(offer) <= 0) continue;

        switch (offer.offerType) {
          case 'bundle':
            // أطقمُ العرض نفسِه من المسح تنضمّ إلى المطلوب بالاسم في عددٍ واحد.
            if (requested.containsKey(offer.id)) {
              final released =
                  stripAutoOffers(resultItems, offerId: offer.id);
              resultItems
                ..clear()
                ..addAll(released);
            }
            await _applyBundleOffer(
              productRepo,
              offer,
              await offersRepo.getOfferItems(offer.id),
              resultItems,
              priceLevel: state.priceLevel,
              maxSets: usesLeft(offer),
              requested: requested[offer.id] ?? 0,
            );
          case 'buy_x_get_y':
            await _applyBuyXGetYOffer(offersRepo, productRepo, offer,
                resultItems, maxSets: usesLeft(offer));
          case 'percentage':
            await _applyPercentageOffer(offersRepo, offer, resultItems);
          case 'fixed_discount':
            await _applyFixedDiscountOffer(offersRepo, offer, resultItems);
        }
      }

      // Check if generation is stale
      if (generation != _autoApplyGeneration) return;
      if (_cartChangedSince(snapshotRef)) return;

      // 3) اتشال: خطوة دمج كانت بتحاول تتعايش مع تغيّر السلة أثناء الـ await
      // بإنها تضيف الأصناف اللي مش في اللقطة، بمقارنة `productId` بس. ودي كانت
      // **هي نفسها** مصدر العطل: صنف موجود في اللقطة وكميته زادت كان بيتخطّى،
      // وسطور العرض اليدوي كانت بتتبلع.
      //
      // دلوقتي [_cartChangedSince] فوق بيضمن إن `state.items` نفس القايمة
      // بالهوية — يعني مفيش أي صنف اتضاف أو اتغيّر بعد اللقطة، والدمج بقى
      // ميت بالبرهان. التعايش اتشال ومحلّه إعادة حساب من حالة طازجة، وده
      // صحيح دايماً مش في حالات معيّنة.
      state = state.copyWith(items: resultItems);
    } catch (e, st) {
      debugPrint('[AutoApplyOffers] ERROR: $e');
      debugPrint('[AutoApplyOffers] Stack: $st');
      AppLogger.instance.warning('Auto-apply offers error: $e');
    }
  }

  /// نقطة نداء يدوية للتطبيق التلقائي للعروض.
  ///
  /// بتعدّي على [_tryAutoApplyOffers] مش على `_autoApplyOffers` مباشرة: النداء
  /// المباشر كان بيتخطّى حارس `_isApplyingOffers`، فيقدر يشتغل بالتوازي مع
  /// جولة شغّالة — جولتين بلقطتين مختلفتين بيتسابقوا على الكتابة. الدالة دي
  /// مش مستعملة حالياً في أي مكان، فده فخ منصوب لأول واحد ينادي عليها.
  ///
  /// ⚠️ رجعت `void` بدل `Future<void>` عن قصد: الطلب بيتجدول ومش بيتنفّذ فوراً
  /// (لو في جولة شغّالة بيستنى نهايتها)، فـ`Future` كان هيوعد بانتظار مش
  /// بيحصل. النتيجة بتوصل عبر `state` زي أي تغيير تاني في السلة.
  void autoApplyMatchingOffers() => _tryAutoApplyOffers();

  /// مرتجعٌ بلا فاتورة (بند ٤): سطرُ `returned` بسعر البيع الحاليّ أو [price] يدويّ.
  void addReturnItem(ProductEntity product, {double quantity = 1, double? price}) {
    if (quantity <= 0) return;
    final base = _resolvePrice(product);
    state = cartWithReturnLine(state, product,
        unitPrice: base, quantity: quantity, price: price);
    ref.read(checkoutControllerProvider.notifier).clearError();
    _logAction(
      'cart_add_return',
      product.id,
      tr('إضافة مرتجع بلا فاتورة: {p0} × {quantity}',
          {'p0': product.name, 'quantity': quantity}),
      (price ?? base) * quantity,
    );
  }

  /// يُزيل الشقَّ الذي حُفظ مستنداً (مرتجعاً إن [returned] وإلا بيعاً).
  void removeSettledLines({required bool returned}) =>
      state = cartWithoutSettledLines(state, returned: returned);
  void convertToQuickReturn() {
    if (state.items.isEmpty) return;

    // Keep quantities POSITIVE — saleType='return' handles the reversal
    final updatedItems = state.items.map((item) {
      return item.copyWith(
        itemType: CartItemType.returned,
        quantity: item.quantity.abs(), // positive for return invoices
      );
    }).toList();

    state = state.copyWith(items: updatedItems);
  }

  /// يطلب الكاشيرُ [offer] بالاسم (زرُّ «العروض» أو باركود العرض): تُضاف أصنافُ
  /// طقمٍ واحد، والطلبُ الثاني لنفس العرض يزيد طقماً. التسعيرُ في
  /// [_autoApplyOffers] وحدَها، كالمسح تماماً.
  Future<ApplyOfferOutcome> applyOffer(Offer offer) async {
    // مسحُ باركود العرض لا يتجاوز إيقافَه ولا تاريخَه ولا وقتَه ولا حدَّه.
    final now = DateTime.now();
    final refusal = switch (offerStatus(offer,
        now: now, withinTimeWindow: isOfferWithinHours(offer, now))) {
      OfferStatus.live => null,
      OfferStatus.inactive => ApplyOfferOutcome.inactive,
      OfferStatus.notStarted => ApplyOfferOutcome.notStarted,
      OfferStatus.expired => ApplyOfferOutcome.expired,
      OfferStatus.exhausted => ApplyOfferOutcome.exhausted,
      OfferStatus.outsideHours => ApplyOfferOutcome.outsideHours,
    };
    if (refusal != null) return refusal;
    // «سعر العرض» سعرُ الباقة وحدَها؛ بقيّةُ الأنواع تُضاف أصنافُها بسعرها
    // والجولةُ التلقائيّة تطبّق قاعدتَها.
    if (offer.offerType != 'bundle') return _addOfferItems(offer);

    await _offersSettled();
    final inCart = offerInCart(state.items, offer).sets;
    if (offer.maxUses != null &&
        offer.currentUses + inCart >= offer.maxUses!) {
      return ApplyOfferOutcome.exhausted;
    }

    OfferRejection? rejection;
    final pricedItems = await ref
        .read(cartPricingServiceProvider)
        .calculateOfferItems(
          ApplyOfferRequest(offer: offer),
          onRejected: (r) => rejection = r,
        );
    final itemCount =
        (await ref.read(databaseProvider).getOfferItems(offer.id)).length;
    if (pricedItems.isEmpty || pricedItems.length < itemCount) {
      debugPrint('[applyOffer] offer "${offer.name}" refused — '
          'reason=${rejection?.reason}');
      // الفرق بين «مقلوب» و«فاضي» لازم يوصل للواجهة: الأول غلطة في بيانات
      // العرض محتاجة تصليح، والتاني عرض ناقص.
      return rejection?.reason == OfferRejectionReason.notADiscount
          ? ApplyOfferOutcome.notADiscount
          : ApplyOfferOutcome.noItems;
    }

    // B3: offer items arrive as plain mapped rows without the raw
    // `tax_exempt` flag — re-read it through the repository.
    final exemptIds = (await ref
            .read(productRepositoryProvider)
            .getProductsByIds(
                pricedItems.map((p) => p.product.id).toList()))
        .where((p) => p.taxExempt)
        .map((p) => p.id)
        .toSet();

    final requested = (requestedOfferSets(state.items)[offer.id] ?? 0) + 1;
    final newItems = <CartItemEntity>[];
    for (final pricedItem in pricedItems) {
      final product = pricedItem.product;
      final base = _resolvePrice(product);
      newItems.add(CartItemEntity(
        productId: product.id,
        categoryId: product.categoryId,
        productName: product.name,
        productCode: product.code,
        barcode: product.barcode,
        unitPrice: base,
        quantity: pricedItem.quantity,
        customPrice: pricedItem.customPrice,
        taxRate: exemptIds.contains(product.id) ? 0 : product.taxRate,
        taxExempt: exemptIds.contains(product.id),
        isSoldByWeight: product.isSoldByWeight,
        note: tr('عرض: {p0}{p1}', {'p0': offer.name, 'p1': ''}),
        offerId: offer.id,
        offerBasePrice: base,
        offerRequested: requested,
      ));
    }

    // Add all items at once, then let the one engine price the whole cart.
    state = state.copyWith(items: [...state.items, ...newItems]);
    ref.read(checkoutControllerProvider.notifier).clearError();
    _tryAutoApplyOffers();
    await _offersSettled();
    return ApplyOfferOutcome.added;
  }

  /// أصنافُ عرضٍ من غير نوع الباقة بالكمية التي تستوفي شرطَه.
  Future<ApplyOfferOutcome> _addOfferItems(Offer offer) async {
    final offerItems =
        await ref.read(offersRepositoryProvider).getOfferItems(offer.id);
    final productRepo = ref.read(productRepositoryProvider);
    var added = false;
    for (final oi in offerItems) {
      final product = await productRepo.getProductById(oi.productId);
      if (product == null) continue;
      final required = offer.offerType == 'buy_x_get_y'
          ? (offer.buyQuantity ?? 0)
          : (offer.minQuantity ?? 0);
      final before = state.items;
      addItem(product,
          quantity: oi.quantity < required ? required.toDouble() : oi.quantity);
      added = added || !identical(before, state.items);
    }
    await _offersSettled();
    return added ? ApplyOfferOutcome.added : ApplyOfferOutcome.noItems;
  }

  void removeFromCart(int index) {
    if (index < 0 || index >= state.items.length) return;
    final item = state.items[index];
    final updatedItems = _removeFromCartUseCase.execute(
      currentCart: state.items,
      index: index,
    );
    final updatedDeleted = [...state.deletedItems, item];
    _removedFrom[item] = index;
    state = state.copyWith(items: updatedItems, deletedItems: updatedDeleted);

    _logAction(
      'cart_remove',
      item.productId,
      tr('إزالة من السلة: {p0} × {p1}', {'p0': item.productName, 'p1': item.quantity}),
      item.total,
    );

    // Re-evaluate offers after removing item
    _tryAutoApplyOffers();
  }

  void updateQuantity(int index, double quantity) {
    if (index < 0 || index >= state.items.length) return;
    final item = state.items[index];
    final updatedItems = _updateQuantityUseCase.execute(
      currentCart: state.items,
      index: index,
      newQuantity: quantity,
    );
    state = state.copyWith(items: updatedItems);

    // Re-evaluate offers after quantity change
    _tryAutoApplyOffers();

    _logAction(
      'pos_item_qty_change',
      item.productId,
      tr('تغيير كمية: {p0} إلى {quantity}', {'p0': item.productName, 'quantity': quantity}),
      item.effectivePrice * quantity,
    );
  }

  void setDiscount(double percent) {
    final changed = percent != state.discountPercent ||
        state.invoiceDiscountAmount != null;
    state = state.copyWith(discountPercent: percent, invoiceDiscountAmount: null);
    if (changed) _logInvoiceDiscount();
  }

  /// مبلغٌ ثابت (`<= 0` ⇒ إزالة).
  void setInvoiceDiscountAmount(double amount) {
    final next = amount > 0 ? amount : null;
    final changed =
        next != state.invoiceDiscountAmount || state.discountPercent != 0;
    state = state.copyWith(discountPercent: 0, invoiceDiscountAmount: next);
    if (changed) _logInvoiceDiscount();
  }

  /// خصمُ الفاتورة يُسجَّل في سجلّ العمليات كخصم السطر.
  void _logInvoiceDiscount() {
    final amount = state.invoiceDiscountAmount;
    _logAction(
      'pos_discount',
      0,
      amount != null
          ? tr('خصم على الفاتورة: مبلغ {p0}', {'p0': amount})
          : tr('خصم على الفاتورة: {p0}%', {'p0': state.discountPercent}),
      state.totals.invoiceDiscount,
    );
  }

  /// Set discount percentage for a specific cart item
  void setItemDiscount(int index, double percent) {
    if (index < 0 || index >= state.items.length) return;
    final item = state.items[index];
    final updatedItems = List<CartItemEntity>.from(state.items);
    updatedItems[index] = item.copyWith(discountPercent: percent.clamp(0, 100));
    state = state.copyWith(items: updatedItems);

    _logAction(
      'item_discount',
      item.productId,
      tr('خصم على صنف: {p0} — {p1}%', {'p0': item.productName, 'p1': percent.toStringAsFixed(0)}),
      item.subtotal * (percent / 100),
    );
  }

  void toggleTax(bool enabled) {
    state = state.copyWith(taxEnabled: enabled);
  }

  void setTaxRate(double rate) {
    state = state.copyWith(taxRate: rate);
  }

  /// ضريبةُ البيع السريع كما تركها الكاشير، ما دامت السلّةُ لطاولة.
  ({bool enabled, double rate})? _tillTax;

  /// السلّةُ على ضريبة طلب طاولة. والسلّةُ واحدةٌ للشاشتين، فتعود ضريبةُ البيع
  /// السريع كما كانت عند [clearCart].
  void useOrderTax({required bool enabled, required double rate}) {
    _tillTax ??= (enabled: state.taxEnabled, rate: state.taxRate);
    state = state.copyWith(taxEnabled: enabled, taxRate: rate);
  }

  /// يقرأ «الأسعار شاملة الضريبة» من القاعدة إلى السلّة ويعيده. يُنادى قبل كلّ
  /// تحصيل: الإعدادُ يصل الجهازَ الفرعيَّ بالمزامنة ولا يُعلَم به المزوّد.
  Future<bool> refreshPricesIncludeTax() async {
    final value = await ref
            .read(databaseProvider)
            .getSettingValue('prices_include_tax') ==
        'true';
    if (state.pricesIncludeTax != value) {
      state = state.copyWith(pricesIncludeTax: value);
    }
    return value;
  }

  void setCustomer(int? id, String? name) =>
      state = cartWithCustomer(state, id, name);

  /// يضبط خصم نقاط الولاء (قيمةً بالعملة) لهذه الفاتورة؛ 0 يلغيه.
  void setLoyaltyRedeemValue(double value) =>
      state = state.copyWith(loyaltyRedeemValue: value < 0 ? 0 : value);

  void setOrderNote(String? note) {
    state = state.copyWith(orderNote: note);
  }

  void setDelivery(
    double fee, {
    int? companyId,
    int? courierId,
    String? status,
  }) {
    state = state.copyWith(
      deliveryFee: fee,
      deliveryCompanyId: companyId,
      courierId: courierId,
      deliveryStatus: status,
    );
  }

  void setPaymentMethod(String method) {
    state = state.copyWith(
      paymentMethod: method,
      // Reset split amounts when changing payment method
      splitCashAmount: 0,
      splitBankAmount: 0,
      splitClickAmount: 0,
    );
  }

  void setBankSafe(int? safeId) {
    state = state.copyWith(bankSafeId: safeId);
  }

  void setPriceLevel(String level) {
    if (state.priceLevel == level) return;
    state = state.copyWith(priceLevel: level);
    // Automatically recalculate prices for all items in cart
    recalculateAllPrices();
  }

  /// Recalculates prices for all items in the cart based on current price level.
  /// Only updates items that haven't been manually edited or are part of an offer.
  Future<void> recalculateAllPrices() async {
    if (state.items.isEmpty) return;

    final productRepo = ref.read(productRepositoryProvider);
    final updatedItems = List<CartItemEntity>.from(state.items);
    bool changed = false;

    for (int i = 0; i < updatedItems.length; i++) {
      final item = updatedItems[i];
      
      if (isManualOfferLine(item) || item.offerGift) continue;
      
      // Fetch fresh product info to get prices for all levels
      final product = await productRepo.getProductById(item.productId);
      if (product == null) continue;

      final newPrice = resolveProductPrice(product, state.priceLevel);
      if (isAutoOfferLine(item)) {
        // سعرُ الأساس وحدَه يتبع المستوى؛ الجولةُ أدناه تعيد تسعيرَ العرض عليه.
        if (item.quantityInBase != 1) continue;
        updatedItems[i] =
            item.copyWith(unitPrice: newPrice, offerBasePrice: newPrice);
        changed = true;
        continue;
      }
      if (item.unitPrice != newPrice || item.customPrice != newPrice) {
        updatedItems[i] = item.copyWith(
          unitPrice: newPrice,
          customPrice: newPrice, // Reset custom price to level default
        );
        changed = true;
      }
    }

    if (changed) {
      state = state.copyWith(items: updatedItems);
      // Also re-apply offers as price changes might affect bundle calculations
      _tryAutoApplyOffers();
    }
  }

  // Phase 3: Set order type (internal/delivery) for kitchen printing
  void setOrderType(String type) {
    state = state.copyWith(orderType: type);
  }

  // Phase 4: Set platform order number
  void setPlatformOrderNumber(String? orderNumber) {
    state = state.copyWith(platformOrderNumber: orderNumber);
  }

  // Phase 4: Set ad-hoc customer info (text only, not saved to DB)
  void setAdhocCustomer({String? name, String? phone, String? note}) {
    state = state.copyWith(
      adhocCustomerName: name,
      adhocCustomerPhone: phone,
      adhocCustomerNote: note,
    );
  }

  // Multi-payment: set split amounts
  void setSplitCashAmount(double amount) {
    state = state.copyWith(splitCashAmount: amount);
  }

  void setSplitBankAmount(double amount) {
    state = state.copyWith(splitBankAmount: amount);
  }

  void setSplitClickAmount(double amount) {
    state = state.copyWith(splitClickAmount: amount);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ITEM-LEVEL MODIFIERS & NOTES (POS-1/POS-2)
  // ═══════════════════════════════════════════════════════════════════════════

  /// Update modifiers (addons/options) for a specific cart item
  void updateItemModifiers(int index, List<SelectedModifier> modifiers) {
    if (index < 0 || index >= state.items.length) return;
    final item = state.items[index];

    // Calculate extra price from addons
    final extraPrice = modifiers.fold<double>(0, (sum, m) => sum + m.extraPrice);
    final newCustomPrice = item.unitPrice + extraPrice;

    // شيل آخر معدِّل من صنف بلا ملاحظة يدوية ⇒ النص المركّب المفروض يبقى
    // فاضي. من غير `clearNote` كان بيفضل بالمعدِّلات القديمة رغم إن
    // `modifiers` بقت فاضية، فالمطبوع بيقول غير اللي في السلة.
    final composed = composeCartItemNote(modifiers, item.itemNote);
    final wasOffer = isOfferLine(item);
    final updatedItems = List<CartItemEntity>.from(state.items);
    updatedItems[index] = item.copyWith(
      modifiers: modifiers,
      note: composed,
      clearNote: composed == null,
      customPrice: newCustomPrice,
      clearOffer: true,
    );
    state = state.copyWith(items: updatedItems);
    if (wasOffer) _tryAutoApplyOffers();
  }

  /// Update manual note for a specific cart item
  void updateItemNote(int index, String? note) {
    if (index < 0 || index >= state.items.length) return;
    final item = state.items[index];

    final composed = composeCartItemNote(item.modifiers, note);
    final updatedItems = List<CartItemEntity>.from(state.items);
    var updated = item.copyWith(
      itemNote: note,
      clearItemNote: note == null || note.isEmpty,
      note: composed,
      clearNote: composed == null,
    );
    // ملاحظةُ الكاشير لا تمحو اسمَ العرض: بدونه يُخصَم السطرُ مرّتين.
    if (isOfferLine(item) && isOfferLineNote(item.note)) {
      updated = updated.copyWith(
          note: composeOfferLineNote(item.note!.split(' | ').first, updated));
    }
    updatedItems[index] = updated;
    state = state.copyWith(items: updatedItems);
  }

  /// Update the selected unit for a cart item (UOM switching)
  /// Adjusts price to the unit's sale price and sets quantityInBase
  /// for correct base-unit stock deduction and COGS calculation.
  void updateItemUnit(int index, {
    required int unitId,
    required String unitName,
    required double quantityInBase,
    required double unitSalePrice,
  }) {
    if (index < 0 || index >= state.items.length) return;
    final item = state.items[index];

    final updatedItems = List<CartItemEntity>.from(state.items);
    // الوحدةُ الجديدةُ لها سعرُها: يُفَكّ العرضُ ثمّ يُعاد تقييمُه عليها.
    final base = isOfferLine(item) ? detachOffer(item) : item;
    updatedItems[index] = base.copyWith(
      selectedUnitId: unitId,
      selectedUnitName: unitName,
      quantityInBase: quantityInBase,
      customPrice: unitSalePrice,
    );
    state = state.copyWith(items: updatedItems);
    _tryAutoApplyOffers();

    _logAction(
      'unit_change',
      item.productId,
      tr('تغيير وحدة: {p0} → {unitName} (×{quantityInBase})', {'p0': item.productName, 'unitName': unitName, 'quantityInBase': quantityInBase}),
      unitSalePrice * item.quantity,
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // HELD ORDERS (Suspended Sales)
  // ═══════════════════════════════════════════════════════════════════════════

  Future<String?> holdOrder({String? customerName}) async {
    if (state.items.isEmpty) return null;
    // التعليقُ لا يحفظ نوعَ السطر: مرتجعٌ بلا فاتورة كان سيعود بيعاً عند الاسترجاع.
    if (state.hasReturnLines) return null;

    final holdOrderUseCase = ref.read(holdOrderUseCaseProvider);
    final holdNum = await holdOrderUseCase
        .executeHold(holdRequestFromCart(state, customerName: customerName));

    if (holdNum != null) {
      clearCart();
    }
    return holdNum;
  }

  /// Retrieve held order and restore it to active cart
  Future<void> retrieveHeldOrder(int id) async {
    final holdOrderUseCase = ref.read(holdOrderUseCaseProvider);
    final response = await holdOrderUseCase.executeRetrieve(id);

    if (response != null) {
      // المحذوفُ من فاتورةٍ أخرى لا يُستعاد إلى الطلب المسترجَع.
      state = cartFromHeldOrder(state, response)
          .copyWith(deletedItems: const []);
    }
    // العرضُ قد انتهى أو تغيّر سعرُه أثناء التعليق.
    if (response != null) _tryAutoApplyOffers();
  }

  Future<void> loadFromQuotation(
    QuotationWithDetailsDto quotationDetails,
  ) async {
    final productRepo = ref.read(productRepositoryProvider);
    final List<CartItemEntity> cartItems = [];

    for (final item in quotationDetails.items) {
      final product = await productRepo.getProductById(item.item.productId);
      if (product != null) {
        cartItems.add(
          CartItemEntity(
            productId: product.id,
            productName: product.name,
            productCode: product.code,
            barcode: product.barcode,
            unitPrice: item.item.unitPrice,
            quantity: item.item.quantity,
            customPrice: null,
            isSoldByWeight: product.isSoldByWeight,
            // Spec 135 BUG-B (secondary) — preserve the quotation line's tax.
            // Previously dropped, so converting a taxed quotation to a POS
            // sale silently zeroed the tax. Fall back to the product's own
            // rate when the quotation line had none.
            // B3: an exempt product is 0 % whatever the quotation carried.
            taxRate: product.taxExempt
                ? 0
                : (item.item.taxRate > 0 ? item.item.taxRate : product.taxRate),
            taxAmount: product.taxExempt ? 0 : item.item.taxAmount,
            taxExempt: product.taxExempt,
          ),
        );
      }
    }

    state = state.copyWith(
      items: cartItems,
      deletedItems: const [],
      selectedCustomerId: quotationDetails.quotation.customerId,
      selectedCustomerName: quotationDetails.customerName,
      discountPercent: quotationDetails.quotation.discount,
      invoiceDiscountAmount: null,
      orderNote: quotationDetails.quotation.notes ?? '',
      linkedQuotationId: quotationDetails.quotation.id,
    );
  }

  void clearCart() {
    final total = state.total;
    if (_tillTax case final till?) {
      _tillTax = null;
      state = state.copyWith(taxEnabled: till.enabled, taxRate: till.rate);
    }
    if (state.items.isEmpty) {
      ref.read(checkoutControllerProvider.notifier).clearError();
      return;
    }

    // Clear previous checkout errors when user clears cart
    ref.read(checkoutControllerProvider.notifier).clearError();
    state = CartState(
      taxEnabled: state.taxEnabled,
      taxRate: state.taxRate,
      pricesIncludeTax: state.pricesIncludeTax,
      // Keep layout-neutral settings
    );
    _lastWeightByProduct.clear();  // reset duplicate-weight tracking
    _logAction('cart_clear', 0, tr('مسح السلة بالكامل'), total);
  }

  void _logAction(
    String action,
    int entityId,
    String description,
    double amount,
  ) {
    try {
      final activityLogRepo = ref.read(activityLogRepositoryProvider);
      final auth = ref.read(authProvider);
      activityLogRepo
          .logActivity(
            userId: auth.user?.id,
            userName: auth.user?.displayName ?? 'Admin',
            action: action,
            entityType: action.contains('offer') ? 'offer' : 'product',
            entityId: entityId,
            description: description,
            amount: amount,
          )
          // السجلُّ لا يعطّل البيع، ولا يترك خطأً غيرَ ملتقَط.
          .then<void>((_) {}, onError: (Object _) {});
    } catch (_) {}
  }

  /// Delete held order
  Future<void> deleteHeldOrder(int id) async {
    final holdOrderUseCase = ref.read(holdOrderUseCaseProvider);
    await holdOrderUseCase.executeDelete(id);
  }

  /// Generate Work Orders for categories (Kitchen/Preparation tickets)
  Future<int> generateWorkOrders() async {
    if (state.items.isEmpty) return 0;

    final productRepo = ref.read(productRepositoryProvider);

    // Group cart items by category
    final Map<int?, List<CartItemEntity>> itemsByCategory = {};
    for (final item in state.items) {
      final product = await productRepo.getProductById(item.productId);
      final categoryId = product?.categoryId;

      if (!itemsByCategory.containsKey(categoryId)) {
        itemsByCategory[categoryId] = [];
      }
      itemsByCategory[categoryId]!.add(item);
    }

    // Get category names
    final categoriesAsync = ref.read(visibleCategoriesProvider);
    final categories = categoriesAsync.value ?? [];
    final categoryMap = {for (var c in categories) c.id: c.name};

    final now = DateTime.now();
    final orderNumber =
        'WO${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';

    int printedCount = 0;
    for (final entry in itemsByCategory.entries) {
      final categoryId = entry.key;
      final categoryItems = entry.value;
      final categoryName = categoryId != null
          ? (categoryMap[categoryId] ?? tr('غير مصنف'))
          : tr('غير مصنف');

      final invoiceItems = categoryItems
          .map(
            (item) => InvoiceItem(
              name: item.productName,
              quantity: item.quantity,
              price: item.effectivePrice,
              total: item.total,
              note: item.note,
            ),
          )
          .toList();

      try {
        await InvoiceGenerator.printWorkOrderReceipt(
          orderNumber: '$orderNumber-${printedCount + 1}',
          date: now,
          categoryName: categoryName,
          items: invoiceItems,
          orderType: state.orderType,
          orderNotes: state.orderNote, // <-- ADDED
          customerName: state.adhocCustomerName ?? state.selectedCustomerName, // <-- ADDED
          // ISS-06: Raw DB access retained — printing utilities require the
          // database instance to resolve printer settings and receipt templates.
          db: ref.read(databaseProvider),
        );
        printedCount++;
      } catch (e) {
        AppLogger.instance.warning(
          'Failed to print work order for $categoryName: $e',
        );
      }
    }
    return printedCount;
  }
}

final cartControllerProvider = NotifierProvider<CartController, CartState>(
  CartController.new,
);
