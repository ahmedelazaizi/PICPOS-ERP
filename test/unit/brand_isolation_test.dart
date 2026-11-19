// ═══════════════════════════════════════════════════════════════════════════
// Brand — عزل الهوية والبيانات بين المنتجات المستقلة
// ═══════════════════════════════════════════════════════════════════════════
//
// الاختبارات دي بتتنفّذ من غير `--dart-define=APP_BRAND`, يعني على العلامة
// الافتراضية `uralcash`. الغرض الأساسي منها **مش** اختبار PicPos — ده
// اختبار انحدار على UralCash:
//
//   أسماء ملفات الداتابيز الـ ٧ لازم تفضل حرف بحرف زي ما كانت قبل إدخال
//   طبقة العلامات. أي تغيير في السلاسل دي معناه إن كل تركيب قائم عند عميل
//   هيدوّر على ملف مش موجود ويبدأ بداتابيز فاضية — فقد بيانات صامت.
//
// السلاسل المتوقعة اتاخدت من `getDatabaseFileName()` قبل الـ refactor.
// ═══════════════════════════════════════════════════════════════════════════

@Tags(['default-brand'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/app_config.dart';
import 'package:picpos_erp/core/config/brand.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/data/providers/nav_picpos_retired.dart';

void main() {
  group('Brand — العلامة الافتراضية', () {
    test('البناء من غير APP_BRAND بيقع على uralcash', () {
      expect(Brand.id, 'uralcash');
      expect(Brand.isUralCash, isTrue);
      expect(Brand.isPicPos, isFalse);
      expect(Brand.isKnown, isTrue);
    });

    test('الأسماء والأصول والمسارات بتاعت UralCash ما اتغيرتش', () {
      expect(Brand.name, 'UralCash');
      expect(Brand.nameAr, 'يورال كاش');
      expect(Brand.logoAsset, 'logo.PNG');
      expect(Brand.dbPrefix, 'uralcash');
      expect(Brand.dataFolderName, 'UralCash');
      // افتراضي PostgreSQL للتنصيبات الجديدة — لو اتغيّر، معالج تنصيب جديد
      // هيجهّز قاعدة باسم مختلف عن كل التركيبات القائمة.
      expect(Brand.pgIdentifier, 'uralcash');
      expect(Brand.backupFolderName, 'UralCash_Backups');
      expect(Brand.documentCompanyFallback, 'UralCash Market');
    });

    test('assertKnownBrand ما بترميش على علامة معروفة', () {
      expect(Brand.assertKnownBrand, returnsNormally);
    });

    test('UralCash ما بيدّعيش نطاق منتج — البروفايل لسه بييجي من الـ flavor', () {
      // `Brand.defaultProfileCode` اتضاف عشان PicPos يقلع `lite`. UralCash
      // لازم يسيبها فاضية عشان `AppConfig._resolveInitialProfile` يرجع
      // لخريطة `defaultProfileForFlavor` القديمة — أي قيمة هنا معناها إن
      // UralCash فجأة بيقلع بنطاق شاشات أضيق عند كل عميل قائم.
      expect(Brand.defaultProfileCode, isEmpty);
      expect(AppConfig.profile, BusinessProfile.unified);
    });

    test('الثيم — UralCash لسه على لغة تصميمه، مش تصميم PicPos', () {
      // الـ٣٠ شاشة مشتركة بين المنتجين وشكلها كله بييجي من `ThemeData`
      // واحدة، فالفرع في `AppTheme` هو الحاجة الوحيدة اللي بتفصل شكل
      // المنتجين. لو الحارس ده وقع يبقى كل عميل UralCash قايم اتغيّر شكل
      // برنامجه.
      //
      // بنتحقق من الفرع مش من `ThemeData` نفسها: بناؤها بيستدعي
      // `GoogleFonts` لأوزان (Cairo-Bold وغيره) مش مضمّنة في الـ assets،
      // فبيرمي في بيئة الاختبار. وقيم UralCash اتنقلت حرفياً جوّه
      // `_uralCashLightTheme` من غير تغيير سطر واحد.
      expect(AppTheme.designLanguage, 'uralcash');
    });
  });

  group('الأسماء الظاهرة — انحدار', () {
    // السلاسل الحرفية زي ما كانت مكتوبة في app_flavor.dart قبل ربطها بـ
    // Brand. الاشتقاق لازم يدّي نفس الناتج بالظبط لـ UralCash.
    const expectedEn = <AppFlavor, String>{
      AppFlavor.unified: 'UralCash',
      AppFlavor.restaurant: 'UralCash Restaurant',
      AppFlavor.cafe: 'UralCash Cafe',
      AppFlavor.supermarket: 'UralCash Market',
      AppFlavor.supermarketPro: 'UralCash Market Pro',
      AppFlavor.supermarketPlus: 'UralCash Market Plus',
      AppFlavor.commercial: 'UralCash Commercial',
    };

    const expectedAr = <AppFlavor, String>{
      AppFlavor.unified: 'يورال كاش',
      AppFlavor.restaurant: 'يورال كاش - المطاعم',
      AppFlavor.cafe: 'يورال كاش - الكافيهات',
      AppFlavor.supermarket: 'يورال كاش - السوبرماركت',
      AppFlavor.supermarketPro: 'يورال كاش - السوبرماركت برو',
      AppFlavor.supermarketPlus: 'يورال كاش - السوبرماركت بلس',
      AppFlavor.commercial: 'يورال كاش - التجاري',
    };

    test('الاسم الإنجليزي لكل flavor ما اتغيرش', () {
      for (final e in expectedEn.entries) {
        expect(e.key.appName, e.value);
      }
      expect(expectedEn.keys.toSet(), AppFlavor.values.toSet());
    });

    test('الاسم العربي لكل flavor ما اتغيرش', () {
      for (final e in expectedAr.entries) {
        expect(e.key.appNameAr, e.value);
      }
      expect(expectedAr.keys.toSet(), AppFlavor.values.toSet());
    });

    test('AppConfig بيعرض اسم الـ flavor الحالي', () {
      expect(AppConfig.appName, expectedEn[AppConfig.flavor]);
      expect(AppConfig.appNameAr, expectedAr[AppConfig.flavor]);
    });
  });

  group('عزل ملف الداتابيز — انحدار حرج', () {
    // كل flavor واسم ملفه الحرفي قبل الـ refactor. القايمة دي عقد مع كل
    // تركيب قائم — متعدّلهاش إلا مع ترحيل مقصود ينقل الملف القديم.
    const expected = <AppFlavor, String>{
      AppFlavor.unified: 'uralcash_unified.db',
      AppFlavor.restaurant: 'uralcash_restaurant.db',
      AppFlavor.cafe: 'uralcash_cafe.db',
      AppFlavor.supermarket: 'uralcash_supermarket.db',
      AppFlavor.supermarketPro: 'uralcash_supermarket_pro.db',
      AppFlavor.supermarketPlus: 'uralcash_supermarket_plus.db',
      AppFlavor.commercial: 'uralcash_commercial.db',
    };

    test('كل flavor لسه بيدّي نفس اسم الملف بالظبط', () {
      for (final entry in expected.entries) {
        expect(
          databaseFileNameFor(entry.key),
          entry.value,
          reason: 'تغيير اسم ملف ${entry.key} = فقد بيانات عند العملاء',
        );
      }
    });

    test('القايمة بتغطي كل flavor — flavor جديد لازم ياخد قرار صريح', () {
      expect(expected.keys.toSet(), AppFlavor.values.toSet());
    });

    test('الدالة الحية بتوافق الـ flavor الحالي', () {
      expect(getDatabaseFileName(), expected[AppConfig.flavor]);
    });

    test('كل الأسماء فريدة — منتجان ما بيشاركوش ملف', () {
      expect(expected.values.toSet(), hasLength(expected.length));
    });
  });

  group('سياجُ العلامة لا يمسّ UralCash', () {
    // ⚠️ `kAllNavItemDefs` ملاحةٌ **مشتركة**، فكلُّ إخفاءٍ خاصٍّ بـPicPos
    // لا بدّ أن يُسيَّج بـ`Brand.isPicPos` — وإلّا اختفى عن UralCash أيضاً.
    //
    // ✅ وحاويةُ «الحسابات» حُذفت 2026-09-20 فلم يبقَ ما يُخفى عندها
    // سوى التقاعد — وهو فرعُ PicPos وحدَه.
    test('المداخلُ المتقاعدةُ في PicPos باقيةٌ ظاهرةً هنا', () {
      for (final retired in kPicPosRetiredNavIndexes) {
        expect(navItemVisibleForBrand(retired), isTrue,
            reason: 'المدخلُ $retired اختفى عن UralCash — سياجُ العلامة مرفوع');
      }
    });

    test('يبقي المدخل الموحد ويخفي مدخلي PicPos المنفصلين', () {
      expect(navItemVisibleForBrand(ScreenId.parties.navigationIndex), isTrue);
      expect(navItemVisibleForBrand(ScreenId.customers.navigationIndex), isFalse);
      expect(navItemVisibleForBrand(ScreenId.suppliers.navigationIndex), isFalse);
    });

    test('والطيُّ فارغٌ فلا يُخفي شيئاً عن أيّ علامة', () {
      expect(kPicPosFoldedIntoAccountingHub, isEmpty);
      for (final folded in kPicPosFoldedIntoAccountingHub) {
        expect(navItemVisibleForBrand(folded), isTrue);
      }
    });

    // E-fix ٣ — فصلُ المرحلة هـ («الإدارة المالية» / «إدارة الحسابات»)
    // لـPicPos وحدَه: UralCash على رؤوسه قبل `2aa66285` حرفاً بحرف.
    test('رؤوسُ المالية في UralCash كما كانت قبل المرحلة هـ', () {
      final labels = {for (final g in kNavGroupDefs) g.key: g.label};
      expect(labels['accounting'], 'المالية والمحاسبة');
      expect(labels['accounts'], 'الحسابات');
      expect(labels['journal'], 'اليومية العامة');
      expect(labels.values, isNot(contains('الإدارة المالية')));
      expect(labels.values, isNot(contains('إدارة الحسابات')));
      List<int> of(String g) =>
          [for (final i in kAllNavItemDefs) if (i.group == g) i.index];
      expect(of('accounting'),
          [68, 69, 34, 67, 65, 66, 70, 10, 56, 35, 22, 28, 26]);
      expect(of('accounts'), [27, 33, 36, 73]);
      expect(of('journal'), [32, 74, 53]);
    });

    // E-fix ٤ب — «التوزيع» القديمة (٢٤) تُخفى في PicPos وحدَه.
    test('«التوزيع» القديمة ظاهرةٌ هنا، و«إدارة المناديب» لا', () {
      expect(navItemVisibleForBrand(ScreenId.distribution.navigationIndex),
          isTrue);
      expect(navItemVisibleForBrand(ScreenId.repDistribution.navigationIndex),
          isFalse);
    });
  });
}
