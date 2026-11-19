// test/unit/picpos_bookings_retired_nav_test.dart
//
// S2.1 — «الحجوزات» (الفهرس 61) تُخفى من PicPos بالموضعين معاً: سجلُّ القائمة
// `kPicPosRetiredNavIndexes` ونطاقُ الشاشات `ScreenRegistry.picposRetired`.
// قرارُ المالك: إخفاءٌ وتعطيلٌ أولاً دون حذف جداول.
//
// فرعُ PicPos يُنفَّذ فقط مع:
//   flutter test --dart-define=APP_BRAND=picpos test/unit/picpos_bookings_retired_nav_test.dart
// وفرعُ UralCash (الافتراضي) يبقى بلا تغيير ويُقاس في التشغيل العادي.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/app_config.dart';
import 'package:picpos_erp/core/config/brand.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/navigation/screen_registry.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/data/providers/nav_picpos_retired.dart';
import 'package:picpos_erp/data/providers/screen_access_selectors.dart';

final _bookingsIndex = ScreenId.bookings.navigationIndex;

void main() {
  const picposOnly =
      Brand.isPicPos ? null : 'يشتغل فقط مع --dart-define=APP_BRAND=picpos';

  group('PicPos: الحجوزات متقاعدة', () {
    test('الفهرس 61 في سجلّ التقاعد وغيرُ ظاهر في القائمة', () {
      expect(_bookingsIndex, 61);
      expect(kPicPosRetiredNavIndexes, contains(61));
      expect(navItemVisibleForBrand(61), isFalse);
    });

    test('ScreenId.bookings في picposRetired (الموضعان معاً)', () {
      expect(ScreenRegistry.picposRetired, contains(ScreenId.bookings));
    });

    test('غائبة عن الشاشات المسموحة لكلّ ملفّ نشاط', () {
      for (final profile in BusinessProfile.values) {
        expect(ScreenRegistry.forProfile(profile),
            isNot(contains(ScreenId.bookings)),
            reason: 'الحجوزات ما زالت في نطاق $profile');
      }
    });

    test('الوصولُ بالفهرس المباشر مرفوضٌ حتى لمدير النظام', () {
      for (final profile in BusinessProfile.values) {
        final allowed = selectAllowedScreenIndexes(
          navItems: kAllNavItemDefs,
          permissions: const {},
          bypass: true,
          eInvoicePlatform: null,
          flavorAllowed: ScreenRegistry.forProfile(profile).toSet(),
        );
        expect(allowed, isNot(contains(61)),
            reason: 'الفهرس 61 مسموحٌ في $profile');
      }
    });

    test('زرُّ الحجوزات في البيع السريع مشروطٌ بالنطاق نفسه', () {
      final src = File(
        'lib/presentation/pos_picpos/screens/picpos_pos_screen.dart',
      ).readAsStringSync();
      expect(src, contains('userAllowedScreensProvider'));
      expect(src, contains('ScreenId.bookings.navigationIndex'));
      // وبما أنّ النطاق يُسقطها، فالزرُّ (onBookings == null) غائب.
    });

    test('ولم يُمسّ غيرُها من المتقاعدين', () {
      expect(kPicPosRetiredNavIndexes, {38, 41, 42, 61});
    });
  }, skip: picposOnly);

  group('UralCash: بلا تغيير', () {
    test('الحجوزات ظاهرةٌ ومسموحةٌ في نطاق المطعم', () {
      if (Brand.isPicPos) return;
      expect(navItemVisibleForBrand(61), isTrue);
      expect(ScreenRegistry.forProfile(BusinessProfile.restaurant),
          contains(ScreenId.bookings));
      expect(ScreenRegistry.forProfile(BusinessProfile.unified),
          contains(ScreenId.bookings));
    });
  });
}
