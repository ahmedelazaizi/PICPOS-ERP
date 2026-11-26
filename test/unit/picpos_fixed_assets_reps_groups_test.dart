// test/unit/picpos_fixed_assets_reps_groups_test.dart
//
// S3.1 — رأسان مستقلان في الشريط الجانبي نفسه (قرار المالك (ج) في
// `owner_decisions_company_requests.md`، «سايد بار منفصل» = رأس مجموعة لا وحدة):
//
//   ▸ «الأصول الثابتة» (`fixed_assets`): الأصول الثابتة · الإهلاك الدوري ·
//     الاستبعاد والبيع · فئات الأصول · التوزيع والمواقع.
//   ▸ «إدارة المندوبين» (`reps`): إدارة المناديب والتوزيع · تقارير المندوبين ·
//     عمولات المندوبين (تنتقل من «الموارد البشرية»).
//
// ثلاثة معرّفات شاشة جديدة: `fixedAssetsDepreciation` (93) و`fixedAssetsDisposals`
// (94) و`repReports` (95). ومدخلا الإهلاك والاستبعاد يفتحان الشاشة 35 على
// التبويب المعنيّ، وزرّا «أصل جديد» و«ترحيل إهلاك الشهر» يبقيان داخلها.
//
// فرعُ PicPos يُنفَّذ فقط مع:
//   flutter test --dart-define=APP_BRAND=picpos test/unit/picpos_fixed_assets_reps_groups_test.dart
// وفرعُ UralCash (الافتراضي) يبقى بلا تغيير ويُقاس في التشغيل العادي.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/brand.dart';
import 'package:picpos_erp/core/config/business_profile.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/navigation/screen_registry.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/web/web_screen_scope.dart';

import '../helpers/library_source.dart';

const _depr = 93;
const _disposals = 94;
const _repReports = 95;

List<int> _indexesOf(String group) => [
      for (final i in kAllNavItemDefs)
        if (i.group == group) i.index,
    ];

NavItemDef? _itemAt(int index) {
  for (final i in kAllNavItemDefs) {
    if (i.index == index) return i;
  }
  return null;
}

/// ترتيبُ الرؤوس كما يبنيه الشريط: أوّلُ ظهورٍ لكلّ مفتاح.
List<String> _groupOrder() {
  final seen = <String>[];
  for (final i in kAllNavItemDefs) {
    final g = i.group ?? 'other';
    if (!seen.contains(g)) seen.add(g);
  }
  return seen;
}

