// «الأداء المالي» — مدخلُ القائمة وصلاحيّتُه وفهرسُه PicPos وحدَها.
//
// في ملفٍّ مستقلٍّ لأنّ `auth_providers.dart` على سقف حارس الحجم
// (`file_size_ratchet_test`)، وتُنثَر هذه الثوابتُ فيه بالـspread.
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/navigation/screen_id.dart';
import '../../core/permissions/permission_codes.dart';
import 'auth_providers.dart' show NavItemDef;

/// مدخلُ القائمة تحت رأس «Dashboard» (مجموعة `home`) مباشرةً بعد اللوحة.
const kPicPosFinanceNavItems = <NavItemDef>[
  NavItemDef(
    icon: PhosphorIconsBold.chartLineUp,
    label: 'الأداء المالي',
    permission: PermissionCodes.dashboardFinanceView,
    index: 88,
    group: 'home',
  ),
];

/// ربطُ الشاشة بكود صلاحيّتها في `screenPermissionMap`.
const kPicPosFinanceScreenPermissions = <ScreenId, String>{
  ScreenId.financePerformance: PermissionCodes.dashboardFinanceView,
};

/// فهرسٌ لا يراه UralCash أبداً (`kPicPosOnlyNavIndexes`).
const kPicPosFinanceOnlyNavIndexes = <int>{88};
