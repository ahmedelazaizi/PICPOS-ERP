import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/business_profile_provider.dart';
import '../../core/config/industry_tables_policy.dart';
import '../../domain/models/default_tax_rate.dart';
import '../../domain/models/table_order_totals.dart';
import '../../core/config/app_config.dart';
import '../../domain/models/pos_button_visibility.dart';
import '../../services/pos_terminal_registration_service.dart';
import '../../services/stock_shortage_policy_service.dart';
import 'providers.dart';

// ═══════════════════════════════════════════════════════════════════════════
// REPOSITORY PROVIDER
// ═══════════════════════════════════════════════════════════════════════════

// settingsRepositoryProvider moved to repository_providers.dart

// ═══════════════════════════════════════════════════════════════════════════
// UI & POS SETTINGS PROVIDERS
// ═══════════════════════════════════════════════════════════════════════════

/// Cluster 024 / Issue 2 — global negative-sales toggle. The orchestrator
/// already reads this for the auto-deplete shortage policy and the inventory
/// DAO ORs it into the per-product flag, but the POS UI guards
/// (cart_controller, product_card, pos_main_operations, accounting_validator)
/// were still gating on `product.allowNegativeSale` alone — so even with the
/// global ON, the operator couldn't add an out-of-stock item to the cart.
/// Surface the setting as a provider those guards can watch.
///
/// Reads the same sale policy the orchestrator saves under
/// ([StockShortagePolicyService.resolveForSaleWith]): with the shortage
/// policy set to «allow negative», the till used to raise the stock-balance
/// prompt although the sale was allowed.
final enableNegativeSalesProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('enable_negative_sales');
  if (value == 'true') return true;
  int? branchId;
  try {
    branchId = await ref.watch(activeBranchIdProvider.future);
  } catch (_) {
    branchId = null; // no session yet → terminal/global tiers still apply
  }
  final policy = await StockShortagePolicyService.resolveForSaleWith(
    get: db.getSettingValue,
    terminalId: PosTerminalRegistrationService.instance.getCurrentTerminalId(),
    branchId: branchId,
  );
  return policy == StockShortagePolicy.allowNegative;
});

// ═══════════════════════════════════════════════════════════════════════════
// POS BUTTON VISIBILITY — القيمةُ والافتراضيُّ من السجلّ `kPosButtons`
// ═══════════════════════════════════════════════════════════════════════════

/// افتراضيُّ زرّ التوصيل حين لا قيمةَ مخزَّنة: ميزةُ التوصيل في الملفّ.
/// مزوِّدٌ ليُقرأ من شاشة الإعدادات والمنطقِ نفسِه (مصدرٌ واحد) ولتجاوزه في الاختبار.
final posButtonDeliveryDefaultProvider = Provider<bool>(
  (ref) => AppConfig.features.deliveryEnabled,
);

Future<bool> _readPosButtonVisible(Ref ref, PosButton id) async {
  final spec = posButtonSpec(id);
  if (spec.locked) return true;
  final db = ref.watch(databaseProvider);
  final raw = await db.getSettingValue(spec.settingKey!);
  return isPosButtonVisible(
    spec,
    raw,
    deliveryFeatureEnabled: ref.watch(posButtonDeliveryDefaultProvider),
  );
}

/// ظهورُ أيّ زرٍّ بمعرّفه (للأزرار الجديدة ولشاشة الإعدادات والاختبارات).
final posButtonVisibleProvider = FutureProvider.family<bool, PosButton>(
  _readPosButtonVisible,
);

/// الفواتير السابقة (F11) — زرّ الشاشتين واختصارُه.
final showPreviousInvoicesButtonProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.previousInvoices),
);

/// الفاتورة السابقة / آخر فاتورة (F3) — PicPos.
final showLastInvoiceButtonProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.lastInvoice),
);

/// مرتجع بدون فاتورة — PicPos.
final showNoInvoiceReturnButtonProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.noInvoiceReturn),
);

/// مسح الكل.
final showClearCartButtonProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.clearCart),
);

/// أزرارُ حوار الفواتير السابقة.
final showInvoiceEditButtonProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.invoiceEdit),
);
final showInvoiceReprintButtonProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.invoiceReprint),
);
final showKitchenPrintButtonProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.kitchenPrint),
);

