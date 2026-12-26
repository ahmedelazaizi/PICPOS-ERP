// test/widget/fixed_assets_picpos_screen_test.dart
//
// تركيبُ شاشة «الأصول الثابتة والإهلاك» بهويّة PicPos — خمسةُ تبويباتٍ
// بعرضَين.
//
// ⚠️ **العرضان ليسا احتياطاً.** كلُّ تبويبٍ يحمل صفَّ عدّاداتٍ (‏خمسةً في
// الأوّل وأربعةً في الثاني والرابع) فوقَ جدولٍ من ستّةِ أعمدةٍ إلى ثمانية.
// وقد فاض من قبل ٢٧٤px في `PicPosPageHeader` و١٤٣px في ربط الحسابات — ثمّ
// انهارت شاشةُ التكاليف المحمَّلة كاملةً من `IntrinsicHeight` حول
// `LayoutBuilder`. فالتبويباتُ الخمسةُ تُفتَح كلُّها عند العرضَين.
//
// ⚠️ **ومرساةُ الحساب**: القسطُ الشهريُّ منقولٌ عن `runMonthlyDepreciation`،
// والمتناقصُ فيها **مضاعفٌ** (`2/(n·12)`) لا ٢٠٪ كما يفترض نصُّ التصميم.
// فيُقاس هنا رقمُ القسط نفسُه على أصلٍ معلومِ الأرقام — لو انحرف الحسابان
// لعرضت الشاشةُ رقماً ويُقيَّد غيرُه.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart' as db;
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/fixed_assets_repository.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_report_tabs.dart';
import 'package:picpos_erp/presentation/fixed_assets_picpos/screens/fixed_assets_picpos_screen.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import '../helpers/attachments_test_overrides.dart';

  // ignore: unused_element
final _now = DateTime(2026, 8, 26);

db.FixedAssetData _asset({
  required int id,
  required String code,
  required String name,
  required int categoryId,
  required double cost,
  required double accumulated,
  required double life,
  String method = 'straight_line',
  String status = 'active',
  String? location,
  DateTime? disposalDate,
  double? disposalValue,
}) =>
    db.FixedAssetData(
      id: id,
      code: code,
      name: name,
      categoryId: categoryId,
      location: location,
      purchasePrice: cost,
      purchaseDate: DateTime(2020, 1, 1),
      usefulLifeYears: life,
      salvageValue: 0,
      depreciationMethod: method,
      accumulatedDepreciation: accumulated,
      status: status,
      disposalDate: disposalDate,
      disposalValue: disposalValue,
      createdAt: DateTime(2020, 1, 1),
      rowVersion: 0,
    );

/// ٨٦٬٠٠٠ على ٧ سنواتٍ قسطاً ثابتاً ⇒ ٨٦٠٠٠ ÷ ٨٤ = **١٬٠٢٣٫٨١** شهريّاً.
/// ونسبةُ إهلاكه ٤٦٬٧١٤ ÷ ٨٦٬٠٠٠ = ٥٤٪ ⇒ «نشط».
/// و٣٤٬٠٠٠ بمجمعٍ ٣٠٬١٤٣ ⇒ ٨٩٪ ⇒ «قارب الانتهاء».
final _assets = [
  _asset(
      id: 1,
      code: 'AST-001',
      name: 'ثلاجة عرض 4م',
      categoryId: 10,
      cost: 86000,
      accumulated: 46714,
      life: 7,
      location: 'فرع المعادي'),
  _asset(
      id: 2,
      code: 'AST-004',
      name: 'تكييف 5 حصان',
      categoryId: 10,
      cost: 34000,
      accumulated: 30143,
      life: 7,
      location: 'فرع مدينة نصر'),
  _asset(
      id: 3,
      code: 'AST-007',
      name: 'ماكينة قطع لحوم',
      categoryId: 11,
      cost: 58200,
      accumulated: 49600,
      life: 8,
      status: 'sold',
      disposalDate: DateTime(2026, 6, 15),
      disposalValue: 12400),
];

const _categories = [
  db.AssetCategory(
    id: 10,
    name: 'أجهزة تبريد',
    defaultUsefulLife: 7,
    defaultDepreciationMethod: 'straight_line',
    accountId: 100,
    depreciationAccountId: 200,
    rowVersion: 0,
  ),
  db.AssetCategory(
    id: 11,
    name: 'آلات ومعدات',
    defaultUsefulLife: 8,
    defaultDepreciationMethod: 'declining_balance',
    accountId: 101,
    depreciationAccountId: 201,
    rowVersion: 0,
  ),
];

/// الشاشةُ تقرأ `code` و`name` وحدَهما لبناء «١٢١١ · أجهزة»، وباقي الأعمدة
/// مطلوبةٌ في المولَّد فتُملأ بقيمٍ محايدة.
db.Account _account(int id, String code, String name) => db.Account(
      id: id,
      code: code,
      name: name,
      accountType: 'asset',
      accountNature: 'debit',
      normalBalance: 'debit',
      level: 2,
      balance: 0,
      isSystem: false,
      isActive: true,
      isHiddenFromEntries: false,
      rowVersion: 1,
    );

