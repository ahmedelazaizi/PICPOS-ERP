// lib/core/permissions/role_grant_matrix_v201.dart
//
// مجموعات المنح الافتراضي للأكواد الجديدة في مخطط 201 (§8 من
// `.agents/qa/schema_201_spec_v2.md`)، مستخرجةً من `role_grant_matrix.dart`
// (سقف حجم الملف) وتُبسط فيه بـ`...`. والبذرة تقرؤها نفسَها
// (`database_seeder_permissions_v201.dart`) فلا مصدرين يتباعدان.
//
// القاعدة: الأكواد الحساسة (الإلغاء والتصحيح والاسترداد وإدارة الصلاحيات)
// لمدير النظام وحده افتراضاً («لا يمنح التحديث صلاحيات حساسة تلقائياً»).
// لا أدوار «مندوب» في المصفوفة. `customer_advances_*` **لا تُضاف** (سقط جدولا
// السلف).

/// أكواد 201 الجديدة التي تُدرَج صفوفها في البذرة. `customer_refund` منها لكنها
/// **ليست** في منح مدير النظام (P-1/6): حرجةٌ (`criticalFinancialOps`) لا تُمنح
/// افتراضياً لأحد.
const Set<String> kV201SeededCodes = {...kV201GrantsAdmin, 'customer_refund'};

/// مدير النظام: الأكواد الجديدة كلها (وهو يأخذها أصلاً بـ`syncAllPermissions`)
/// عدا `customer_refund` (قرار الإدارة، P-1/6).
const Set<String> kV201GrantsAdmin = {
  'delivery_notes_view',
  'delivery_notes_issue',
  'delivery_notes_confirm',
  'delivery_notes_cancel',
  'sales_orders_create',
  'sales_orders_edit',
  'sales_orders_delete',
  'sales_orders_convert',
  'sales_orders_approve',
  'sales_orders_cancel',
  'sales_orders_edit_approved',
  'sales_orders_attach',
  'quotes_manage',
  'quotes_edit_prices',
  'sales_invoice_correct_payment',
  'user_permissions_manage',
};

const Set<String> kV201GrantsBranchManager = {
  'delivery_notes_view',
  'delivery_notes_issue',
  'delivery_notes_confirm',
  'sales_orders_view',
  'sales_orders_create',
  'sales_orders_edit',
  'sales_orders_convert',
  'sales_orders_approve',
  'sales_orders_attach',
  'quotes_manage',
  'quotes_edit_prices',
};

/// «كاشير متقدم» (لا للكاشير الأساسي: يحتفظ بـ`quotes_view` القائم).
const Set<String> kV201GrantsAdvancedCashier = {
  'sales_orders_view',
  'sales_orders_create',
  'sales_orders_edit',
  'sales_orders_attach',
  'quotes_manage',
};

const Set<String> kV201GrantsAccountant = {'sales_orders_view'};

/// «مدير مخزون» و«مشرف مخزن».
const Set<String> kV201GrantsWarehouseManager = {
  'delivery_notes_view',
  'delivery_notes_issue',
  'delivery_notes_confirm',
};

/// «مخزني»: العرض فقط.
const Set<String> kV201GrantsStockKeeper = {'delivery_notes_view'};

/// دور ← منحه الافتراضي في 201 (للبذرة وللترقية).
const Map<String, Set<String>> kV201RoleGrants = {
  'مدير النظام': kV201GrantsAdmin,
  'مدير فرع': kV201GrantsBranchManager,
  'كاشير متقدم': kV201GrantsAdvancedCashier,
  'محاسب': kV201GrantsAccountant,
  'مدير مخزون': kV201GrantsWarehouseManager,
  'مشرف مخزن': kV201GrantsWarehouseManager,
  'مخزني': kV201GrantsStockKeeper,
};

/// أكواد **قائمة** صفوفاً في القواعد المرقّاة (بذرة v77 وقبلها) فلا تظهر في فرق
/// الأكواد المعروفة، لكنّ منحها الافتراضي الجديد (§8) يُطبَّق مرة واحدة في
/// ترحيل 201 مثل الجديدة.
const Set<String> kV201GrantsOnUpgradeAlso = {
  'sales_orders_view',
  'sales_orders_create',
  'sales_orders_edit',
  'sales_orders_delete',
  'sales_orders_convert',
};