/// كلُّ مزوّدات الظهور بحسب الزرّ — لإبطالها دفعةً واحدةً بعد الحفظ.
final Map<PosButton, FutureProvider<bool>> kPosButtonVisibilityProviders = {
  PosButton.saveOnly: showSaveOnlyInPOSProvider,
  PosButton.tax: showTaxButtonInPOSProvider,
  PosButton.discount: showDiscountButtonInPOSProvider,
  PosButton.drawer: showDrawerButtonInPOSProvider,
  PosButton.expense: showExpenseButtonInPOSProvider,
  PosButton.customer: showAddCustomerInPOSProvider,
  PosButton.adhocCustomer: showAdhocCustomerInPOSProvider,
  PosButton.orderType: showOrderTypeInPOSProvider,
  PosButton.delivery: showDeliveryButtonProvider,
  PosButton.clearCart: showClearCartButtonProvider,
  PosButton.lastInvoice: showLastInvoiceButtonProvider,
  PosButton.previousInvoices: showPreviousInvoicesButtonProvider,
  PosButton.invoiceEdit: showInvoiceEditButtonProvider,
  PosButton.invoiceReprint: showInvoiceReprintButtonProvider,
  PosButton.kitchenPrint: showKitchenPrintButtonProvider,
  PosButton.quickReturn: showReturnButtonInPOSProvider,
  PosButton.noInvoiceReturn: showNoInvoiceReturnButtonProvider,
  PosButton.exchange: showExchangeButtonInPOSProvider,
  PosButton.hold: showHoldButtonInPOSProvider,
  PosButton.offers: showOffersButtonProvider,
  PosButton.keyboard: showKeyboardButtonProvider,
};

/// Show tax button in POS setting provider
final showTaxButtonInPOSProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.tax),
);

/// Show discount button in POS setting provider
final showDiscountButtonInPOSProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.discount),
);

/// Show cash drawer button in POS setting provider
final showDrawerButtonInPOSProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.drawer),
);

/// Show expenses button in POS setting provider
final showExpenseButtonInPOSProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.expense),
);

/// Receipt code type setting provider (barcode, qr_code, none)
final receiptCodeTypeProvider = FutureProvider<String>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('receipt_code_type');
  return value ?? 'barcode';
});

/// Show delivery button in POS setting provider
final showDeliveryButtonProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.delivery),
);

/// Show offers button in POS header toolbar
final showOffersButtonProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.offers),
);

/// Show keyboard button in POS header toolbar
final showKeyboardButtonProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.keyboard),
);

/// Invoice code prefix (e.g., 'INV-', 'POS-', user-defined)
final invoiceCodePrefixProvider = FutureProvider<String>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('invoice_code_prefix');
  return value ?? '';
});

/// Show returns button in POS cart header
final showReturnButtonInPOSProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.quickReturn),
);

/// Show hold/held orders buttons in POS cart header
final showHoldButtonInPOSProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.hold),
);

/// Show exchange button in POS cart header
final showExchangeButtonInPOSProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.exchange),
);

/// Phase 5: Prevent item stacking in POS (each tap = new line)
final preventItemStackingProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_prevent_item_stacking');
  return value == 'true';
});


/// Show barcode input field in POS product grid
final showBarcodeInPOSProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_show_barcode');
  return value != 'false';
});

/// Show Pricing Inquiry Popup Button in POS product grid
final showPricingInquiryInPOSProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_show_pricing_inquiry');
  return value != 'false';
});

/// Show search in POS product grid
final showSearchInPOSProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_show_search');
  return value != 'false';
});

/// Show save-only button (without print) in POS cart
final showSaveOnlyInPOSProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.saveOnly),
);

/// Show subtotal row in POS cart totals
final showSubtotalInPOSProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_show_subtotal');
  return value != 'false';
});

/// Show add customer button in POS cart
final showAddCustomerInPOSProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.customer),
);

/// Show product sort/reorder button in POS product grid
final showProductSortInPOSProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_show_product_sort');
  return value != 'false';
});

/// Show product layout toggle button in POS product grid
final showProductLayoutToggleInPOSProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_show_layout_toggle');
  return value != 'false';
});

/// Show order type selector (داخلي/توصيل) in POS cart (default: true)
final showOrderTypeInPOSProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.orderType),
);

/// Show ad-hoc customer name/phone text fields in POS cart (default: true)
final showAdhocCustomerInPOSProvider = FutureProvider<bool>(
  (ref) => _readPosButtonVisible(ref, PosButton.adhocCustomer),
);

/// POS Session Timeout Enabled
final posSessionTimeoutEnabledProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_session_timeout_enabled');
  return value != 'false'; // default true
});

/// POS Session Timeout Minutes
final posSessionTimeoutMinutesProvider = FutureProvider<int>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_session_timeout_minutes');
  if (value != null) {
    return int.tryParse(value) ?? 5;
  }
  return 5;
});


