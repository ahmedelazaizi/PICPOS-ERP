// «المخزون والمستودعات» — مداخلُ القائمة وصلاحيّاتُها وفهرسُها PicPos وحدَها.
//
// في ملفٍّ مستقلٍّ لأن `auth_providers.dart` على سقف حارس الحجم
// (`file_size_ratchet_test`)، وتُنثَر هذه الثوابتُ فيه بالـspread.
// الترتيبُ هنا هو ترتيبُ المجموعة في القائمة الجانبيّة.
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/navigation/screen_id.dart';
import '../../core/permissions/permission_codes.dart';
import 'auth_providers.dart' show NavItemDef;

/// عنوانُ المجموعة (والقسمِ الأوّل فيها).
const kInventoryGroupLabel = 'المخزون والمستودعات';

const kInventoryNavItemDefs = <NavItemDef>[
  NavItemDef(
    icon: PhosphorIconsBold.package,
    label: 'الأصناف',
    permission: 'products_add',
    index: 4,
    section: kInventoryGroupLabel,
    group: 'inventory',
  ),
  NavItemDef(
    icon: PhosphorIconsBold.squaresFour,
    label: 'التصنيفات',
    permission: 'products_add',
    index: 5,
    group: 'inventory',
  ),
  // PicPos وحدَها.
  NavItemDef(
    icon: PhosphorIconsBold.identificationCard,
    label: 'بطاقة الصنف',
    permission: PermissionCodes.inventoryView,
    index: 90,
    group: 'inventory',
  ),
  // كان «المخزون»: شاشةُ الأرصدة الحقيقيّة (ملاحظة المالك 06).
  NavItemDef(
    icon: PhosphorIconsBold.warehouse,
    label: 'أرصدة المخزون',
    permission: 'inventory_view',
    index: 8,
    group: 'inventory',
  ),
  // كان «أرصدة المخزون» وهو يفتح نموذجَ السند (ملاحظة المالك 02).
  NavItemDef(
    icon: PhosphorIconsBold.arrowCircleDown,
    label: 'سند إدخال',
    permission: 'inventory_view',
    index: 19,
    group: 'inventory',
  ),
  // PicPos وحدَها — تحت «سند إدخال» مباشرةً.
  NavItemDef(
    icon: PhosphorIconsBold.arrowCircleUp,
    label: 'سند إخراج',
    permission: PermissionCodes.inventoryEdit,
    index: 89,
    group: 'inventory',
  ),
  NavItemDef(
    icon: PhosphorIconsBold.arrowsLeftRight,
    label: 'سند تحويل اصناف',
    permission: 'inventory_transfer',
    index: 20,
    group: 'inventory',
  ),
  NavItemDef(
    icon: PhosphorIconsBold.arrowsDownUp,
    label: 'حركة المخزون',
    permission: 'inventory_view',
    index: 29,
    group: 'inventory',
  ),
  // PicPos وحدَها.
  NavItemDef(
    icon: PhosphorIconsBold.mapPin,
    label: 'إدارة المستودعات والمواقع',
    permission: PermissionCodes.warehousesView,
    index: 91,
    group: 'inventory',
  ),
  NavItemDef(
    icon: PhosphorIconsBold.buildings,
    label: 'بطاقة المستودع',
    permission: PermissionCodes.warehousesView,
    index: 92,
    group: 'inventory',
  ),
  // ⚠️ الثلاثةُ التاليةُ **متقاعدةٌ في PicPos** بأمر المالك 2026-09-12 —
  // راجع [kPicPosRetiredNavIndexes]. وتبقى مكتوبةً هنا لأن القائمةَ مشتركةٌ
  // مع الفورك الآخر، فحذفُ السطر يسحب الشاشةَ منه أيضاً.
  NavItemDef(
    icon: PhosphorIconsBold.truck,
    label: 'طلبات الصرف',
    permission: 'inventory_view',
    index: 38,
    group: 'inventory',
  ),
  NavItemDef(
    icon: PhosphorIconsBold.money,
    label: 'التكاليف المحملة',
    permission: 'purchases_create',
    index: 41,
    group: 'inventory',
  ),
  NavItemDef(
    icon: PhosphorIconsBold.listChecks,
    label: 'الجرد الدوري',
    permission: 'inventory_view',
    index: 42,
    group: 'inventory',
  ),
];

/// ربطُ الشاشةِ بكود صلاحيّتها في `screenPermissionMap`.
const kInventoryScreenPermissions = <ScreenId, String>{
  ScreenId.products: 'products_add',
  ScreenId.categories: 'products_add',
  ScreenId.inventory: 'inventory_view',
  ScreenId.inventoryBonds: 'inventory_view',
  ScreenId.stockTransfer: 'inventory_transfer',
  ScreenId.stockMovements: 'inventory_view',
  ScreenId.inventoryIssueBond: PermissionCodes.inventoryEdit,
  ScreenId.itemCard: PermissionCodes.inventoryView,
  ScreenId.warehousesLocations: PermissionCodes.warehousesView,
  ScreenId.warehouseCard: PermissionCodes.warehousesView,
};

/// فهارسُ لا يراها UralCash أبداً (`kPicPosOnlyNavIndexes`).
const kInventoryPicPosOnlyNavIndexes = <int>{89, 90, 91, 92};
