// S3.1 — رأسا «الأصول الثابتة» و«إدارة المندوبين» في شريط PicPos.
//
// قرارُ المالك (ج): «سايد بار منفصل» = رأسُ مجموعةٍ مستقلٌّ في الشريط نفسه
// (ليس وحدةً منفصلة). والرأسان لـPicPos وحدَها: UralCash يبقى بقائمته
// ورؤوسه حرفاً بحرف (`_kNavGroupDefsUralCash` و`_uralCashFinanceNavLayout`).
//
// في ملفٍّ مستقلٍّ لأنّ `auth_providers.dart` على سقف حارس الحجم
// (`file_size_ratchet_test`)؛ وفيه رؤوسُ PicPos نفسُها بعد نقلها من هناك.
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/navigation/screen_id.dart';
import '../../core/permissions/permission_codes.dart';
import 'auth_providers.dart' show NavGroupDef, NavItemDef;
import 'nav_inventory_items.dart' show kInventoryGroupLabel;
import 'nav_layout_picpos_sales_purchases.dart';

/// مفتاحا الرأسين الجديدين.
const kPicPosFixedAssetsGroup = 'fixed_assets';
const kPicPosRepsGroup = 'reps';

const _fixedAssetsLabel = 'الأصول الثابتة';
const _repsLabel = 'إدارة المندوبين';

/// رؤوسُ PicPos (انتقلت من `auth_providers.dart` ومعها الرأسان الجديدان).
///
/// ⚠️ الترتيبُ المعروضُ لا يُقرأ من هنا بل من أوّل ظهورٍ لكلّ مفتاحٍ في
/// `kAllNavItemDefs` — فهذه تسميةٌ وأيقونةٌ فحسب.
const kNavGroupDefsPicPos = <NavGroupDef>[
  NavGroupDef('home', 'الشاشة الرئيسية', PhosphorIconsBold.house),
  NavGroupDef('sales', 'المبيعات', PhosphorIconsBold.shoppingCart),
  // S3.1 — بعد «المبيعات» مباشرةً (أوّلُ بنودها الفهرس 78 وهو آخرُ المبيعات).
  NavGroupDef(kPicPosRepsGroup, _repsLabel, PhosphorIconsBold.truck),
  // طلبُ المالك 2026-09-12: رأسٌ مستقلٌّ تحت المبيعات يجمع الطاولاتِ والمطبخ.
  NavGroupDef('restaurant', 'ادارة المطاعم', PhosphorIconsBold.forkKnife),
  NavGroupDef('purchases', 'المشتريات', PhosphorIconsBold.receipt),
  NavGroupDef('inventory', kInventoryGroupLabel, PhosphorIconsBold.package),
  NavGroupDef('manufacturing', 'ادارة التصنيع', PhosphorIconsBold.factory),
  NavGroupDef('relations', 'العملاء والموردين', PhosphorIconsBold.usersThree),
  NavGroupDef('hr', 'الموارد البشرية', PhosphorIconsBold.identificationBadge),
  // المرحلة هـ / E1 (قرارُ المالك): «المالية والمحاسبة» انقسمت رأسَين —
  // «الإدارة المالية» (السندات والشيكات والخزينة والوردية) و«إدارة الحسابات»
  // (كلُّ شاشات المحاسبة الباقية، ومنها ما كان تحت «اليومية العامة»).
  NavGroupDef('accounting', 'الإدارة المالية', PhosphorIconsBold.wallet),
  // رأسان بأمر المالك 2026-09-20 — تبويباتُ حاوية «الحسابات»
  // صارت شاشاتٍ، والحاويةُ رأساً. والرأسُ هنا يطوي ويبسط
  // ولا ينتقل — `nav_widgets.dart` يربط `onTap` بالطيّ لا بالملاحة.
  // E1 — رأسُ «اليومية العامة» (`journal`) دُمج في «إدارة الحسابات».
  NavGroupDef('accounts', 'إدارة الحسابات', PhosphorIconsBold.bookOpen),
  // S3.1 — بعد «إدارة الحسابات» (65 و66 و35 كانت داخلها).
  NavGroupDef(kPicPosFixedAssetsGroup, _fixedAssetsLabel,
      PhosphorIconsBold.buildings),
  NavGroupDef('reports', 'التقارير', PhosphorIconsBold.chartBar),
  NavGroupDef('system', 'اعداد النظام', PhosphorIconsBold.gear),
];

