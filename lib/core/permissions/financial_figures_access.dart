import '../navigation/screen_id.dart';
import 'permission_codes.dart';

/// Permission codes that authorize monetary and balance figures per screen.
///
/// Each list contains the screen's view permission and any dedicated
/// figure/column permissions. Keep this registry exhaustive with
/// [screenActionCodes]; action-only grants must not appear here.
const screenFigurePermissionCodes = <ScreenId, List<String>>{
  ScreenId.offers: [PermissionCodes.offersView],
  ScreenId.tables: [PermissionCodes.tablesView],
  ScreenId.products: [PermissionCodes.productsPriceView, PermissionCodes.productsCostView, PermissionCodes.productsStockView],
  ScreenId.categories: [PermissionCodes.categoriesView],
  ScreenId.customers: [PermissionCodes.customersView],
  ScreenId.parties: [PermissionCodes.customersView],
  ScreenId.suppliers: [PermissionCodes.customersView, PermissionCodes.suppliersView],
  ScreenId.salesInvoices: [PermissionCodes.salesView, PermissionCodes.salesAmountsView],
  ScreenId.salesReturns: [PermissionCodes.salesReturnView, PermissionCodes.salesAmountsView],
  ScreenId.purchases: [PermissionCodes.purchasesView],
  ScreenId.purchaseReturns: [PermissionCodes.purchasesReturnView, PermissionCodes.purchasesView],
  ScreenId.inventory: [PermissionCodes.inventoryView, PermissionCodes.productsCostView, PermissionCodes.productsStockView],
  ScreenId.kitchen: [PermissionCodes.kitchenView],
  ScreenId.loyalty: [PermissionCodes.loyaltyView],
  ScreenId.distribution: [PermissionCodes.distributionView],
  ScreenId.manufacturing: [PermissionCodes.manufacturingView],
  ScreenId.fixedAssets: [PermissionCodes.assetsView],
  ScreenId.eInvoice: [PermissionCodes.einvoiceView],
};

/// Screens whose figures need EVERY listed code (AUTHZ-004): the screen's view
/// permission AND a dedicated amounts permission that used to gate the figures
/// on its own before `d2272da0`. `sales_view` alone must not reveal them.
const screenFigureAllOfCodes = <ScreenId, List<String>>{
  ScreenId.salesInvoices: [PermissionCodes.salesView, PermissionCodes.salesAmountsView],
};

/// Whether [permissions] may see monetary figures on [screen].
///
/// System administrators bypass the registry; all other users need either the
/// screen's primary permission or an explicitly registered figure permission
/// (or, for screens in [screenFigureAllOfCodes], all of the listed codes).
bool canSeeScreenFigures(
  Iterable<String> permissions,
  ScreenId screen, {
  bool bypass = false,
}) {
  if (bypass) return true;
  final held = permissions is Set<String> ? permissions : permissions.toSet();
  final allOf = screenFigureAllOfCodes[screen];
  if (allOf != null) return allOf.every(held.contains);
  return screenFigurePermissionCodes[screen]?.any(held.contains) ?? false;
}

/// RPT-006: the products template carries cost AND sale prices and doubles as
/// the import template, so it cannot be exported "masked" without corrupting a
/// re-import. It therefore requires both figure codes (or the admin bypass).
bool canExportProductFigures(Iterable<String> permissions,
        {bool bypass = false}) =>
    bypass ||
    (permissions.contains(PermissionCodes.productsPriceView) &&
        permissions.contains(PermissionCodes.productsCostView));

/// AUTHZ-009: unit cost and inventory valuation need the dedicated cost code;
/// `inventory_view` (which only opens the screen and shows quantities) is not
/// enough. System administrators bypass.
bool canSeeInventoryCost(Iterable<String> permissions, {bool bypass = false}) =>
    bypass || permissions.contains(PermissionCodes.productsCostView);

/// A stable placeholder used by non-widget figure formatters and exports.
const maskedFinancialFigure = '—';