/// Cart ratio locked by admin (prevents cashiers from resizing)
final posCartRatioLockedProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_cart_ratio_locked');
  return value == 'true';
});

/// #3: Show product images in POS grid (default: true)
final showProductImagesProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_show_product_images');
  return value != 'false';
});

/// Product card name font size (default: 12)
final productNameFontSizeProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_product_name_font_size');
  if (value != null) {
    final parsed = double.tryParse(value);
    if (parsed != null && parsed >= 10 && parsed <= 24) return parsed;
  }
  return 12.0;
});

/// Product card price font size (default: 14)
final productPriceFontSizeProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_product_price_font_size');
  if (value != null) {
    final parsed = double.tryParse(value);
    if (parsed != null && parsed >= 10 && parsed <= 24) return parsed;
  }
  return 14.0;
});

/// Cart ratio value (0.3 to 0.7, default 0.6)
final posCartRatioValueProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_cart_ratio_value');
  if (value != null) {
    final parsed = double.tryParse(value);
    if (parsed != null && parsed >= 0.3 && parsed <= 0.7) return parsed;
  }
  return 0.6;
});

/// Show shift opening dialog on POS entry (default: true)
final posShiftDialogEnabledProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_shift_dialog_enabled');
  return value != 'false'; // default true
});

/// إظهارُ شريحة «إغلاق سريع» في حوار إغلاق الوردية (الافتراضي: يظهر).
///
/// طلبُ المالك 2026-08-14: «الإغلاقُ السريعُ له في الإعدادات إظهارٌ أو
/// إخفاء». وهو الطريقُ الوحيدُ **بلا أيّ مصادقة**، ويُصفّر الفرقَ
/// (`actual = system`) — فإخفاؤه قرارٌ محاسبيّ.
final posQuickCloseEnabledProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_quick_close_enabled');
  return value != 'false'; // default true — لا يتغيّر سلوكُ تنصيبةٍ قائمة
});

/// Show top bar (breadcrumbs / notifications) (default: true)
final showTopBarProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('app_show_top_bar');
  return value != 'false'; // default true
});

/// Stock alert mode: 'min_stock' = show at min stock level, 'zero' = show only at zero (default: zero)
final posStockAlertModeProvider = FutureProvider<String>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_stock_alert_mode');
  return value ?? 'zero';
});

/// النسبةُ الافتراضيّةُ **كسريّاً** حين لا إعدادَ ولا قراءة.
const double kPosDefaultTaxRateFallback = kDefaultTaxFractionFallback;

/// ونظيرتُها **مئويّةً** — لمن يسقط إلى الافتراض في مسارٍ مئويّ.
const double kPosDefaultTaxPercentFallback = 16.0;

/// Default tax rate for POS (default: 0.16)
///
/// ⚠️ **كسريّةٌ لا مئويّة**: `0.16` تعني ١٦٪. وهذا عرفُ التخزين في
/// `pos_default_tax_rate` وفي `TableOrders.taxRate`، بينما `Products.taxRate`
/// و`CartItemEntity.taxRate` و`FinancialUtils.calculateTaxAmount` كلُّها
/// **مئويّة**. فمن يمرّرها إلى مستهلكٍ مئويٍّ فليستعمل
/// [posDefaultTaxPercentProvider] — لا هذه.
final posDefaultTaxRateProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  return readDefaultTaxFraction(db.getSettingValue);
});

/// «الأسعار شاملة الضريبة».
final pricesIncludeTaxProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  return await db.getSettingValue('prices_include_tax') == 'true';
});

/// نفسُ الإعداد **مئويّةً** (‏١٦) لا كسراً (‏٠٫١٦).
///
/// ── لماذا مزوِّدٌ ثانٍ لا ضربٌ عند المنادي ────────────────────────────────
/// العرفان يلتقيان في سطرٍ واحدٍ داخل نماذج الفواتير:
///
///     final rate = p.taxRate > 0 ? p.taxRate : widget.systemTaxRate;
///
/// و`p.taxRate` منسوخةٌ عن `Products.taxRate` **مئويّةً**. فتمريرُ الكسر
/// كان يُنتج عطبَين معاً على صنفٍ بلا نسبةٍ خاصّة: الشريحةُ تعرض
/// «ضريبة 0%» (‏`0.16.toStringAsFixed(0)`)، والسطرُ يُحسَب بـ**٠٫١٦٪ بدل
/// ١٦٪** — بخسٌ في ض.ق.م بمئةِ ضعف. وقع في نموذجَي المبيعات والمشتريات
/// بهوية PicPos معاً.
///
/// والتحويلُ يمرّ بالمحوّل المعتمد ([TableOrderTotals.taxPercentFromRate])
/// كي يبقى في المشروع **مصدرٌ واحدٌ** لهذه الضربة.
final posDefaultTaxPercentProvider = FutureProvider<double>((ref) async {
  final rate = await ref.watch(posDefaultTaxRateProvider.future);
  return TableOrderTotals.taxPercentFromRate(rate);
});