/// مداخلُ الرأسين الجديدة (لا يراها UralCash أبداً).
const _kDepreciationNavItem = NavItemDef(
  icon: PhosphorIconsBold.arrowDownRight,
  label: 'الإهلاك الدوري',
  permission: PermissionCodes.assetsDepreciation,
  index: 93,
  group: kPicPosFixedAssetsGroup,
);
const _kDisposalsNavItem = NavItemDef(
  icon: PhosphorIconsBold.trash,
  label: 'الاستبعاد والبيع',
  permission: PermissionCodes.assetsManage,
  index: 94,
  group: kPicPosFixedAssetsGroup,
);
const _kRepReportsNavItem = NavItemDef(
  icon: PhosphorIconsBold.chartBar,
  label: 'تقارير المندوبين',
  permission: PermissionCodes.distributionView,
  index: 95,
  group: kPicPosRepsGroup,
);

const _kDeliveryNotesNavItem = NavItemDef(
  icon: PhosphorIconsBold.truck,
  label: 'أذون التسليم',
  permission: PermissionCodes.deliveryNotesView,
  index: 98,
  group: kPicPosRepsGroup,
);

/// ربطُ الشاشات الجديدة بكود صلاحيّتها في `screenPermissionMap`.
const kPicPosGroupsScreenPermissions = <ScreenId, String>{
  ScreenId.fixedAssetsDepreciation: PermissionCodes.assetsDepreciation,
  ScreenId.fixedAssetsDisposals: PermissionCodes.assetsManage,
  ScreenId.repReports: PermissionCodes.distributionView,
  ScreenId.deliveryNotes: PermissionCodes.deliveryNotesView, // P3-ج1
  // S4.1 — مدخلا الإنشاء (فاتورة مبيعات/مشتريات).
  ...kPicPosSalesPurchasesScreenPermissions,
};

/// فهارسُ لا يراها UralCash أبداً (`kPicPosOnlyNavIndexes`).
const kPicPosGroupsOnlyNavIndexes = <int>{
  93, 94, 95, 98,
  ...kPicPosSalesPurchasesOnlyNavIndexes, // S4.1
};

/// ترتيبُ بنود الرأسين (من الفهرس إلى موضعه) — الأصول: الأصل، الإهلاك،
/// الاستبعاد، الفئات، المواقع؛ والمندوبون: الإدارة، التقارير، العمولات.
const _kFixedAssetsOrder = <int>[35, 93, 94, 65, 66];
const _kRepsOrder = <int>[78, 95, 98, 86];

/// يعيد توزيعَ [shared] (تخطيطُ PicPos) على الرأسين الجديدين:
///  • «إدارة المندوبين» في موضع أوّل بنودها (الفهرس 78) أي بعد «المبيعات»؛
///  • «الأصول الثابتة» بعد آخر بنود «إدارة الحسابات».
/// ما عداها يبقى بموضعه وبترتيبه.
List<NavItemDef> picposFixedAssetsRepsNavLayout(List<NavItemDef> sharedIn) {
  // S4.1 — تسمياتُ وترتيبُ المبيعات والمشتريات ومدخلا الإنشاء أولاً؛ و78 تبقى
  // آخرَ بنود المبيعات فيُنقل بعدها كما كان.
  final shared = picposSalesPurchasesNavLayout(sharedIn);
  final byIndex = {
    for (final i in shared) i.index: i,
    93: _kDepreciationNavItem,
    94: _kDisposalsNavItem,
    95: _kRepReportsNavItem,
    98: _kDeliveryNotesNavItem,
  };
  NavItemDef regroup(int index, String group, String section, bool first) {
    final i = byIndex[index]!;
    return NavItemDef(
      icon: i.icon,
      label: i.label,
      permission: i.permission,
      index: i.index,
      section: first ? section : null,
      group: group,
    );
  }

  List<NavItemDef> block(List<int> order, String group, String section) => [
        for (var n = 0; n < order.length; n++)
          if (byIndex.containsKey(order[n]))
            regroup(order[n], group, section, n == 0),
      ];

  final moved = {..._kFixedAssetsOrder, ..._kRepsOrder};
  final rest = [
    for (final i in shared)
      if (!moved.contains(i.index)) i,
  ];

  // موضعُ الرأسَين: أوّلُ بند «إدارة المندوبين» حيث كان الفهرس 78،
  // و«الأصول الثابتة» بعد آخر بند من «إدارة الحسابات».
  final repsAt = shared.indexWhere((i) => i.index == 78);
  final repsBefore = repsAt < 0
      ? rest.length
      : shared.take(repsAt).where((i) => !moved.contains(i.index)).length;
  final lastAccounts = rest.lastIndexWhere((i) => i.group == 'accounts');
  final assetsAt = lastAccounts < 0 ? rest.length : lastAccounts + 1;

  return [
    for (var n = 0; n <= rest.length; n++) ...[
      if (n == repsBefore)
        ...block(_kRepsOrder, kPicPosRepsGroup, _repsLabel),
      if (n == assetsAt)
        ...block(_kFixedAssetsOrder, kPicPosFixedAssetsGroup,
            _fixedAssetsLabel),
      if (n < rest.length) rest[n],
    ],
  ];
}
