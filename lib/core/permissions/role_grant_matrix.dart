import 'role_grant_matrix_v201.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

// Spec 078 — Role-Permission default-grant matrix.
//
// Mirrors the role-permission seed in database_seeder_permissions.dart
// (seedRolesAndPermissions). Re-declared here as a typed, immutable
// constant so:
//   1. The pre-flight check (RoleGrantPreflightService) has a single
//      source of truth to diff against without going through the
//      seeder's imperative INSERT loops.
//   2. The Settings UI can display "this role normally has X perms"
//      to operators without re-running the seeder.
//
// Source of truth contract:
// - Fresh installs: the seeder's role-grant loops (lines ~693-880 of
//   database_seeder_permissions.dart) are authoritative.
// - Existing installs after upgrade: this matrix tells the operator
//   which perms SHOULD have been granted but weren't (because the
//   seeder only runs on fresh install). The UI's "grant defaults"
//   button INSERT-OR-IGNOREs from this matrix.
//
// **Drift detector**: a unit test (role_grant_matrix_test.dart) reads
// the seeder source and asserts each role's list matches the matrix
// below — change the seeder, this test fails until you mirror the
// change here. Prevents silent divergence between the two declarations.
//
// **Admin role**: gets a catch-all in the seeder (every perm except
// `criticalFinancialOps`) AND syncAllPermissions auto-grants new
// perms to admin on every server-mode boot. So in theory admin
// never needs an entry here.
//
// **In practice** (Spec 086, field 2026-05-19): on at least one
// production server the auto-grant in `syncAllPermissions` silently
// missed `branches_manage`, `pos_shift_open`, `pos_shift_close` —
// admin hit 403 on shift open/close and branch insert through the
// mirror. Root cause undetermined (raw SQL `ON CONFLICT DO NOTHING`
// against composite PK + per-row try blocks make individual failures
// invisible). Adding a minimal safety-net entry below makes the
// matrix-based self-heal (`grantMissingDefaults`) treat admin like
// any other role for THESE specific codes — defense in depth.

/// «موظف مخزن» — counts and receives; no transfers, vouchers or approval.
const String kWarehouseClerkRole = 'موظف مخزن';

/// «مشرف مخزن» — the clerk plus transfers / vouchers (approval code joins in W3-W4).
const String kWarehouseSupervisorRole = 'مشرف مخزن';

class RoleGrantMatrix {
  RoleGrantMatrix._();

