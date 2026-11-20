// S4.1 — تسميات وترتيب قائمتَي «المبيعات» و«المشتريات» في شريط PicPos، ومدخلا
// الإنشاء («فاتورة مبيعات» و«فاتورة مشتريات»).
//
// الأساس: الملاحظات الإلزامية ص2 من طلبات الشركة، وقرارُ المالك (د):
// ترتيبُ ص2 — فاتورة مبيعات · الاستعلام عن فواتير المبيعات · الخصومات والعروض —
// ثم الباقي (البيع السريع · عروض الأسعار · طلبات البيع · مرتجع المبيعات).
// «إذن التسليم» لا يُضاف الآن (مخطّط 201 لاحقاً).
//
// ⚠️ لـPicPos وحدَها: UralCash يبقى بقائمته وتسمياته حرفاً بحرف (المدخلان
// الجديدان ليسا في `_kNavItemDefsShared` ولا في `kPicPosOnlyNavIndexes`
// الأصليّة بل يُحقنان هنا فقط، فلا يراهما UralCash أبداً).
//
// في ملفٍّ مستقلٍّ لأنّ `auth_providers.dart` على سقف حارس الحجم.
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/navigation/screen_id.dart';
import '../../core/permissions/permission_codes.dart';
import 'auth_providers.dart' show NavItemDef;

const _kSalesInvoiceCreateIndex = 96;
const _kPurchaseInvoiceCreateIndex = 97;

const _kSalesInvoiceCreateNavItem = NavItemDef(
  icon: PhosphorIconsBold.filePlus,
  label: 'فاتورة مبيعات',
  permission: PermissionCodes.salesCreate,
  index: _kSalesInvoiceCreateIndex,
  group: 'sales',
);
const _kPurchaseInvoiceCreateNavItem = NavItemDef(
  icon: PhosphorIconsBold.filePlus,
  label: 'فاتورة مشتريات',
  permission: PermissionCodes.purchasesCreate,
  index: _kPurchaseInvoiceCreateIndex,
  group: 'purchases',
);

/// ربطُ الشاشتين الجديدتين بكود صلاحيّتهما في `screenPermissionMap`
/// (كودان قائمان: لا كودَ جديد).
const kPicPosSalesPurchasesScreenPermissions = <ScreenId, String>{
  ScreenId.salesInvoiceCreate: PermissionCodes.salesCreate,
  ScreenId.purchaseInvoiceCreate: PermissionCodes.purchasesCreate,
};

/// فهارسُ لا يراها UralCash أبداً (`kPicPosOnlyNavIndexes`).
const kPicPosSalesPurchasesOnlyNavIndexes = <int>{
  _kSalesInvoiceCreateIndex,
  _kPurchaseInvoiceCreateIndex,
};

/// تسمياتُ PicPos الجديدة لثلاثة مداخل قائمة.
const _kRelabel = <int, String>{
  17: 'الاستعلام عن فواتير المبيعات',
  2: 'الخصومات والعروض',
  9: 'الاستعلام عن فواتير المشتريات',
};

/// ترتيبُ «المبيعات» (من الفهرس إلى موضعه). `61` (الحجوزات) مخفيّةٌ بالتقاعد
/// (S2.1) وتبقى في الآخر. و`78` تنتقل إلى «إدارة المندوبين» (S3.1) فلا تُذكر.
const _kSalesOrder = <int>[
  _kSalesInvoiceCreateIndex,
  17,
  2,
  1,
  75,
  37,
  44,
  61,
];

/// ترتيبُ «المشتريات».
const _kPurchasesOrder = <int>[_kPurchaseInvoiceCreateIndex, 9, 30, 45, 71];

/// يعيد تسميةَ المداخل الثلاثة ويحقن مدخلَي الإنشاء ويعيد ترتيبَ المجموعتين
/// داخل [shared] (تخطيطُ PicPos). كلُّ مجموعةٍ تُوضَع في موضع أوّل بنودها
/// الأصليّ، ويحمل أوّلُ بندٍ فيها عنوانَ القسم. ما لم يُذكر في الترتيب يبقى
/// في موضعه بعد الترتيب (فبندٌ جديدٌ في المجموعة لا يسقط صامتاً).
List<NavItemDef> picposSalesPurchasesNavLayout(List<NavItemDef> shared) {
  final byIndex = {
    for (final i in shared) i.index: i,
    _kSalesInvoiceCreateIndex: _kSalesInvoiceCreateNavItem,
    _kPurchaseInvoiceCreateIndex: _kPurchaseInvoiceCreateNavItem,
  };

  List<NavItemDef> ordered(List<int> order, String group) {
    final ids = [...order];
    // بنودُ المجموعة غيرُ المذكورة تلحق بالآخر بترتيبها الأصليّ.
    for (final i in shared) {
      if (i.group == group && !ids.contains(i.index)) ids.add(i.index);
    }
    // ما نُقل إلى مجموعةٍ أخرى (مثل 78) لا يعود إلى هنا.
    final inGroup = [
      for (final id in ids) ?byIndex[id],
    ].where((i) => i.group == group).toList();
    final section = shared
        .firstWhere((i) => i.group == group && i.section != null,
            orElse: () => inGroup.first)
        .section;
    return [
      for (var n = 0; n < inGroup.length; n++)
        NavItemDef(
          icon: inGroup[n].icon,
          label: _kRelabel[inGroup[n].index] ?? inGroup[n].label,
          permission: inGroup[n].permission,
          index: inGroup[n].index,
          section: n == 0 ? section : null,
          group: group,
        ),
    ];
  }

  final sales = ordered(_kSalesOrder, 'sales');
  final purchases = ordered(_kPurchasesOrder, 'purchases');

  final out = <NavItemDef>[];
  var salesDone = false;
  var purchasesDone = false;
  for (final i in shared) {
    if (i.group == 'sales') {
      if (!salesDone) {
        out.addAll(sales);
        salesDone = true;
      }
    } else if (i.group == 'purchases') {
      if (!purchasesDone) {
        out.addAll(purchases);
        purchasesDone = true;
      }
    } else {
      out.add(i);
    }
  }
  return out;
}
