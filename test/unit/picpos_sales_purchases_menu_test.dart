// test/unit/picpos_sales_purchases_menu_test.dart
//
// S4.1 — تسميات قائمتَي المبيعات والمشتريات ومدخلا الإنشاء (طلبات الشركة،
// الملاحظات الإلزامية ص2؛ قرارات المالك (د) في
// `owner_decisions_company_requests.md`).
//
//   ▸ التسميات (PicPos وحدَها): 17 ← «الاستعلام عن فواتير المبيعات»،
//     2 ← «الخصومات والعروض»، 9 ← «الاستعلام عن فواتير المشتريات».
//   ▸ مدخلان جديدان: `salesInvoiceCreate` (96) «فاتورة مبيعات» بـ`sales_create`،
//     و`purchaseInvoiceCreate` (97) «فاتورة مشتريات» بـ`purchases_create`.
//   ▸ ترتيب المبيعات (ص2 ثم اقتراح الخارطة هـ-12): فاتورة مبيعات · الاستعلام
//     عن فواتير المبيعات · الخصومات والعروض · البيع السريع · عروض الأسعار ·
//     طلبات البيع · مرتجع المبيعات. ولا يُضاف «إذن التسليم» الآن (مخطّط 201).
//   ▸ المشتريات: فاتورة مشتريات · الاستعلام عن فواتير المشتريات · أوامر الشراء ·
//     مرتجع المشتريات · المشتريات الخارجية.
//
// فرعُ PicPos يُنفَّذ فقط مع:
//   flutter test --dart-define=APP_BRAND=picpos test/unit/picpos_sales_purchases_menu_test.dart
// والفرعُ الافتراضيُّ UralCash يبقى بلا تغيير ويُقاس في التشغيل العادي.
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

const _salesCreate = 96;
const _purchaseCreate = 97;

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

