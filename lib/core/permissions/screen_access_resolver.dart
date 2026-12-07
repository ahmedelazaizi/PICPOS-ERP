// lib/core/permissions/screen_access_resolver.dart
//
// قاعدةُ «فتحِ الشاشة» — موضعٌ واحدٌ تقرؤه القائمةُ الجانبيّة ومزوِّدُ الشاشات
// المسموحة وقائمةُ «الشاشة الافتراضية».
//
// ── القاعدة (قرارُ المالك 2026-10-18، F.2) ─────────────────────────────────
//   canOpenScreen = تجاوزُ مدير النظام  ||  أيُّ كودٍ من مجموعة الشاشة.
//
// مجموعةُ الشاشة = كودُها في `screenPermissionMap` (يبقى حرفيّاً في
// `auth_providers.dart` لأنّ حرّاساً بنيويّةً تقرؤه بـregex) ∪ أكوادُ أفعالها
// في [screenActionCodes] أدناه. فمن أُسندت إليه «تعديل صنف» فقط **يرى**
// شاشةَ الأصناف ليتابع عملَه، لكنّ كلَّ زرٍّ داخلَها يبقى محكوماً بكوده هو.
//
// ── ما لا تفعله هذه القاعدة ─────────────────────────────────────────────────
// لا تمنح قراءةً ولا فعلاً: الأعمدةُ الحسّاسةُ (`products_cost_view`…)،
// ونطاقُ الفرع (`user_branch_access`)، والصلاحيّةُ المشروطةُ (`cond:<code>` ⇒
// موافقةُ مدير)، وسقفُ الخصم لكلّ مستخدم — كلُّها تُفحَص عند الفعل، وهذا
// الملفُّ لا يمسّها.
//
// ── الاستثناءات ─────────────────────────────────────────────────────────────
// [strictPermissionScreens]: الإعداداتُ والمستخدمون والأدوارُ تبقى على كودها
// الوحيد (F.2) — فتحُها بكود فعلٍ فرعيٍّ كان سيكشف أسطحَ إدارةٍ كاملة.
//
// ⚠️ هذا الملفُّ **ملفُّ تعريف** لا موضعُ إنفاذ: كلُّ كودٍ مذكورٌ هنا بالحرف
// ويُعدّ في `permission_enforcement_coverage_test` من ملفات التعريف، فلا
// يُحتسب ذكرُه إنفاذاً لزرٍّ.
import 'package:picpos_erp/core/navigation/screen_id.dart';

import 'permission_codes.dart';

/// شاشاتٌ تبقى على كودها الوحيد (قرارُ المالك F.2).
const strictPermissionScreens = <ScreenId>{
  ScreenId.settings,
  ScreenId.users,
  ScreenId.rolesAndPermissions,
};

