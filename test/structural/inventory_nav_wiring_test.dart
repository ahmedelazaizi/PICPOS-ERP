// «المخزون والمستودعات» (P3) — الأسماءُ والترتيبُ وفهارسُ PicPos وحدَها موصولةٌ
// في كلّ موضع: ScreenId · AppScreen · خريطة الصلاحيّات · المداخل · النطاق ·
// ScreenConfig · نطاق الويب · كلماتُ البحث · شاشاتُ الإدارة الرئيسيّة.
//
// الأرقامُ: 88 = «الأداء المالي» (شاشة مالية سبقتنا)، فالجديدُ 89..92:
//   89 سند إخراج · 90 بطاقة الصنف · 91 إدارة المستودعات والمواقع · 92 بطاقة المستودع،
//   و99 قوائم الأسعار (203، ب3).
//
// يُقاس نطاقُ PicPos الفعليّ دائماً (علامةٌ واحدة بلا مفتاح بناء).
import 'package:flutter_test/flutter_test.dart';

import '../helpers/library_source.dart';
import 'package:picpos_erp/core/config/business_profile.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/navigation/screen_registry.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/data/providers/nav_inventory_items.dart';
import 'package:picpos_erp/domain/models/nav_search.dart';
import 'package:picpos_erp/presentation/shell/screen_breadcrumbs.dart';
import 'package:picpos_erp/web/web_screen_scope.dart';