void main() {
  const picposOnly =
      Brand.isPicPos ? null : 'يشتغل فقط مع --dart-define=APP_BRAND=picpos';

  group('المعرّفات الثلاثة الجديدة (كل العلامات)', () {
    test('الفهارس 93 و94 و95 ومتطابقةٌ بين ScreenId وAppScreen', () {
      expect(ScreenId.fixedAssetsDepreciation.navigationIndex, _depr);
      expect(ScreenId.fixedAssetsDisposals.navigationIndex, _disposals);
      expect(ScreenId.repReports.navigationIndex, _repReports);
      expect(AppScreen.fixedAssetsDepreciation.value, _depr);
      expect(AppScreen.fixedAssetsDisposals.value, _disposals);
      expect(AppScreen.repReports.value, _repReports);
    });

    test('الصلاحيةُ في screenPermissionMap كودٌ قائمٌ لا كودٌ جديد', () {
      expect(screenPermissionMap[ScreenId.fixedAssetsDepreciation],
          'assets_depreciation');
      expect(screenPermissionMap[ScreenId.fixedAssetsDisposals],
          'assets_manage');
      expect(screenPermissionMap[ScreenId.repReports], 'distribution_view');
    });

    test('لكلٍّ ScreenConfig في الفهرس: الإهلاك والاستبعاد على تبويبَيهما',
        () {
      final src = readLibrarySource('lib/app_main_screen.dart');
      String body(String appScreen) {
        final at = src.indexOf('appScreen: AppScreen.$appScreen,');
        expect(at, greaterThan(0), reason: 'لا ScreenConfig لـ$appScreen');
        return src.substring(at, src.indexOf('label:', at));
      }

      expect(body('fixedAssetsDepreciation'),
          contains('FixedAssetsPicposScreen(initialTab: 1)'));
      expect(body('fixedAssetsDisposals'),
          contains('FixedAssetsPicposScreen(initialTab: 2)'));
      expect(body('repReports'), contains('RepReportsPicposScreen('));
    });

    test('مفاتيحُ en.json اليدويّة للنصوص الجديدة', () {
      final en = jsonDecode(File('assets/i18n/en.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(en['إدارة المندوبين'], isA<String>());
      expect(en['تقارير المندوبين'], isA<String>());
    });

    test('الويب: الإهلاك والاستبعاد مشمولان ببانيهما، وتقارير المندوبين مؤجَّلة',
        () {
      expect(kWebScreenIds, contains(ScreenId.fixedAssetsDepreciation));
      expect(kWebScreenIds, contains(ScreenId.fixedAssetsDisposals));
      expect(kWebDeferredScreenIds, contains(ScreenId.repReports));
      expect(kWebScreenIds, isNot(contains(ScreenId.repReports)));
      final reg = File('lib/web/web_screen_registry.dart').readAsStringSync();
      expect(reg, contains('ScreenId.fixedAssetsDepreciation:'));
      expect(reg, contains('ScreenId.fixedAssetsDisposals:'));
    });
  });

  group('PicPos: الرأسان', () {
    test('تعريفا الرأسين بمفتاحيهما الجديدين وتسميتَيهما', () {
      String? label(String key) {
        for (final g in kNavGroupDefs) {
          if (g.key == key) return g.label;
        }
        return null;
      }

      expect(label('fixed_assets'), 'الأصول الثابتة');
      expect(label('reps'), 'إدارة المندوبين');
    });

    test('موضعا الرأسين: إدارة المندوبين بعد المبيعات والأصول بعد الحسابات', () {
      final order = _groupOrder();
      expect(order.indexOf('reps'), order.indexOf('sales') + 1);
      expect(order.indexOf('restaurant'), order.indexOf('reps') + 1);
      expect(order.indexOf('fixed_assets'), order.indexOf('accounts') + 1);
      expect(order.indexOf('reports'), order.indexOf('fixed_assets') + 1);
    });

    test('🔴 «الأصول الثابتة»: خمسةُ بنودٍ بعينها وبترتيبها', () {
      expect(_indexesOf('fixed_assets'), [
        ScreenId.fixedAssets.navigationIndex,
        _depr,
        _disposals,
        ScreenId.assetCategories.navigationIndex,
        ScreenId.assetLocations.navigationIndex,
      ]);
    });

    test('🔴 «إدارة المندوبين»: أربعةُ بنودٍ بعينها وبترتيبها', () {
      // P3-ج1 (قرار المالك: إذن التسليم تحت «إدارة المندوبين»، ردّ الشركة
      // و-1): يُضاف «أذون التسليم» (98) قبل «عمولات المندوبين» (86). الحارس
      // ما زال يثبّت المحتوى والترتيب كلَّهما، لا العدد وحده.
      expect(_indexesOf('reps'), [
        ScreenId.repDistribution.navigationIndex,
        _repReports,
        ScreenId.deliveryNotes.navigationIndex,
        ScreenId.hrCommissions.navigationIndex,
      ]);
    });

    test('🔴 غيابُ البنود المنقولة من مجموعاتها القديمة', () {
      for (final i in [35, 65, 66]) {
        expect(_indexesOf('accounts'), isNot(contains(i)),
            reason: '$i ما زال تحت إدارة الحسابات');
      }
      expect(_indexesOf('sales'), isNot(contains(78)));
      expect(_indexesOf('hr'), isNot(contains(86)));
      // ولم يُمسّ ما بقي: المبيعات والموارد البشرية بحالهما.
      // (61 = الحجوزات: الحجوزات أُلغيت نهائياً (قرار المالك 2026-11)، فحُذف
      // بندُها من القائمة؛ والفهرس 61 لا يُعاد استعماله.)
      // S4.1 (قرار المالك (د) وص2): فاتورة مبيعات (96) · الاستعلام (17) ·
      // الخصومات والعروض (2) · البيع السريع (1) · عروض الأسعار · طلبات البيع ·
      // مرتجع المبيعات. وكانت قبل S4.1: [1, 17, 75, 37, 61, 2, 44].
      expect(_indexesOf('sales'), [96, 17, 2, 1, 75, 37, 44]);
      expect(_indexesOf('sales'), isNot(contains(61)));
      expect(_indexesOf('hr'), [79, 80, 81, 82, 83, 84, 85, 16]);
    });

    test('كلُّ بندٍ مرّةً واحدةً، وأوّلُ كلِّ رأسٍ يحمل قسمَه', () {
      for (final i in [_depr, _disposals, _repReports, 35, 65, 66, 78, 86]) {
        expect(kAllNavItemDefs.where((e) => e.index == i).length, 1,
            reason: 'الفهرس $i غائبٌ أو مكرَّر');
      }
      expect(_itemAt(35)!.section, 'الأصول الثابتة');
      expect(_itemAt(78)!.section, 'إدارة المندوبين');
    });

    test('صلاحيةُ كلّ مدخلٍ جديدٍ تطابق screenPermissionMap', () {
      expect(_itemAt(_depr)!.permission, 'assets_depreciation');
      expect(_itemAt(_disposals)!.permission, 'assets_manage');
      expect(_itemAt(_repReports)!.permission, 'distribution_view');
      for (final e in {
        _depr: ScreenId.fixedAssetsDepreciation,
        _disposals: ScreenId.fixedAssetsDisposals,
        _repReports: ScreenId.repReports,
      }.entries) {
        expect(_itemAt(e.key)!.permission, screenPermissionMap[e.value]);
      }
    });

    test('الجديدةُ ظاهرةٌ في PicPos ومحسوبةٌ PicPos-وحدَها', () {
      for (final i in [_depr, _disposals, _repReports]) {
        expect(navItemVisibleForBrand(i), isTrue);
        expect(kPicPosOnlyNavIndexes, contains(i));
      }
    });

    test('🔴 نطاقُ الشاشات لكلّ ملفّ نشاط: تتبع أمَّها', () {
      for (final profile in BusinessProfile.values) {
        final scope = ScreenRegistry.forProfile(profile);
        expect(scope.contains(ScreenId.fixedAssetsDepreciation),
            scope.contains(ScreenId.fixedAssets),
            reason: 'الإهلاك لا يتبع الأصول في $profile');
        expect(scope.contains(ScreenId.fixedAssetsDisposals),
            scope.contains(ScreenId.fixedAssets),
            reason: 'الاستبعاد لا يتبع الأصول في $profile');
        expect(scope.contains(ScreenId.repReports),
            scope.contains(ScreenId.repDistribution),
            reason: 'تقارير المندوبين لا تتبع إدارة المناديب في $profile');
      }
      // وهي موجودةٌ فعلاً حيث الأمّ موجودة (unified يحمل الأصول والتوزيع).
      final unified = ScreenRegistry.forProfile(BusinessProfile.unified);
      expect(unified, contains(ScreenId.fixedAssetsDepreciation));
      expect(unified, contains(ScreenId.fixedAssetsDisposals));
      expect(unified, contains(ScreenId.repReports));
    });

    test('رأسُ الموارد البشرية ورأسُ التقارير بلا تغيير في التعريف', () {
      String label(String key) =>
          kNavGroupDefs.firstWhere((g) => g.key == key).label;
      expect(label('hr'), 'الموارد البشرية');
      expect(label('accounts'), 'إدارة الحسابات');
      expect(label('sales'), 'المبيعات');
    });
  }, skip: picposOnly);

  group('UralCash: بلا تغيير', () {
    test('لا رأسَ جديد، والبنود في مواضعها القديمة، والجديدةُ غيرُ ظاهرة', () {
      if (Brand.isPicPos) return;
      expect(kNavGroupDefs.where((g) => g.key == 'fixed_assets'), isEmpty);
      expect(kNavGroupDefs.where((g) => g.key == 'reps'), isEmpty);
      expect(_itemAt(78)!.group, 'sales');
      expect(_itemAt(86)!.group, 'hr');
      expect(_itemAt(35)!.group, 'accounting');
      for (final i in [_depr, _disposals, _repReports]) {
        expect(navItemVisibleForBrand(i), isFalse);
        expect(_itemAt(i), isNull);
      }
      for (final profile in BusinessProfile.values) {
        final scope = ScreenRegistry.forProfile(profile);
        expect(scope, isNot(contains(ScreenId.fixedAssetsDepreciation)));
        expect(scope, isNot(contains(ScreenId.fixedAssetsDisposals)));
        expect(scope, isNot(contains(ScreenId.repReports)));
      }
    });
  });
}