  /// Role name (Arabic, as inserted by the seeder) → set of perm
  /// codes that role SHOULD have for default operation.
  ///
  /// "Should have" means: without these, the user in that role will
  /// hit 403 on common server endpoints once Spec 077's flag is ON.
  static const Map<String, Set<String>> defaultGrants = {
    // Spec 086 — safety net for admin essentials. NOT a full admin
    // perm list (the seeder + syncAllPermissions catch-all are still
    // authoritative for the complete set). These are the codes that
    // field smoke (2026-05-19, mirror V148) caught silently missing
    // and that block core POS / branch flows when absent.
    'مدير النظام': {
      Perm.posShiftForceClose,
      // DEFECT-096: قيد إعادة تصنيف المخزون (مدير النظام والمدير المالي فقط).
      Perm.inventoryReclassify,
      Perm.purchasesCostEdit,
      // Plan 2026-10-23 §B.4 — pairing/revoking devices is a permission now,
      // not a role-name check. Only this role by default.
      Perm.devicesPairManage,
      // Plan 2026-10-24 Q-M3: the branch-manager console (mirror) sign-in.
      Perm.mirrorConsole,
      Perm.branchesManage,
      Perm.posShiftOpen,
      Perm.posShiftClose,
      // Dashboard بقت متبوّبة بـ`dashboard_access` بدل `pos_access`. الكود ده
      // بيتمنح لكل دور تشغيلي عشان الترقية ما تسحبش الشاشة من حد — السحب
      // قرار المدير، مش أثر جانبي للإصلاح.
      Perm.dashboardAccess,
      Perm.mobileAdminAccess,
      // Task 6a — نفس منطق سبب٠٨٦ فوق: الأكواد الستة دي مش في أي قايمة
      // أدوار ثابتة في السيدر (`assets_view`/`distribution_view`/
      // `einvoice_view`/`manufacturing_view` مالهاش دور غير مدير النظام
      // أصلاً)، فـ`syncAllPermissions` هي اللي بتمنحها لمدير النظام وقت
      // التشغيل — مش `seedRolesAndPermissions` الثابت. سجل سبب٠٨٦ نفسه
      // بيقول إن اللوب ده فشل بصمت لأكواد معيّنة على سيرفر إنتاج فعلي.
      // إضافتها هنا كخط دفاع تاني بتخلي `grantMissingDefaults` (زرار
      // «منح الصلاحيات الافتراضية») قادر يصلّح تركيبة قديمة اتصاب بنفس
      // الفشل الصامت، من غير ما نمنح أي دور تاني حاجة مكانش عنده.
      // ملحوظة: `modify_closed_period` اتقصد قصداً برّه القايمة دي —
      // كود فصل سلطات (segregation of duties)، ما ينفعش يتمنح تلقائياً
      // ولا حتى لمدير النظام.
      Perm.assetsManage,
      Perm.assetsDepreciation,
      Perm.distributionManage,
      Perm.einvoiceSubmit,
      Perm.einvoiceCancel,
      Perm.manufacturingManage,
      // Task 6b — نفس المنطق بالظبط: `kitchen_view`/`loyalty_view`/
      // `offers_view`/`tables_view` مالهاش دور غير مدير النظام في أي قايمة
      // ثابتة تحت (نفس حالة الأربعة كودات فوق)، فـ`syncAllPermissions` هي
      // اللي بتمنح الأكواد دي وقت التشغيل. إضافتهم هنا خط دفاع تاني بس، مش
      // منحة جديدة.
      Perm.kitchenManage,
      Perm.loyaltyManage,
      Perm.modifiersManage,
      Perm.offersCreate,
      Perm.offersEdit,
      Perm.offersDelete,
      Perm.tablesManage,
      // Task 7 — نفس المنطق بالظبط: الأكواد التمانية دي (البيع السريع) مش في
      // أي قايمة أدوار ثابتة في السيدر أصلاً — حتى الأكواد الشقيقة المنفَّذة
      // فعلاً من قبل زي pos_search/pos_table_select/pos_clear_cart مش موجودة
      // هناك برضه. الوضع الطبيعي لأكواد البيع السريع الدقيقة دي إن المدير هو
      // اللي يفعّلها لكل دور من شاشة «الأدوار والصلاحيات» حسب احتياج الفرع —
      // مش منحة افتراضية للأدوار المزروعة. إضافتها هنا خط دفاع تاني بس
      // (زي سبب٠٨٦) عشان زرار «منح الصلاحيات الافتراضية» يقدر يصلّح مدير
      // النظام لو syncAllPermissions فشل بصمت، مش منحة جديدة لأي دور تشغيلي.
      Perm.posCustomerAdd,
      Perm.posExpenseDescription,
      Perm.posGridToggle,
      Perm.posLowStockAlert,
      Perm.posNoteAdd,
      Perm.posNotifications,
      Perm.posWeightDialog,
      Perm.posWorkOrder,
      // دفعة ٨ — نفس المنطق: الستة دول مش في أي قايمة أدوار ثابتة كانت
      // بتخص مدير النظام (بياخدهم من حلقة «كل الصلاحيات ما عدا الحرجة» +
      // `syncAllPermissions`)، والمدخل هنا خط دفاع تاني بس زي سبب٠٨٦.
      Perm.productsPriceView,
      Perm.productsCostView,
      Perm.productsStockView,
      Perm.productsLock,
      Perm.productsExpiry,
      Perm.productsImage,
      // دفعة ٩ — نفس المنطق (خط دفاع تاني لمدير النظام).
      Perm.salesAmountsView,
      Perm.salesPrint,
      Perm.salesReturnPrint,
      Perm.salesReturnDelete,
      Perm.purchasesPrint,
      Perm.purchasesReturnPrint,
      // دفعة ١٠ — إعدادات على مستوى النظام. **ولا دور تشغيلي بياخدها**:
      // كل حرّاسها بتجاوز مدير يعني مفيش منع نهائي، والنهارده أي دور معاه
      // `settings_view` (مدير فرع/محاسب متقدم) يقدر يبدّل وصلة قاعدة
      // البيانات أو يغيّر عملة النظام — وده بالظبط اللي الأكواد دي موجودة
      // عشانه. المدخل هنا خط دفاع تاني لمدير النظام بس.
      Perm.settingsCompany,
      Perm.settingsCurrency,
      Perm.settingsPosEdit,
      Perm.settingsTax,
      Perm.systemDatabase,
      Perm.systemLicense,
      // دفعة ١١ — كروت/رسوم لوحة التحكم.
      Perm.dashboardSalesToday,
      Perm.dashboardChart,
      Perm.dashboardAlerts,
      // دفعة ١٢ — التقارير.
      Perm.reportsSuppliers,
      Perm.reportsDeliveryRecon,
      // التكاليف المحمَّلة — نفس منطق `assets_depreciation` فوق حرفاً بحرف:
      // كودٌ جديدٌ مالوش دور تشغيلي في أي قايمة ثابتة تحت، فـ`syncAllPermissions`
      // هي اللي بتمنحه لمدير النظام وقت التشغيل — وهي اللي فشلت بصمت على
      // سيرفر إنتاج فعلي (سبب٠٨٦). المدخل هنا خط دفاع تاني بس عشان زرار «منح
      // الصلاحيات الافتراضية» يقدر يصلّح، مش منحة جديدة لأي دور.
      //
      // ⚠️ ومنحه لدور تشغيلي (مخزني/محاسب) قرار مالك مش أثر جانبي للإصلاح:
      // التطبيق بيرحّل قيد يومية وبيحرّك تكلفة كل صنف في الفاتورة.
      Perm.landedCostApply,
      // لوحة الأداء المالي — خط دفاع تاني لمدير النظام (نفس منطق سبب٠٨٦).
      Perm.dashboardFinanceView,
      ...kV201GrantsAdmin,
    },
    // دفعة ١١ — `dashboard_alerts` (بانر تنبيه نقص المخزون) اتمنح لكل دور
    // تشغيلي تحت: الحارس بتاعه إخفاء بلا تجاوز مدير، وكل دور بيشوف اللوحة
    // النهارده بيشوف البانر، فمن غير المنحة الترقية بتشيله — والتنبيه ده شغل
    // يومي لأمين المخزن.
    //
    // بالمقابل `dashboard_sales_today` و`dashboard_chart` **ما اتمنحوش لأي
    // دور تشغيلي عن قصد**: دول بيانات فلوس (صافي الإيراد، هامش الربح،
    // تركيبة الإيراد) — نفس فئة `dashboard_profit` و`treasury_balance_view`
    // اللي مش ممنوحين لأي دور أصلاً. منح الرسوم كان هيسرّب هامش الربح من
    // القوس بينما كارت الربح نفسه مموّه.
    'كاشير': {
      Perm.posPaymentCash,
      Perm.posPaymentCard,
      Perm.posPaymentTransfer,
      Perm.posPaymentMultiple,
      // قرار المالك 2026-11-15: لا `sales_return_create` للكاشير الأساسي؛
      // يطلب موافقة مدير (X-Approval-Proof). يبقى للمتقدم ومدير الفرع.
      Perm.posAccess,
      Perm.posHoldOrder,
      Perm.posSave,
      Perm.posPrint,
      Perm.posShiftOpen,
      Perm.posShiftClose,
      // 2026-08-13 — شريحةُ «توصيل» في لوحة الدفع صارت محروسةً بـ
      // `pos_delivery` (قرارُ المالك). وبلا المنحة يطلب **كلُّ** طلبِ توصيلٍ
      // كلمةَ مرور مسؤول — كسرُ شغلٍ لا تأمين، وهو نفسُ منطق منحة
      // `sales_amounts_view` أدناه.
      Perm.posDelivery,
      // 2026-08-16 — قرارُ المالك: زرُّ «مرتجع سريع» ومحرِّرُ أسطره في
      // شاشة بيع PicPos صارا محروسَين بـ`pos_return`/`pos_item_plus`/
      // `pos_item_minus` (حارسُ التكافؤ رصد وصولَهما). هذه أفعالٌ يوميّةٌ
      // للكاشير الأساسي، وإنفاذُها بلا منحٍ كان سيجعل كلَّ ضغطةِ «+» أو
      // فتحِ وضع المرتجع تطلب موافقةَ مسؤول — كسرُ شغلٍ لا تأمين، بنفس
      // منطق `pos_delivery` فوق. (‏`pos_return` كان ممنوحاً سلفاً لـ«كاشير
      // متقدم»/«مدير فرع» وحدهما؛ القرارُ اليوم يضيف الكاشيرَ الأساسيّ.)
      Perm.posReturn,
      // الاستبدال: يمنحه السيدر للدور نفسه (2026-08-19)؛ المصفوفة تُلحق به
      // التركيبات القائمة (الإنفاذ في exchange_repository_impl).
      Perm.posExchange,
      Perm.posItemPlus,
      Perm.posItemMinus,
      // Spec 084 — Spec 077 gates `/api/sales` POST on `sales_create`.
      // Without it the entire POS path dies (4× DEAD-LETTER per session).
      // `sales_view` lets the cashier list their previous invoices.
      Perm.salesCreate,
      Perm.salesView,
      // عروض الأسعار صارت شاشةً مستقلّةً مبوّبةً بـ`quotes_view` بعد أن كانت
      // تبويباً داخل فواتير البيع (‏`sales_view`) — المنحةُ تُبقي الوصولَ.
      Perm.quotesView,
      Perm.dashboardAccess,
      Perm.mobileAdminAccess,
      Perm.dashboardAlerts,
      // دفعة ٩ — `sales_amounts_view` بيحجب مبالغ قائمة فواتير البيع، وأي
      // دور معاه `sales_view` كان بيشوفها النهارده. الطباعة بتجاوز مدير
      // فمش منع، بس كلمة سر مع كل طباعة مش قابلة للاستعمال.
      Perm.salesAmountsView,
      Perm.salesPrint,
      Perm.salesReturnPrint,
    },
    'مخزني': {
      Perm.inventoryView,
      // SEC-3: stock_view (حركات المخزون) منفصلٌ عن inventory_view (الأرصدة).
      Perm.stockView,
      Perm.inventoryEdit,
      // Warehouse app (plan §B.4): the app user = «مسؤول المخزن».
      Perm.warehouseMobileAccess,
      Perm.goodsReceiptMobile,
      Perm.stockCountSubmit,
      Perm.inventoryTransfer,
      Perm.productsView,
      Perm.productsAdd,
      Perm.productsEdit,
      Perm.suppliersView,
      Perm.purchasesCreate,
      Perm.categoriesView,
      Perm.dashboardAccess,
      Perm.mobileAdminAccess,
      Perm.dashboardAlerts,
      // دفعة ٨ — الأعمدة والأقسام دي كانت مكشوفة لأي دور يفتح شاشة الأصناف
      // (أكواد بلا إنفاذ). بعد ما اتحطّ عليها حرّاس، الدور ده لازم ياخدها
      // في **مسار الترقية** كمان مش في التركيب الجديد بس — المصفوفة هي
      // اللي `grantMissingDefaults()` بيقرا منها للتركيبات القايمة.
      Perm.productsPriceView,
      Perm.productsCostView,
      Perm.productsStockView,
      Perm.productsLock,
      Perm.productsExpiry,
      Perm.productsImage,
      // دفعة ٩ — الدور ده معاه `purchases_create` بس (مالوش `sales_view`).
      Perm.purchasesPrint,
      Perm.purchasesReturnPrint,
      ...kV201GrantsStockKeeper,
    },
    // Warehouse app roles (plan §B.4). Created idempotently by
    // ensureWarehouseRoles (grantMissingDefaults only grants, never creates).
    kWarehouseClerkRole: {
      Perm.warehouseMobileAccess,
      Perm.inventoryView,
      Perm.goodsReceiptMobile,
      Perm.stockCountSubmit,
    },
    kWarehouseSupervisorRole: {
      Perm.warehouseMobileAccess,
      Perm.inventoryView,
      Perm.stockView,
      Perm.inventoryEdit,
      Perm.inventoryTransfer,
      Perm.goodsReceiptMobile,
      Perm.stockCountSubmit,
      Perm.stockAdjustApprove,
      ...kV201GrantsWarehouseManager,
    },
    'محاسب': {
      Perm.purchasesCostEdit,
      // ── إرسالُ مستندات العميل على واتساب (2026-09-12) ─────────────────
      // مخاطبةُ الزبون باسم المحلّ فعلٌ تمثيليّ، فلا تُمنَح افتراضاً لكلّ
      // من يقرأ العميل: أمرُ المالك نصَّ على أنّ الإرسال «بيفرق من مستخدم
      // لاخر». وتُمنَح للأدوار التي تُطالِب وتُراسل فعلاً — والكاشيرُ
      // خارجها عن قصدٍ حتى يمنحها مديرُ النظام لمن يشاء.
      Perm.customerMessageSend,
      Perm.reportsView,
      Perm.reportsExport,
      // دفعة ١٢ — كشف حساب المورد شغل يومي للدور ده (معاه reports_view
      // و suppliers_view)؛ من غير المنحة كل فتحة تستنى موافقة مدير.
      Perm.reportsSuppliers,
      Perm.treasuryView,
      Perm.customersView,
      Perm.suppliersView,
      Perm.salesView,
      // عروض الأسعار صارت شاشةً مستقلّةً مبوّبةً بـ`quotes_view` بعد أن كانت
      // تبويباً داخل فواتير البيع (‏`sales_view`) — المنحةُ تُبقي الوصولَ.
      Perm.quotesView,
      Perm.purchasesView,
      Perm.dashboardAccess,
      Perm.mobileAdminAccess,
      Perm.dashboardAlerts,
      // Task 3d — عنصر قائمة «التحليلات» كان على reports_view العام
      // بينما screenPermissionMap يربط الشاشة بـ analytics_view. هذا
      // الدور عنده reports_view فكان بيشوف الرابط قبل الإصلاح؛ الكود
      // ده بيتمنح هنا عشان الإصلاح ما يسحبش الرابط لوحده — السحب قرار
      // المدير.
      Perm.analyticsView,
      // دفعة ٩ — معاه `sales_view` و`purchases_view` فبيفتح القايمتين.
      Perm.salesAmountsView,
      Perm.salesPrint,
      Perm.salesReturnPrint,
      Perm.purchasesPrint,
      Perm.purchasesReturnPrint,
      ...kV201GrantsAccountant,
    },
    'مدير مالي': {
      Perm.purchasesCostEdit,
      Perm.inventoryReclassify,
      // ── إرسالُ مستندات العميل على واتساب (2026-09-12) ─────────────────
      // مخاطبةُ الزبون باسم المحلّ فعلٌ تمثيليّ، فلا تُمنَح افتراضاً لكلّ
      // من يقرأ العميل: أمرُ المالك نصَّ على أنّ الإرسال «بيفرق من مستخدم
      // لاخر». وتُمنَح للأدوار التي تُطالِب وتُراسل فعلاً — والكاشيرُ
      // خارجها عن قصدٍ حتى يمنحها مديرُ النظام لمن يشاء.
      Perm.customerMessageSend,
      // Plan 2026-10-24 Q-M3: the branch-manager console (mirror) sign-in.
      Perm.mirrorConsole,
      // Inherits the full accountant set
      Perm.reportsView,
      Perm.reportsExport,
      // دفعة ١٢ — كشف حساب المورد شغل يومي للدور ده (معاه reports_view
      // و suppliers_view)؛ من غير المنحة كل فتحة تستنى موافقة مدير.
      Perm.reportsSuppliers,
      Perm.treasuryView,
      Perm.customersView,
      Perm.suppliersView,
      Perm.salesView,
      // عروض الأسعار صارت شاشةً مستقلّةً مبوّبةً بـ`quotes_view` بعد أن كانت
      // تبويباً داخل فواتير البيع (‏`sales_view`) — المنحةُ تُبقي الوصولَ.
      Perm.quotesView,
      Perm.purchasesView,
      Perm.dashboardAccess,
      Perm.mobileAdminAccess,
      Perm.dashboardAlerts,
      // FM-only extras (Spec 077 Batch 0.5)
      Perm.commercialPapersManage,
      // لوحة الأداء المالي — قرار المالك: مدير النظام و«مدير مالي» فقط.
      Perm.dashboardFinanceView,
      // مخطّطا لوحة الأداء المالي — نفس قرار المالك (مدير النظام و«مدير مالي»).
      Perm.dashboardChart,
      // Task 3d — نفس منطق analytics_view فوق (محاسب).
      Perm.analyticsView,
      // دفعة ٩ — بيورّث طقم المحاسب (السيدر بينفّذ نفس القايمة للدورين).
      Perm.salesAmountsView,
      Perm.salesPrint,
      Perm.salesReturnPrint,
      Perm.purchasesPrint,
      Perm.purchasesReturnPrint,
      // §٤ — `isOriginallyManager` فحصُ نصٍّ على اسم الدور، فكلُّ دورٍ اسمُه
      // يحوي «مدير» مُعفىً اليومَ من حوار كلمة مرور القائمة الجانبية بلا نظرٍ
      // في صلاحياته. والمنحةُ هنا تجعل المربّعَ في شاشة الصلاحيات موافقاً
      // للواقع بدل أن يظهر مطفأً والدورُ مُعفىً فعلاً.
      Perm.systemSidebarOpen,
    },
    'كاشير متقدم': {
      Perm.posAccess,
      Perm.posDiscount,
      Perm.posReturn,
      // الاستبدال: يمنحه السيدر للدور نفسه (2026-08-19)؛ المصفوفة تُلحق به
      // التركيبات القائمة (الإنفاذ في exchange_repository_impl).
      Perm.posExchange,
      Perm.posPaymentCash,
      Perm.posPaymentCard,
      Perm.posPaymentTransfer,
      Perm.posPaymentMultiple,
      Perm.posHoldOrder,
      Perm.customersView,
      Perm.posShiftOpen,
      Perm.posShiftClose,
      // Spec 084 — same gap as basic cashier.
      Perm.salesCreate,
      Perm.salesView,
      // عروض الأسعار صارت شاشةً مستقلّةً مبوّبةً بـ`quotes_view` بعد أن كانت
      // تبويباً داخل فواتير البيع (‏`sales_view`) — المنحةُ تُبقي الوصولَ.
      Perm.quotesView,
      Perm.dashboardAccess,
      Perm.mobileAdminAccess,
      Perm.dashboardAlerts,
      // دفعة ٩ — نفس منحة الكاشير العادي.
      Perm.salesAmountsView,
      Perm.salesPrint,
      Perm.salesReturnPrint,
      // 2026-08-16 — قرارُ المالك: زرّا «+»/«−» في محرِّر أسطر المرتجع
      // (شاشة PicPos) صارا محروسَين. نفسُ سبب منحة «كاشير» فوق.
      Perm.posItemPlus,
      Perm.posItemMinus,
      // RC1: مرتجعات الكاشير ممنوحة افتراضياً؛ السحب يحتاج موافقة مدير.
      Perm.salesReturnCreate,
      ...kV201GrantsAdvancedCashier,
    },
    'مدير فرع': {
      Perm.posShiftForceClose,
      // DEFECT-055 — يرث من «كاشير متقدم» (راجع التعليق هناك).
      Perm.salesReturnCreate,
      Perm.posManageHeldOrders,
      // ── إرسالُ مستندات العميل على واتساب (2026-09-12) ─────────────────
      // مخاطبةُ الزبون باسم المحلّ فعلٌ تمثيليّ، فلا تُمنَح افتراضاً لكلّ
      // من يقرأ العميل: أمرُ المالك نصَّ على أنّ الإرسال «بيفرق من مستخدم
      // لاخر». وتُمنَح للأدوار التي تُطالِب وتُراسل فعلاً — والكاشيرُ
      // خارجها عن قصدٍ حتى يمنحها مديرُ النظام لمن يشاء.
      Perm.customerMessageSend,
      // Inherits advanced cashier
      Perm.posAccess,
      Perm.posDiscount,
      Perm.posReturn,
      // الاستبدال: يمنحه السيدر للدور نفسه (2026-08-19)؛ المصفوفة تُلحق به
      // التركيبات القائمة (الإنفاذ في exchange_repository_impl).
      Perm.posExchange,
      Perm.posPaymentCash,
      Perm.posPaymentCard,
      Perm.posPaymentTransfer,
      Perm.posPaymentMultiple,
      Perm.posPaymentCredit,
      Perm.posHoldOrder,
      Perm.customersView,
      Perm.posShiftOpen,
      Perm.posShiftClose,
      // 2026-08-16 — قرارُ المالك: نفسُ سبب منحة «كاشير متقدم» (الدورُ يرثه
      // مفهومياً هنا).
      Perm.posItemPlus,
      Perm.posItemMinus,
      // Spec 084 — branch manager must be able to ring sales too.
      Perm.salesCreate,
      // Plus branch-manager extras
      Perm.inventoryView,
      Perm.stockView,
      Perm.reportsView,
      Perm.treasuryView,
      Perm.posClosingViewDetails,
      Perm.productsAdd,
      Perm.branchesManage,
      Perm.usersManage,
      Perm.salesView,
      // عروض الأسعار صارت شاشةً مستقلّةً مبوّبةً بـ`quotes_view` بعد أن كانت
      // تبويباً داخل فواتير البيع (‏`sales_view`) — المنحةُ تُبقي الوصولَ.
      Perm.quotesView,
      Perm.purchasesCreate,
      Perm.settingsView,
      Perm.dashboardAccess,
      Perm.mobileAdminAccess,
      Perm.dashboardAlerts,
      // Task 3d — نفس منطق analytics_view (محاسب فوق): الدور ده عنده
      // reports_view فكان بيشوف رابط «التحليلات» قبل ما نربطه بكوده
      // الخاص.
      Perm.analyticsView,
      // دفعة ٨ — نفس سبب «مخزني» فوق: `products_add` بيفتح شاشة الأصناف.
      Perm.productsPriceView,
      Perm.productsCostView,
      Perm.productsStockView,
      Perm.productsLock,
      Perm.productsExpiry,
      Perm.productsImage,
      // دفعة ٩ — بيورّث طقم الكاشير المتقدم (مبيعات) + `purchases_create`.
      Perm.salesAmountsView,
      Perm.salesPrint,
      Perm.salesReturnPrint,
      Perm.purchasesPrint,
      Perm.purchasesReturnPrint,
      // §٤ — نفسُ سبب منحة «مدير مالي» فوق.
      Perm.systemSidebarOpen,
      // قرار المالك 2026-11-20: طيّ القائمة وإخفاؤها وإظهارُها (☰) — «مدير فرع» فقط.
      Perm.systemSidebarCollapse,
      Perm.systemSidebarHide,
      Perm.systemSidebarShow,
      // قرار المالك: ضبطُ سياسة التكلفة الصفرية — «مدير فرع» فقط (والمدير العام).
      Perm.settingsZeroCostPolicyEdit,
      ...kV201GrantsBranchManager,
    },
    'محاسب متقدم': {
      // ── إرسالُ مستندات العميل على واتساب (2026-09-12) ─────────────────
      // مخاطبةُ الزبون باسم المحلّ فعلٌ تمثيليّ، فلا تُمنَح افتراضاً لكلّ
      // من يقرأ العميل: أمرُ المالك نصَّ على أنّ الإرسال «بيفرق من مستخدم
      // لاخر». وتُمنَح للأدوار التي تُطالِب وتُراسل فعلاً — والكاشيرُ
      // خارجها عن قصدٍ حتى يمنحها مديرُ النظام لمن يشاء.
      Perm.customerMessageSend,
      Perm.treasuryView,
      Perm.reportsView,
      Perm.settingsView,
      Perm.posClosingViewDetails,
      Perm.salesView,
      // عروض الأسعار صارت شاشةً مستقلّةً مبوّبةً بـ`quotes_view` بعد أن كانت
      // تبويباً داخل فواتير البيع (‏`sales_view`) — المنحةُ تُبقي الوصولَ.
      Perm.quotesView,
      Perm.purchasesCreate,
      Perm.inventoryView,
      Perm.stockView,
      Perm.analyticsView,
      Perm.dashboardAccess,
      Perm.mobileAdminAccess,
      Perm.dashboardAlerts,
      // Task 3d — عنصر قائمة «الفروع» كان على settings_view العام
      // بينما screenPermissionMap يربط الشاشة بـ branches_manage. هذا
      // الدور عنده settings_view فكان بيشوف الرابط؛ الكود ده بيتمنح هنا
      // عشان الإصلاح ما يسحبش الرابط لوحده.
      Perm.branchesManage,
      // دفعة ٩ — `sales_view` + `purchases_create`.
      Perm.salesAmountsView,
      Perm.salesPrint,
      Perm.salesReturnPrint,
      Perm.purchasesPrint,
      Perm.purchasesReturnPrint,
    },
    'مدير مخزون': {
      Perm.inventoryView,
      Perm.stockView,
      Perm.inventoryEdit, // §B.4 «كل ما سبق»: ينشئ السندات ويسردها (WH-013)
      Perm.inventoryTransfer,
      Perm.warehouseMobileAccess,
      Perm.goodsReceiptMobile,
      Perm.stockCountSubmit,
      Perm.stockAdjustApprove,
      Perm.productsAdd,
      Perm.purchasesCreate,
      Perm.reportsView,
      Perm.salesView,
      // عروض الأسعار صارت شاشةً مستقلّةً مبوّبةً بـ`quotes_view` بعد أن كانت
      // تبويباً داخل فواتير البيع (‏`sales_view`) — المنحةُ تُبقي الوصولَ.
      Perm.quotesView,
      Perm.dashboardAccess,
      Perm.mobileAdminAccess,
      Perm.dashboardAlerts,
      // Task 3d — نفس منطق analytics_view فوق (محاسب).
      Perm.analyticsView,
      // دفعة ٨ — نفس سبب «مخزني» فوق: `products_add` بيفتح شاشة الأصناف.
      Perm.productsPriceView,
      Perm.productsCostView,
      Perm.productsStockView,
      Perm.productsLock,
      Perm.productsExpiry,
      Perm.productsImage,
      // دفعة ٩ — `sales_view` + `purchases_create`.
      Perm.salesAmountsView,
      Perm.salesPrint,
      Perm.salesReturnPrint,
      Perm.purchasesPrint,
      Perm.purchasesReturnPrint,
      // §٤ — نفسُ سبب منحتَي «مدير مالي» و«مدير فرع» فوق.
      Perm.systemSidebarOpen,
      ...kV201GrantsWarehouseManager,
    },
  };

  /// Roles in the matrix — for quick membership check.
  /// Custom roles created by operators won't appear here and are
  /// considered "not managed by the matrix" — the pre-flight check
  /// surfaces them with a "manual grant required" note instead of
  /// auto-granting.
  static Set<String> get knownRoleNames => defaultGrants.keys.toSet();
}