void main() {
  const newScreens = {
    ScreenId.inventoryIssueBond: (
      89,
      AppScreen.inventoryIssueBond,
      'سند إخراج',
    ),
    ScreenId.itemCard: (90, AppScreen.itemCard, 'بطاقة الصنف'),
    ScreenId.warehousesLocations: (
      91,
      AppScreen.warehousesLocations,
      'المستودعات',
    ),
    ScreenId.warehouseCard: (92, AppScreen.warehouseCard, 'بطاقة المستودع'),
    ScreenId.priceLists: (99, AppScreen.priceLists, 'قوائم الأسعار'),
  };

  NavItemDef item(int index) =>
      kAllNavItemDefs.singleWhere((n) => n.index == index);

  test('الأرقامُ حرّةٌ بعد 88 ومتطابقةٌ بين ScreenId وAppScreen', () {
    expect(ScreenId.financePerformance.navigationIndex, 88);
    for (final e in newScreens.entries) {
      expect(e.key.navigationIndex, e.value.$1);
      expect(e.value.$2.value, e.key.navigationIndex);
      expect(ScreenId.fromIndex(e.value.$1), e.key);
    }
    // (ieldAudit/cycleCounting share 42 on purpose; ours are never shared.)
    for (final e in newScreens.entries) {
      expect(ScreenId.values.where((s) => s.navigationIndex == e.value.$1), [
        e.key,
      ]);
    }
  });

  test('اسمُ المجموعة الجديد والقديمُ زال من القائمة', () {
    expect(kInventoryGroupLabel, 'المخزون والمستودعات');
    final group = kNavGroupDefs.where((g) => g.key == 'inventory');
    expect(group, isNotEmpty);
    for (final g in group) {
      expect(g.label, 'المخزون والمستودعات');
    }
    expect(item(4).section, 'المخزون والمستودعات');
    for (final n in kAllNavItemDefs) {
      expect(n.section, isNot('الاصناف والمخزون'));
    }
  });

  test('الأسماءُ بعد التعديل: 8 أرصدة المخزون · 19 سند إدخال', () {
    // قبل التعديل: 8 «المخزون» و19 «أرصدة المخزون» (وهو يفتح نموذجَ السند).
    expect(item(8).label, 'أرصدة المخزون');
    expect(item(19).label, 'سند إدخال');
    expect(item(20).label, 'سند تحويل اصناف');
    expect(item(29).label, 'حركة المخزون');
    for (final e in newScreens.entries) {
      expect(item(e.value.$1).label, e.value.$3);
      expect(resolveScreenPath(e.value.$1)?.label, e.value.$3);
    }
  });

  test(
    'ترتيبُ المجموعة، و«سند إخراج» تحت «سند إدخال» مباشرةً بأيقونةٍ مميّزة',
    () {
      final order = [
        for (final n in kAllNavItemDefs)
          if (n.group == 'inventory') n.index,
      ];
      expect(order, [4, 5, 99, 90, 8, 19, 89, 20, 29, 91, 92, 38, 41, 42]);
      expect(order.indexOf(89), order.indexOf(19) + 1);
      final icons = [
        for (final n in kAllNavItemDefs)
          if (n.group == 'inventory') n.icon,
      ];
      expect(icons.toSet().length, icons.length, reason: 'icons are distinct');
      expect(item(89).icon, isNot(item(19).icon));
    },
  );

  test(
    'الصلاحيّاتُ: نفسُها في المدخل والخريطة، وتعيد استعمال الأكواد القائمة',
    () {
      const expected = {
        ScreenId.inventoryIssueBond: PermissionCodes.inventoryEdit,
        ScreenId.itemCard: PermissionCodes.inventoryView,
        ScreenId.warehousesLocations: PermissionCodes.warehousesView,
        ScreenId.warehouseCard: PermissionCodes.warehousesView,
        ScreenId.priceLists: PermissionCodes.priceListsManage,
      };
      for (final e in expected.entries) {
        expect(screenPermissionMap[e.key], e.value);
        expect(item(e.key.navigationIndex).permission, e.value);
      }
      expect(screenPermissionMap[ScreenId.inventory], 'inventory_view');
      expect(screenPermissionMap[ScreenId.inventoryBonds], 'inventory_view');
      expect(screenPermissionMap[ScreenId.stockTransfer], 'inventory_transfer');
      expect(screenPermissionMap[ScreenId.products], 'products_add');
      expect(kInventoryScreenPermissions.keys, containsAll(expected.keys));
    },
  );

  test('89..92 ظاهرةٌ في نطاق PicPos', () {
    for (final id in newScreens.keys) {
      final index = id.navigationIndex;
      expect(kPicPosOnlyNavIndexes, contains(index));
      expect(kInventoryPicPosOnlyNavIndexes, contains(index));
      final registry = ScreenRegistry.forProfile(BusinessProfile.unified);
      expect(navItemVisibleForBrand(index), isTrue);
      expect(registry, contains(id));
    }
    // الأسماءُ القديمةُ المتغيّرة تبقى ظاهرةً.
    for (final index in [8, 19, 20, 29]) {
      expect(navItemVisibleForBrand(index), isTrue);
    }
  });

  test('في نطاق PicPos: «سند إخراج» تلي «سند إدخال» والبطاقتان في مواضعها', () {
    final list = ScreenRegistry.withPicposInventoryScreens([
      ScreenId.dashboard,
      ScreenId.products,
      ScreenId.inventory,
      ScreenId.inventoryBonds,
      ScreenId.stockTransfer,
      ScreenId.reports,
    ]);
    expect(list, [
      ScreenId.dashboard,
      ScreenId.products,
      ScreenId.priceLists,
      ScreenId.inventory,
      ScreenId.itemCard,
      ScreenId.inventoryBonds,
      ScreenId.inventoryIssueBond,
      ScreenId.stockTransfer,
      ScreenId.warehousesLocations,
      ScreenId.warehouseCard,
      ScreenId.reports,
    ]);
    // نطاقٌ بلا الشاشة الأمّ لا يكسب شاشاتِها.
    expect(ScreenRegistry.withPicposInventoryScreens([ScreenId.dashboard]), [
      ScreenId.dashboard,
    ]);
  });

  test('ScreenConfig حقيقيّةٌ لكلّ شاشة، ونطاقُ الويب، وكلماتُ البحث', () {
    final src = readLibrarySource('lib/app_main_screen.dart');
    for (final (screen, widget) in [
      ('inventoryIssueBond', 'InventoryBondsPicposScreen(isIssue: true)'),
      ('itemCard', 'ItemCardPicposScreen()'),
      ('warehousesLocations', 'WarehousesLocationsPicposScreen()'),
      ('warehouseCard', 'WarehouseCardPicposScreen()'),
      ('priceLists', 'PriceListsPicPosScreen()'),
    ]) {
      expect(src, contains('appScreen: AppScreen.$screen,'));
      expect(src, contains('const $widget'));
    }
    for (final id in newScreens.keys) {
      expect(kWebDeferredScreenIds, contains(id));
      expect(kWebScreenIds, isNot(contains(id)));
      expect(kNavSearchKeywords[id.navigationIndex], isNotEmpty);
    }
    expect(kNavSearchKeywords[8], contains('أرصدة'));
    expect(kNavSearchKeywords[19], contains('إدخال'));
  });
}