/// Current industry mode provider (retail, supermarket, restaurant, cafe)
class IndustryModeNotifier extends Notifier<IndustryMode> {
  @override
  IndustryMode build() {
    _loadFromDb();
    return IndustryMode.supermarket;
  }

  Future<void> _loadFromDb() async {
    final repo = ref.read(settingsRepositoryProvider);
    final val = await repo.getSetting('industry_mode');
    if (val != null) {
      final mode = IndustryMode.values.firstWhere(
        (e) => e.name == val,
        orElse: () => IndustryMode.supermarket,
      );
      state = mode;
    }
  }

  Future<void> setMode(IndustryMode mode) async {
    state = mode;
    // ── الكتابةُ عبر المستودع **المخزَّن** ──────────────────────────────
    //
    // `SettingsRepositoryCached.save` يكتب القاعدةَ **ويحدّث الكاش** معاً.
    // والكتابةُ عبر `settingsRepositoryProvider` غيرِ المخزَّن كانت تترك
    // الكاشَ بائتاً — و«نوع النشاط» صار يحكم رايةَ الطاولات في PicPos،
    // و`featureFlagsProvider` يقرؤه **متزامناً** من ذلك الكاش. فالمالكُ كان
    // سيختار «مطعم» ولا يرى شاشةَ طاولاتٍ حتى يُعيد التشغيل — وهو بعينه
    // العَرَضُ الذي جاء هذا العملُ ليمنعَه.
    await ref
        .read(settingsRepositoryCachedProvider)
        .save(industryModeSettingKey, mode.name);
    // اختيارُ نوعٍ من الإعدادات يعيد طاولاتِه («بلا طاولات» خيارٌ صريح).
    await ref
        .read(settingsRepositoryCachedProvider)
        .save(tablelessServiceSettingKey, 'false');

    // والمزوّدُ لا يُعاد بناؤه بمجرّد تغيّرِ كاشٍ داخلَ كائنٍ يراقبُه.
    ref.invalidate(featureFlagsProvider);
  }
}

final industryModeProvider =
    NotifierProvider<IndustryModeNotifier, IndustryMode>(() {
      return IndustryModeNotifier();
    });

// ═══════════════════════════════════════════════════════════════════════════
// POS BOTTOM PANEL SETTINGS
// ═══════════════════════════════════════════════════════════════════════════

/// Cart item text/row scale (0.7–1.3, default 1.0)
final posCartItemScaleProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_cart_item_scale');
  final parsed = double.tryParse(value ?? '') ?? 1.0;
  return parsed.clamp(0.7, 1.3);
});

/// Bottom panel compact scale (0.7–1.0, default 1.0)
final posBottomPanelScaleProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_bottom_panel_scale');
  final parsed = double.tryParse(value ?? '') ?? 1.0;
  return parsed.clamp(0.7, 1.0);
});

/// POS button height setting (default 40)
final posButtonHeightProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_button_height');
  final parsed = double.tryParse(value ?? '') ?? 40.0;
  return parsed.clamp(30.0, 50.0);
});

/// POS button font size setting (default 13)
final posButtonFontSizeProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_button_font_size');
  // نفسُ بلاغ 2026-08-15 — والمدى (‏١٠–١٦) يسمح بأكثر، لكنّ ١٥ يقصّ نصوصاً
  // كـ«الفاتورة السابقة» في زرٍّ ضيّق. فـ١٤ هو أكبرُ ما يتّسع بلا قصّ.
  final parsed = double.tryParse(value ?? '') ?? 14.0;
  return parsed.clamp(10.0, 16.0);
});

// ═══════════════════════════════════════════════════════════════════════════
// PRINT LANGUAGE SETTING
// ═══════════════════════════════════════════════════════════════════════════

/// Print language setting: 'ar' (Arabic) or 'en' (English)
final printLanguageProvider = FutureProvider<String>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('print_language');
  return value ?? 'ar';
});

// ═══════════════════════════════════════════════════════════════════════════
// PAYMENT BUTTON SIZE SETTINGS
// ═══════════════════════════════════════════════════════════════════════════

