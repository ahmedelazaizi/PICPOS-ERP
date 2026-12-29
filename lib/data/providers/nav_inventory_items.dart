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
    permission: PermissionCodes.productsAdd,
    index: 4,
    section: kInventoryGroupLabel,
    group: 'inventory',
  ),
  NavItemDef(
    icon: PhosphorIconsBold.squaresFour,
    label: 'التصنيفات',
    permission: PermissionCodes.productsAdd,
    index: 5,
    group: 'inventory',
  ),
  // PicPos وحدَها.
  NavItemDef(
    icon: PhosphorIconsBold.currencyCircleDollar,
    label: 'قوائم الأسعار',
    permission: PermissionCodes.priceListsManage,
    index: 99,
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
    permission: PermissionCodes.inventoryView,
    index: 8,
    group: 'inventory',
  ),
  // كان «أرصدة المخزون» وهو يفتح نموذجَ السند (ملاحظة المالك 02).
  NavItemDef(
    icon: PhosphorIconsBold.arrowCircleDown,
    label: 'سند إدخال',
    permission: PermissionCodes.inventoryView,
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
    permission: PermissionCodes.inventoryTransfer,
    index: 20,
    group: 'inventory',
  ),
  NavItemDef(
    icon: PhosphorIconsBold.arrowsDownUp,
    label: 'حركة المخزون',
    // SEC-3 (ق-10): الحركاتُ برمز `stock_view` لا برمز الأرصدة.
    permission: PermissionCodes.stockView,
    index: 29,
    group: 'inventory',
  ),
  // PicPos وحدَها.
  NavItemDef(
    icon: PhosphorIconsBold.mapPin,
    // اسمٌ مختصرٌ للقائمة الجانبية (عرضُها 200 بلا قصّ)؛ عنوانُ الشاشة نفسِها
    // يبقى «إدارة المستودعات والمواقع».
    label: 'المستودعات',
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
    permission: PermissionCodes.inventoryView,
    index: 38,
    group: 'inventory',
  ),
  NavItemDef(
    icon: PhosphorIconsBold.money,
    label: 'التكاليف المحملة',
    permission: PermissionCodes.purchasesCreate,
    index: 41,
    group: 'inventory',
  ),
  NavItemDef(
    icon: PhosphorIconsBold.listChecks,
    label: 'الجرد الدوري',
    permission: PermissionCodes.inventoryView,
    index: 42,
    group: 'inventory',
  ),
];

/// ربطُ الشاشةِ بكود صلاحيّتها في `screenPermissionMap`.
const kInventoryScreenPermissions = <ScreenId, String>{
  ScreenId.products: PermissionCodes.productsAdd,
  ScreenId.categories: PermissionCodes.productsAdd,
  ScreenId.inventory: PermissionCodes.inventoryView,
  ScreenId.inventoryBonds: PermissionCodes.inventoryView,
  ScreenId.stockTransfer: PermissionCodes.inventoryTransfer,
  ScreenId.stockMovements: PermissionCodes.stockView,
  ScreenId.inventoryIssueBond: PermissionCodes.inventoryEdit,
  ScreenId.itemCard: PermissionCodes.inventoryView,
  ScreenId.warehousesLocations: PermissionCodes.warehousesView,
  ScreenId.warehouseCard: PermissionCodes.warehousesView,
  ScreenId.priceLists: PermissionCodes.priceListsManage,
};

/// فهارسُ لا يراها UralCash أبداً (`kPicPosOnlyNavIndexes`).
const kInventoryPicPosOnlyNavIndexes = <int>{89, 90, 91, 92, 99};