void main() {
  const picposOnly =
      Brand.isPicPos ? null : 'يشتغل فقط مع --dart-define=APP_BRAND=picpos';

  group('المعرّفان الجديدان (كل العلامات)', () {
    test('الفهرسان 96 و97 ومتطابقان بين ScreenId وAppScreen', () {
      expect(ScreenId.salesInvoiceCreate.navigationIndex, _salesCreate);
      expect(ScreenId.purchaseInvoiceCreate.navigationIndex, _purchaseCreate);
      expect(AppScreen.salesInvoiceCreate.value, _salesCreate);
      expect(AppScreen.purchaseInvoiceCreate.value, _purchaseCreate);
    });

    test('الصلاحيةُ في screenPermissionMap كودٌ قائمٌ لا كودٌ جديد', () {
      expect(screenPermissionMap[ScreenId.salesInvoiceCreate], 'sales_create');
      expect(screenPermissionMap[ScreenId.purchaseInvoiceCreate],
          'purchases_create');
    });

    test('لكلٍّ ScreenConfig في الفهرس يبني صفحةَ الإنشاء', () {
      final src = readLibrarySource('lib/app_main_screen.dart');
      String body(String appScreen) {
        final at = src.indexOf('appScreen: AppScreen.$appScreen,');
        expect(at, greaterThan(0), reason: 'لا ScreenConfig لـ$appScreen');
        return src.substring(at, src.indexOf('label:', at));
      }

      expect(body('salesInvoiceCreate'), contains('SalesInvoiceCreatePage('));
      expect(
          body('purchaseInvoiceCreate'), contains('PurchaseInvoiceCreatePage('));
    });

    test('صفحتا الإنشاء تفتحان النموذج القائم دون ملفات المسار D', () {
      final sales = File('lib/presentation/sales_invoices_picpos/screens/'
              'sales_invoice_create_page.dart')
          .readAsStringSync();
      final purchase = File('lib/presentation/purchases_picpos/screens/'
              'purchase_invoice_create_page.dart')
          .readAsStringSync();
      expect(sales, contains('SalesInvoicesPicposScreen(openCreateOnStart: true'));
      expect(purchase,
          contains('PurchasesPicposScreen(openCreateOnStart: true'));
      // الشاشتان تستدعيان دالتي الفتح القائمتين بعد أول إطار.
      final salesScreen = File('lib/presentation/sales_invoices_picpos/'
              'screens/sales_invoices_picpos_screen.dart')
          .readAsStringSync();
      final purchaseScreen = File('lib/presentation/purchases_picpos/screens/'
              'purchases_picpos_screen.dart')
          .readAsStringSync();
      expect(salesScreen, contains('widget.openCreateOnStart'));
      expect(salesScreen, contains('_createNewInvoice()'));
      expect(purchaseScreen, contains('widget.openCreateOnStart'));
      expect(purchaseScreen, contains('openPicPosInvoiceForm()'));
    });

    test('مفاتيحُ en.json اليدويّة للنصوص الجديدة', () {
      final en = jsonDecode(File('assets/i18n/en.json').readAsStringSync())
          as Map<String, dynamic>;
      for (final k in [
        'الاستعلام عن فواتير المبيعات',
        'الاستعلام عن فواتير المشتريات',
        'الخصومات والعروض',
        'فاتورة مبيعات',
        'فاتورة مشتريات',
      ]) {
        expect(en[k], isA<String>(), reason: 'لا ترجمةَ لـ«$k»');
      }
    });

    test('الويب: المدخلان مشمولان ببانيهما', () {
      expect(kWebScreenIds, contains(ScreenId.salesInvoiceCreate));
      expect(kWebScreenIds, contains(ScreenId.purchaseInvoiceCreate));
      final reg = File('lib/web/web_screen_registry.dart').readAsStringSync();
      expect(reg, contains('ScreenId.salesInvoiceCreate:'));
      expect(reg, contains('ScreenId.purchaseInvoiceCreate:'));
    });
  });

  group('PicPos: التسميات والترتيب', () {
    test('🔴 التسميات الثلاث الجديدة', () {
      expect(_itemAt(17)!.label, 'الاستعلام عن فواتير المبيعات');
      expect(_itemAt(2)!.label, 'الخصومات والعروض');
      expect(_itemAt(9)!.label, 'الاستعلام عن فواتير المشتريات');
      expect(_itemAt(_salesCreate)!.label, 'فاتورة مبيعات');
      expect(_itemAt(_purchaseCreate)!.label, 'فاتورة مشتريات');
    });

    // الحجوزات أُلغيت نهائياً (قرار المالك 2026-11): لا بندَ 61 في آخر القائمة.
    test('🔴 ترتيب «المبيعات» (ص2 ثم الخارطة): بلا الحجوزات (61)', () {
      expect(_indexesOf('sales'), [
        _salesCreate,
        17, // الاستعلام عن فواتير المبيعات
        2, // الخصومات والعروض
        1, // البيع السريع
        75, // عروض الأسعار
        37, // طلبات البيع
        44, // مرتجع المبيعات
      ]);
    });

    test('🔴 ترتيب «المشتريات»', () {
      expect(_indexesOf('purchases'), [_purchaseCreate, 9, 30, 45, 71]);
    });

    test('لا «إذن تسليم» الآن (مخطّط 201 لاحقاً)', () {
      for (final i in kAllNavItemDefs) {
        expect(i.label, isNot(contains('إذن التسليم')));
      }
    });

    test('أوّلُ كلّ قائمةٍ يحمل قسمَها، ولا يحمله البيع السريع بعد الآن', () {
      expect(_itemAt(_salesCreate)!.section, 'المبيعات');
      expect(_itemAt(1)!.section, isNull);
      expect(_itemAt(_purchaseCreate)!.section, 'المشتريات');
      expect(_itemAt(9)!.section, isNull);
    });

    test('ترتيبُ الرؤوس لم يتغيّر', () {
      final order = <String>[];
      for (final i in kAllNavItemDefs) {
        final g = i.group ?? 'other';
        if (!order.contains(g)) order.add(g);
      }
      expect(order.indexOf('reps'), order.indexOf('sales') + 1);
      expect(order.indexOf('purchases'), order.indexOf('restaurant') + 1);
    });

    test('صلاحيةُ كلّ مدخلٍ جديدٍ تطابق screenPermissionMap', () {
      expect(_itemAt(_salesCreate)!.permission, 'sales_create');
      expect(_itemAt(_purchaseCreate)!.permission, 'purchases_create');
      expect(_itemAt(_salesCreate)!.permission,
          screenPermissionMap[ScreenId.salesInvoiceCreate]);
      expect(_itemAt(_purchaseCreate)!.permission,
          screenPermissionMap[ScreenId.purchaseInvoiceCreate]);
      // صلاحيةُ الاستعلامين وبقيةِ البنود لم تتغيّر.
      expect(_itemAt(17)!.permission, 'sales_view');
      expect(_itemAt(9)!.permission, 'purchases_create');
    });

    test('الجديدان ظاهران في PicPos ومحسوبان PicPos-وحدَها', () {
      for (final i in [_salesCreate, _purchaseCreate]) {
        expect(navItemVisibleForBrand(i), isTrue);
        expect(kPicPosOnlyNavIndexes, contains(i));
      }
      // الحجوزات أُلغيت نهائياً (قرار المالك 2026-11): لا مدخلَ للفهرس 61 أصلاً
      // (لا يُعاد استعماله)، فلا معنى لـ«مخفيّ» — الغيابُ هو الحقيقة.
      expect(_itemAt(61), isNull);
    });

    test('🔴 نطاقُ الشاشات لكلّ ملفّ نشاط: كلٌّ يتبع أمَّه', () {
      for (final profile in BusinessProfile.values) {
        final scope = ScreenRegistry.forProfile(profile);
        expect(scope.contains(ScreenId.salesInvoiceCreate),
            scope.contains(ScreenId.salesInvoices),
            reason: 'فاتورة المبيعات لا تتبع الاستعلام في $profile');
        expect(scope.contains(ScreenId.purchaseInvoiceCreate),
            scope.contains(ScreenId.purchases),
            reason: 'فاتورة المشتريات لا تتبع الاستعلام في $profile');
      }
      final unified = ScreenRegistry.forProfile(BusinessProfile.unified);
      expect(unified, contains(ScreenId.salesInvoiceCreate));
      expect(unified, contains(ScreenId.purchaseInvoiceCreate));
      // «عروض الأسعار» تبقى مباشرةً بعد الاستعلام في النطاق.
      final q = unified.indexOf(ScreenId.salesInvoices);
      expect(unified[q + 1], ScreenId.quotations);
    });
  }, skip: picposOnly);

  group('UralCash: بلا تغيير', () {
    test('تسمياتٌ وترتيبٌ كما كانت، والجديدان غيرُ ظاهرَين', () {
      if (Brand.isPicPos) return;
      expect(_itemAt(17)!.label, 'فواتير المبيعات');
      expect(_itemAt(2)!.label, 'العروض');
      expect(_itemAt(9)!.label, 'فواتير المشتريات');
      expect(_indexesOf('sales'), [1, 17, 75, 37, 2, 44, 78]);
      expect(_indexesOf('purchases'), [9, 30, 45, 71]);
      expect(_itemAt(1)!.section, 'المبيعات');
      expect(_itemAt(9)!.section, 'المشتريات');
      for (final i in [_salesCreate, _purchaseCreate]) {
        expect(navItemVisibleForBrand(i), isFalse);
        expect(_itemAt(i), isNull);
      }
      for (final profile in BusinessProfile.values) {
        final scope = ScreenRegistry.forProfile(profile);
        expect(scope, isNot(contains(ScreenId.salesInvoiceCreate)));
        expect(scope, isNot(contains(ScreenId.purchaseInvoiceCreate)));
      }
    });
  });
}