final _accounts = [
  _account(100, '1211', 'أجهزة'),
  _account(200, '1311', 'مجمع إهلاك أجهزة'),
  _account(101, '1214', 'آلات'),
  _account(201, '1314', 'مجمع إهلاك آلات'),
];

class _FakeAssetsRepo implements IFixedAssetsRepository {
  @override
  Stream<List<db.FixedAssetData>> watchFixedAssets() => Stream.value(_assets);

  @override
  Stream<List<db.AssetCategory>> watchAssetCategories() =>
      Stream.value(_categories);

  @override
  Stream<List<db.AssetDepreciationData>> watchAllDepreciations() =>
      Stream.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

class _FakeAccountingRepo implements IAccountingRepository {
  @override
  Stream<List<db.Account>> watchAllAccounts() => Stream.value(_accounts);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

Future<void> _pump(
  WidgetTester tester,
  double width, {
  /// `assets_depreciation` هو ما يحرس زرَّ ترحيل الإهلاك.
  List<String> perms = const ['assets_view', 'assets_depreciation'],
}) async {
  tester.view.physicalSize = Size(width, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fixedAssetsRepositoryProvider.overrideWithValue(_FakeAssetsRepo()),
        accountingRepositoryProvider.overrideWithValue(_FakeAccountingRepo()),
        currentUserPermissionsProvider.overrideWith((ref) async => perms),
        // v176 / §٨ — بطاقةُ الأصل تُفتَح من هذه الشاشة وتحمل
        // لوحَ مرفقاتٍ يقرأ مستودعاً.
        attachmentsRepositoryProvider
            .overrideWithValue(fakeAttachmentsRepo()),
      ],
      child: const MaterialApp(home: FixedAssetsPicposScreen()),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

/// يفتح التبويبَ بالضغط على عنوانه **داخلَ شريط التبويبات** — لا على أيّ
/// نصٍّ يحمل الاسم، فبعضُ العناوين تتكرّر في الجداول.
Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(
    of: find.byType(PicPosReportTabs),
    matching: find.text(label),
  ));
  // ⚠️ `PicPosReportTabs` ينادي `controller.animateTo(i)` لا `index = i` —
  //    فالانتقالُ بحركةٍ لها زمن. وضخّتان بلا مدّةٍ لا تُقدّمان الزمنَ،
  //    فيبقى محتوى التبويب القديم معروضاً ويمرّ فحصُ «لم ينهر» وهو لم يفتح
  //    شيئاً أصلاً. وهذا ما أخفى أربعةَ إخفاقاتٍ حتّى قِيس المحتوى نفسُه.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  for (final width in [1280.0, 1920.0]) {
    final w = width.toInt();

    // ⚠️ **ثلاثةٌ لا خمسة** منذ 2026-09-19: «الفئات» و«التوزيع والمواقع»
    //    خرجتا إلى شاشتَين بمدخلَين جانبيَّين مستقلَّين بقرار المالك، ولهما
    //    اختبارا تركيبٍ خاصّان بهما.
    testWidgets('التبويباتُ الثلاثةُ كلُّها تُرسَم بلا فيضان عند عرض $w',
        (tester) async {
      await _pump(tester, width);

      expect(find.text('الأصول الثابتة والإهلاك'), findsOneWidget);
      // والخارجتان لا تُرسَمان هنا — وإلّا كان المستخدمُ يقرأ الفئةَ في
      // موضعَين يفترقان عند أوّل تعديل.
      expect(find.text('الفئات'), findsNothing);

      for (final tab in [
        'الأصول',
        'الإهلاك الدوري',
        'الاستبعاد والبيع',
      ]) {
        await _openTab(tester, tab);
        expect(tester.takeException(), isNull,
            reason: 'تبويبُ «$tab» فاض أو انهار عند عرض $w.');
      }
    });

    testWidgets('تبويبُ الأصول — الشريطُ النحيفُ والجدولُ عند عرض $w',
        (tester) async {
      await _pump(tester, width);

      // ⚠️ `findsWidgets` لا `findsOneWidget`: «مجمع الإهلاك» عنوانُ خانةٍ
      //    في الشريط **وعمودٍ في الجدول** معاً، فالتشديدُ على واحدٍ يسقط على
      //    تكرارٍ مشروع.
      //
      // ⚠️ **والخمسةُ صارت شريطاً نحيفاً لا خمسَ بطاقات** (تصميمُ المالك
      //    `(10)`): الصفحةُ للجدول ومرشِّحاتِه، والمؤشّراتُ سطرٌ فوقه.
      for (final label in [
        'الأصول',
        'التكلفة',
        'مجمع الإهلاك',
        'صافي القيمة',
        'قارب عمرها',
      ]) {
        expect(find.text(label), findsWidgets,
            reason: 'العدّادُ «$label» غائبٌ عند $w.');
      }

      expect(find.text('بطاقات الأصول'), findsOneWidget);
      expect(find.textContaining('AST-001'), findsOneWidget);
    });
  }

