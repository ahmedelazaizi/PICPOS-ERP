// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source of truth: packages/picpos_permissions (lib/src/data/*.dart).
// Regenerate with: dart run tool/gen_permission_codes.dart
// Adding a permission: docs/permissions/ADDING_A_PERMISSION.md
//
// Master-list entries (E-Invoicing .. Navigation & Sidebar), spread into
// PermissionCodes.masterList at the same position (order preserved).
import 'package:picpos_erp/core/i18n/tr.dart';
import 'permission_codes.dart';

List<Map<String, String>> get einvoicingToNavigationPermissionEntries => [
  {
    'code': 'approve_high_value_return',
    'name': tr('اعتماد الفروق والمرتجعات عالية القيمة'),
    'category': 'pos',
  },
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
  {
    'code': PermissionCodes.landedCostApply,
    'name': tr('تطبيق ورقة التكاليف المحمَّلة'),
    'category': 'purchases',
  },
  {
    'code': PermissionCodes.analyticsView,
    'name': tr('عرض لوحة التحليلات'),
    'category': 'analytics',
  },
  {
    'code': PermissionCodes.branchesManage,
    'name': tr('إدارة الفروع'),
    'category': 'branches',
  },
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
];