/// Payment button width (default 100)
final paymentButtonWidthProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_payment_button_width');
  final parsed = double.tryParse(value ?? '') ?? 100.0;
  return parsed.clamp(60.0, 200.0);
});


/// Payment button height (default 45)
final paymentButtonHeightProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_payment_button_height');
  final parsed = double.tryParse(value ?? '') ?? 45.0;
  return parsed.clamp(30.0, 80.0);
});

// ═══════════════════════════════════════════════════════════════════════════
// POS SAFE MAPPING SETTINGS
// ═══════════════════════════════════════════════════════════════════════════

/// POS Cash Safe ID mapping.
///
/// Returns the explicitly-configured cash safe ID, or `null` if no setting
/// has been saved yet.  A `null` result tells [_recordSalesReceipt] to use
/// branch-aware safe resolution (warehouse → branch → system-wide default)
/// instead of forcing every transaction to safe #1 (the old hardcoded fallback).
final posCashSafeIdProvider = FutureProvider<int?>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_cash_safe_id');
  return int.tryParse(value ?? ''); // null when no explicit setting exists
});

/// POS Bank/Visa Safe ID mapping
final posBankSafeIdProvider = FutureProvider<int?>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_bank_safe_id');
  return int.tryParse(value ?? '');
});

/// POS Click Safe ID mapping
final posClickSafeIdProvider = FutureProvider<int?>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_click_safe_id');
  return int.tryParse(value ?? '');
});

// ═══════════════════════════════════════════════════════════════════════════
// POS CATEGORY DISPLAY SETTINGS
// ═══════════════════════════════════════════════════════════════════════════

/// Category icon size (30-80, default: 44)
final posCategoryIconSizeProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_category_icon_size');
  final parsed = double.tryParse(value ?? '') ?? 44.0;
  return parsed.clamp(30.0, 80.0);
});

/// Category label font size (8-18, default: 9)
final posCategoryFontSizeProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_category_font_size');
  // بلاغُ المالك 2026-08-15 بعد الاختبار الميدانيّ: أسماءُ التصنيفات صغيرة.
  // و٩ كان أدنى المدى تقريباً (‏٨–١٨) — فالافتراضيُّ نفسُه هو العطب لا
  // المدى. ومن يشاء يضبطه من ديالوج إعدادات العرض وهو يرى شاشةَ التِل.
  final parsed = double.tryParse(value ?? '') ?? 12.0;
  return parsed.clamp(8.0, 18.0);
});

/// Category horizontal spacing (4-24, default: 12)
final posCategorySpacingProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_category_spacing');
  final parsed = double.tryParse(value ?? '') ?? 12.0;
  return parsed.clamp(4.0, 24.0);
});

/// Category vertical run-spacing (4-16, default: 8)
final posCategoryRunSpacingProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_category_run_spacing');
  final parsed = double.tryParse(value ?? '') ?? 8.0;
  return parsed.clamp(4.0, 16.0);
});

/// Category label width (40-80, default: 52)
final posCategoryLabelWidthProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_category_label_width');
  final parsed = double.tryParse(value ?? '') ?? 52.0;
  return parsed.clamp(40.0, 80.0);
});

/// Category icon shape: 'circle' or 'rounded' (default: circle)
final posCategoryShapeProvider = FutureProvider<String>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_category_shape');
  return value ?? 'circle';
});

/// Category area max height (80-300, default: 200)
final posCategoryMaxHeightProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_category_max_height');
  final parsed = double.tryParse(value ?? '') ?? 200.0;
  return parsed.clamp(80.0, 300.0);
});

// ═══════════════════════════════════════════════════════════════════════════
// POS PRODUCT GRID DISPLAY SETTINGS
// ═══════════════════════════════════════════════════════════════════════════

/// Product grid columns per row (2-12, default: 8)
final posGridColumnsProvider = FutureProvider<int>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_grid_columns');
  final parsed = int.tryParse(value ?? '') ?? 8;
  return parsed.clamp(2, 12);
});

/// Product grid spacing between items (2-20, default: 8)
final posGridSpacingProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_grid_spacing');
  final parsed = double.tryParse(value ?? '') ?? 8.0;
  return parsed.clamp(2.0, 20.0);
});

/// Product grid aspect ratio (0.5-1.5, default: 0.75)
final posGridAspectRatioProvider = FutureProvider<double>((ref) async {
  final db = ref.watch(databaseProvider);
  final value = await db.getSettingValue('pos_grid_aspect_ratio');
  final parsed = double.tryParse(value ?? '') ?? 0.75;
  return parsed.clamp(0.5, 1.5);
});