  // ⚠️ **فحصان لا واحد.** نداءُ `_pump` مرّتين في اختبارٍ واحدٍ لا يعمل:
  //    `ProviderScope` يُعاد استعمالُ عنصره، و`PermissionGuard` يقرأ
  //    `permissionsAsync.value` الذي **يُبقي القيمةَ السابقة** عبر
  //    `copyWithPrevious` أثناء إعادة التحميل — وذلك سلوكٌ مقصودٌ وموثَّقٌ
  //    في الحارس (يمنع ومضةَ الأزرار عند كلّ `invalidate`). فقياسُ المنع
  //    يحتاج شجرةً جديدةً من الصفر.

  testWidgets('المرساة: زرُّ الترحيل يظهر **مع** صلاحية assets_depreciation',
      (tester) async {
    await _pump(tester, 1920);
    expect(find.text('ترحيل إهلاك الشهر'), findsOneWidget,
        reason: 'الزرُّ غائبٌ حتّى مع الصلاحيّة — فنفيُ الفحص التالي '
            'سيقيس نمطَ البحث لا الحارس.');
  });

  testWidgets('🔴 وبلا صلاحية assets_depreciation لا يظهر إطلاقاً',
      (tester) async {
    // ترحيلُ الإهلاك يقيّد قيوداً ويزيد مجمعَ الإهلاك لكلّ أصل — فقراءةُ
    // الشاشة (`assets_view`) لا تكفي له.
    await _pump(tester, 1920, perms: const ['assets_view']);
    expect(find.text('ترحيل إهلاك الشهر'), findsNothing,
        reason: 'زرُّ الترحيل ظهر لمستخدمٍ بلا `assets_depreciation` — '
            'أي أنّ قيوداً محاسبيّةً تُنشَأ بلا صلاحية.');
  });

  testWidgets('«قارب الانتهاء» يُحسب من نسبة الإهلاك لا من التاريخ',
      (tester) async {
    await _pump(tester, 1920);

    // AST-004 مجمعُه ٣٠٬١٤٣ من ٣٤٬٠٠٠ = ٨٩٪ ⇒ فوق حدِّ ٨٥٪.
    expect(find.text('قارب الانتهاء'), findsWidgets,
        reason: 'الأصلُ الذي تجاوز إهلاكُه ٨٥٪ لم يُصنَّف «قارب الانتهاء».');

    // AST-001 مجمعُه ٥٤٪ ⇒ يبقى «قيد الاستخدام». والمرساةُ أنّ الشارتَين
    // تظهران معاً، فلو صُنّف الكلُّ صنفاً واحداً لسقط أحدُ الفحصَين.
    //
    // ⚠️ **«نشط» صارت «قيد الاستخدام»** بنصّ تصميم المالك `(10)`.
    expect(find.text('قيد الاستخدام'), findsWidgets,
        reason: 'الأصلُ دونَ الحدِّ لم يبقَ «قيد الاستخدام» — التصنيفُ يقع '
            'على الكلّ.');
  });

  testWidgets('القسطُ الشهريُّ مطابقٌ لحساب الـDAO لا لنصّ التصميم',
      (tester) async {
    await _pump(tester, 1920);
    await _openTab(tester, 'الإهلاك الدوري');

    // فئةُ «أجهزة تبريد» فيها أصلان قسطاً ثابتاً:
    //   ٨٦٠٠٠ ÷ (٧×١٢) = ١٬٠٢٣٫٨١   و   ٣٤٠٠٠ ÷ (٧×١٢) =   ٤٠٤٫٧٦
    //   المجموع = ١٬٤٢٨٫٥٧
    expect(find.text('1,428.571'), findsWidgets,
        reason: 'قسطُ فئة التبريد لا يطابق `depreciable / (life * 12)` — '
            'راجعْ `_monthlyDepreciation` مقابلَ `runMonthlyDepreciation`.');

    // ولا صفَّ إهلاكٍ لهذا الشهر في التجهيزة ⇒ الحالةُ «بانتظار الترحيل».
    expect(find.text('بانتظار الترحيل'), findsWidgets,
        reason: 'الفئةُ بلا صفِّ فترةٍ يجب أن تُعرَض بانتظار الترحيل.');
  });

  testWidgets('الأصلُ المباعُ يخرج من الأصول ويظهر في الاستبعاد بربحه',
      (tester) async {
    await _pump(tester, 1920);
    await _openTab(tester, 'الاستبعاد والبيع');

    expect(find.textContaining('AST-007'), findsOneWidget,
        reason: 'الأصلُ المباعُ غائبٌ عن تبويب الاستبعاد.');

    // ٥٨٬٢٠٠ − ٤٩٬٦٠٠ = ٨٬٦٠٠ دفتريّة · ثمنُ البيع ١٢٬٤٠٠ ⇒ ربحُ ٣٬٨٠٠.
    expect(find.textContaining('3,800'), findsWidgets,
        reason: 'الربحُ لا يساوي ثمنَ البيع ناقصَ القيمة الدفترية.');
  });

  // «التوزيعُ يجمع الأصولَ النشطةَ حسب الموقع» انتقل إلى
  // `asset_locations_picpos_test.dart` مع الشاشة.
}
