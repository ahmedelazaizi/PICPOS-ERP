// test/unit/finance_performance_screen_wiring_test.dart
//
// حارسُ توصيل «الأداء المالي» (الفهرس 88) — **المواضعُ الستّة**، على نمط
// `financial_statements_screen_wiring_test.dart`: `ScreenId` · `AppScreen` ·
// `screenPermissionMap` · نطاقُ الملفّات (`ScreenRegistry`) · `ScreenConfig` ·
// مدخلُ القائمة (`kAllNavItemDefs`). والشاشةُ PicPos وحدَها: UralCash لا يراها
// لا في القائمة ولا في النطاق (راجع `brand_isolation_test`).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/business_profile.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/navigation/screen_registry.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/data/providers/nav_items_picpos_finance.dart';

import '../helpers/library_source.dart';

void main() {
  group('الأداء المالي موصولٌ في المواضع الستّة', () {
    test('١) لها معرِّفُ شاشة بالفهرس 88', () {
      expect(ScreenId.financePerformance.navigationIndex, 88);
      expect(ScreenId.fromIndex(88), ScreenId.financePerformance);
    });

    test('٢) و`AppScreen` يحمل نفسَ الرقم', () {
      expect(AppScreen.financePerformance.value,
          ScreenId.financePerformance.navigationIndex);
    });

    test('٣) وصلاحيتُها dashboard_finance_view في `screenPermissionMap`', () {
      expect(screenPermissionMap[ScreenId.financePerformance],
          PermissionCodes.dashboardFinanceView);
      expect(PermissionCodes.dashboardFinanceView, 'dashboard_finance_view');
    });

    test('٤) وتلي لوحةَ التحكم في كلّ نطاقٍ يحملها (PicPos)', () {
      final out = ScreenRegistry.withPicposFinancePerformance([
        ScreenId.pos,
        ScreenId.dashboard,
        ScreenId.products,
      ]);
      expect(out, [
        ScreenId.pos,
        ScreenId.dashboard,
        ScreenId.financePerformance,
        ScreenId.products,
      ]);
      // نطاقٌ بلا لوحة لا يكسبها.
      expect(
          ScreenRegistry.withPicposFinancePerformance([ScreenId.pos]),
          [ScreenId.pos]);
    });

    test('٥) ولها `ScreenConfig` يبني `FinancePerformancePicposScreen`', () {
      final src = readLibrarySource('lib/app_main_screen.dart');
      final block = RegExp(
        r'appScreen: AppScreen\.financePerformance,(.*?)ScreenConfig\(',
        dotAll: true,
      ).firstMatch('$src ScreenConfig(');
      expect(block, isNotNull, reason: 'لا ScreenConfig للشاشة');
      expect(block!.group(1), contains('FinancePerformancePicposScreen'));
    });

    test('٦) ومدخلُ القائمة: تحت رأس الرئيسية بعد اللوحة مباشرةً، وبنفس الكود',
        () {
      final items = kAllNavItemDefs
          .where((n) => n.index == ScreenId.financePerformance.navigationIndex)
          .toList();
      expect(items, hasLength(1));
      final item = items.single;
      expect(item.label, 'الأداء المالي');
      expect(item.group, 'home');
      expect(item.permission, screenPermissionMap[ScreenId.financePerformance],
          reason: 'مدخلُ القائمة وخريطةُ الشاشات يتّفقان على الكود');

      final dashboardAt = kAllNavItemDefs.indexWhere((n) => n.index == 0);
      final financeAt = kAllNavItemDefs.indexOf(item);
      expect(financeAt, dashboardAt + 1,
          reason: 'الترتيبُ المعروضُ يُشتقّ من موضع أوّل مدخلٍ في المجموعة');
    });
  });

  group('PicPos وحدَها (قرارُ المالك Q9)', () {
    test('الفهرسُ 88 في `kPicPosOnlyNavIndexes`', () {
      expect(kPicPosOnlyNavIndexes, contains(88));
      expect(kPicPosFinanceOnlyNavIndexes, {88});
    });

    test('UralCash (العلامةُ الافتراضيّة) لا يُظهر المدخل ولا يضعه في نطاقه', () {
      expect(navItemVisibleForBrand(88), isFalse);
      for (final profile in BusinessProfile.values) {
        expect(ScreenRegistry.forProfile(profile),
            isNot(contains(ScreenId.financePerformance)),
            reason: 'UralCash لا يمرّ من `withPicposFinancePerformance`');
      }
    }, tags: ['default-brand']);

    test('ومصدرُ المدخل ملفٌّ مستقلٌّ (سقفُ حجم auth_providers.dart)', () {
      expect(File('lib/data/providers/nav_items_picpos_finance.dart')
          .existsSync(), isTrue);
      expect(kPicPosFinanceNavItems.single.index, 88);
    });
  });

  test('ورقمُها لا يصطدم برقمٍ آخر', () {
    expect(
        ScreenId.values.where((s) => s.navigationIndex == 88), hasLength(1));
    expect(AppScreen.values.where((s) => s.value == 88), hasLength(1));
  });
}