/// أكوادُ **الأفعال** الإضافيّة التي تفتح كلَّ شاشة (فوق كودها في
/// `screenPermissionMap`). كلُّ كودٍ لا بدّ أن يكون في `masterList`
/// (يقيسه `screen_access_resolver_test`).
///
/// ⚠️ مقصودٌ ألّا تدخل هنا: الأكوادُ `nonToggleable` (لا تفعل شيئاً)،
/// وأكوادُ تقييد العرض (`*_cost_view`/`*_price_view`/`*_stock_view`) لأنّها
/// تُخفي أعمدةً لا تعمل عملاً، والأكوادُ الحرجةُ ماليّاً.
const screenActionCodes = <ScreenId, List<String>>{
  ScreenId.offers: [
    PermissionCodes.offersView,
    PermissionCodes.offersCreate,
    PermissionCodes.offersEdit,
    PermissionCodes.offersDelete,
  ],
  ScreenId.tables: [
    PermissionCodes.tablesView,
    PermissionCodes.tablesManage,
    PermissionCodes.tablesPosAccess,
    PermissionCodes.tablesAddItems,
    PermissionCodes.tablesCheckout,
    PermissionCodes.tablesTransfer,
    PermissionCodes.tablesCancel,
    PermissionCodes.tablesPrintBill,
    PermissionCodes.tablesDiscount,
    PermissionCodes.tablesMerge,
    PermissionCodes.tablesSplitBill,
  ],
  ScreenId.products: [
    PermissionCodes.productsAdd,
    PermissionCodes.productsEdit,
    PermissionCodes.productsDelete,
    PermissionCodes.productsImport,
    PermissionCodes.productsExport,
    PermissionCodes.productsBarcode,
    PermissionCodes.productsUnits,
  ],
  ScreenId.categories: [
    PermissionCodes.categoriesAdd,
    PermissionCodes.categoriesEdit,
    PermissionCodes.categoriesDelete,
  ],
  ScreenId.customers: [
    PermissionCodes.customersView,
    PermissionCodes.customersAdd,
    PermissionCodes.customersEdit,
    PermissionCodes.customersDelete,
    PermissionCodes.customerMessageSend,
  ],
  ScreenId.parties: [
    PermissionCodes.customersView,
    PermissionCodes.customersAdd,
    PermissionCodes.customersEdit,
    PermissionCodes.customersDelete,
  ],
  ScreenId.suppliers: [
    PermissionCodes.suppliersAdd,
    PermissionCodes.suppliersEdit,
    PermissionCodes.suppliersDelete,
  ],
  ScreenId.salesInvoices: [
    PermissionCodes.salesView,
    PermissionCodes.salesCreate,
    PermissionCodes.salesEdit,
    PermissionCodes.salesDelete,
    PermissionCodes.salesPrint,
  ],
  ScreenId.salesReturns: [
    PermissionCodes.salesReturnView,
    PermissionCodes.salesReturnCreate,
    PermissionCodes.salesReturnDelete,
    PermissionCodes.salesReturnApprove,
    PermissionCodes.salesReturnPrint,
  ],
  ScreenId.purchases: [
    PermissionCodes.purchasesCreate,
    PermissionCodes.purchasesEdit,
    PermissionCodes.purchasesDelete,
    PermissionCodes.purchasesPrint,
  ],
  ScreenId.purchaseReturns: [
    PermissionCodes.purchasesReturnView,
    PermissionCodes.purchasesReturnCreate,
    PermissionCodes.purchasesReturnEdit,
    PermissionCodes.purchasesReturnApprove,
    PermissionCodes.purchasesReturnPrint,
  ],
  ScreenId.inventory: [PermissionCodes.inventoryView, PermissionCodes.inventoryEdit],
  ScreenId.kitchen: [PermissionCodes.kitchenView, PermissionCodes.kitchenManage],
  ScreenId.loyalty: [PermissionCodes.loyaltyView, PermissionCodes.loyaltyManage],
  ScreenId.distribution: [PermissionCodes.distributionView, PermissionCodes.distributionManage],
  ScreenId.manufacturing: [PermissionCodes.manufacturingView, PermissionCodes.manufacturingManage],
  ScreenId.fixedAssets: [
    PermissionCodes.assetsView,
    PermissionCodes.assetsManage,
    PermissionCodes.assetsDepreciation,
  ],
  ScreenId.eInvoice: [PermissionCodes.einvoiceView, PermissionCodes.einvoiceSubmit, PermissionCodes.einvoiceCancel],
};

/// مجموعةُ الأكواد التي يفتح أيٌّ منها الشاشةَ [id].
///
/// [primaryCode] هو كودُها في `screenPermissionMap` (يُمرَّر لأنّ الخريطة
/// تعيش في طبقة المزوّدات، وهذا الملفُّ في `core` فلا يستورد منها).
Set<String> screenPermissionSet(ScreenId id, String? primaryCode) => {
      ?primaryCode,
      if (!strictPermissionScreens.contains(id))
        ...?screenActionCodes[id],
    };

/// هل يفتح المستخدمُ ذو [permissions] الشاشةَ [id]؟
///
/// - [bypass]: تجاوزُ مدير النظام (`hasSystemAdminBypass`).
/// - [primaryCode]: كودُ الشاشة في `screenPermissionMap`؛ `null` ⇒ شاشةٌ
///   بلا بوّابة (مفتوحةٌ).
/// - [strict]: يعيد السلوكَ القديمَ (كودٌ واحدٌ بالضبط) — مخرجُ تراجعٍ.
///
/// الصلاحيةُ **المشروطةُ** (`grant_mode=conditional`) صفُّها موجودٌ في
/// القائمة فتفتح الشاشة؛ والموافقةُ تُطلَب عند الفعل لا عند الفتح.
bool canOpenScreen(
  Iterable<String> permissions,
  ScreenId id, {
  required String? primaryCode,
  required bool bypass,
  bool strict = false,
}) {
  if (bypass) return true;
  if (primaryCode == null) return true;
  final held = permissions is Set<String> ? permissions : permissions.toSet();
  if (strict) return held.contains(primaryCode);
  return screenPermissionSet(id, primaryCode).any(held.contains);
}

/// هل [code] ممنوحٌ **مشروطاً** (يحتاج موافقةَ مدير عند الفعل)؟
bool isConditional(Iterable<String> permissions, String code) =>
    PermissionCodes.isConditionalIn(permissions.toList(), code);
