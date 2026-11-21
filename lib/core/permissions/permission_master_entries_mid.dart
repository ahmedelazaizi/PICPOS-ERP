// Master-list entries (E-Invoicing .. Navigation & Sidebar) split out of
// permission_codes.dart to keep it under the file-size ceiling. Spread into
// PermissionCodes.masterList at the same position (order preserved).
import 'package:picpos_erp/core/i18n/tr.dart';
import 'permission_codes.dart';

List<Map<String, String>> get einvoicingToNavigationPermissionEntries => [
  // Shared four-eyes authority used by desktop and phone variance approval.
  {
    'code': 'approve_high_value_return',
    'name': tr('اعتماد الفروق والمرتجعات عالية القيمة'),
    'category': 'pos',
  },
  // ── E-Invoicing ──
  {
    'code': PermissionCodes.einvoiceView,
    'name': tr('عرض الفوترة الإلكترونية'),
    'category': 'einvoice',
  },
  {
    'code': PermissionCodes.einvoiceSubmit,
    'name': tr('إرسال فاتورة إلكترونية'),
    'category': 'einvoice',
  },
  {
    'code': PermissionCodes.einvoiceCancel,
    'name': tr('إلغاء فاتورة إلكترونية'),
    'category': 'einvoice',
  },

  // ── Accounting ──
  {
    'code': PermissionCodes.accountingView,
    'name': tr('عرض الحسابات والقيود'),
    'category': 'accounting',
  },
  {
    'code': PermissionCodes.accountingManage,
    'name': tr('إدارة القيود المحاسبية'),
    'category': 'accounting',
  },
  {
    'code': PermissionCodes.accountingJournal,
    'name': tr('إنشاء قيود يومية'),
    'category': 'accounting',
  },
  {
    'code': PermissionCodes.accountingJournalApprove,
    'name': tr('اعتماد القيود اليومية'),
    'category': 'accounting',
  },
  {
    'code': PermissionCodes.inventoryReclassify,
    'name': tr('إعادة تصنيف أرصدة المخزون بين حسابات الأنواع'),
    'category': 'accounting',
  },

  // ── Manufacturing ──
  {
    'code': PermissionCodes.manufacturingView,
    'name': tr('عرض أوامر التصنيع'),
    'category': 'manufacturing',
  },
  {
    'code': PermissionCodes.manufacturingManage,
    'name': tr('إدارة التصنيع والمكونات'),
    'category': 'manufacturing',
  },

  // ── Fixed Assets ──
  {
    'code': PermissionCodes.assetsView,
    'name': tr('عرض الأصول الثابتة'),
    'category': 'assets',
  },
  {
    'code': PermissionCodes.assetsManage,
    'name': tr('إدارة الأصول الثابتة'),
    'category': 'assets',
  },
  {
    'code': PermissionCodes.assetsDepreciation,
    'name': tr('تشغيل الإهلاك'),
    'category': 'assets',
  },

  // ── Operational Expenses ──
  // فئةُ «المحاسبة»: تسجيلُ المصروف يرحّل قيدَ يوميّةٍ ويخصم من الخزنة،
  // والاعتمادُ فصلُ أدوارٍ لا فعلٌ محاسبيّ.
  {
    'code': PermissionCodes.expensesManage,
    'name': tr('تسجيل المصروفات التشغيلية'),
    'category': 'accounting',
  },
  {
    'code': PermissionCodes.expensesApprove,
    'name': tr('اعتماد وسداد المصروفات'),
    'category': 'accounting',
  },

  // ── Landed Cost ──
  // فئةُ «المشتريات» لا «المخزون»: الورقةُ تتبع فاتورةَ شراءٍ بعينها،
  // وفتحُ الشاشة نفسِه محكومٌ بـ`purchases_create`.
  {
    'code': PermissionCodes.landedCostApply,
    'name': tr('تطبيق ورقة التكاليف المحمَّلة'),
    'category': 'purchases',
  },

  // ── Analytics ──
  {
    'code': PermissionCodes.analyticsView,
    'name': tr('عرض لوحة التحليلات'),
    'category': 'analytics',
  },

  // ── Branches ──
  {
    'code': PermissionCodes.branchesManage,
    'name': tr('إدارة الفروع'),
    'category': 'branches',
  },

  // ── Navigation & Sidebar ──
  {
    'code': PermissionCodes.quotesView,
    'name': tr('عرض عروض الأسعار'),
    'category': 'sales',
  },
  {
    'code': PermissionCodes.returnsView,
    'name': tr('عرض المرتجعات'),
    'category': 'sales',
  },
  {
    'code': PermissionCodes.warehousesView,
    'name': tr('عرض المستودعات'),
    'category': 'inventory',
  },
  {
    'code': PermissionCodes.stockView,
    'name': tr('عرض حركة المخزون'),
    'category': 'inventory',
  },
  {
    'code': PermissionCodes.stockAudit,
    'name': tr('الجرد الدوري'),
    'category': 'inventory',
  },
  {
    'code': PermissionCodes.partiesView,
    'name': tr('عرض الأطراف'),
    'category': 'customers',
  },
  {
    'code': PermissionCodes.settingsAccess,
    'name': tr('الوصول لشاشة الإعدادات'),
    'category': 'settings',
  },
  {
    'code': PermissionCodes.settingsPosEdit,
    'name': tr('تعديل إعدادات البيع السريع'),
    'category': 'settings',
  },
  {
    'code': PermissionCodes.settingsZeroCostPolicyEdit,
    'name': tr('ضبط سياسة التكلفة الصفرية'),
    'category': 'settings',
  },
  {
    'code': PermissionCodes.modifiersManage,
    'name': tr('إدارة الإضافات والمعدلات'),
    'category': 'settings',
  },

  // QA D1-008 (2026-05-15): the duplicate HR block that was here is
  // removed. The earlier block at L1156-1160 is the canonical source
  // (hrView/hrManage/hrAdvanceRecord/hrPayrollProcess). syncAllPermissions
  // dedupes by code anyway, but keeping two entries with slightly
  // different display names obscured the master-list audit and let the
  // second name silently override the first via code-key uniqueness.
];
