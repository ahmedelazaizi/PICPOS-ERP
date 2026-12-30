// «ت5 وت8» في الواجهة: المكتبة، والرسم، والمقارنة، ومسار التفاصيل، على منفّذ
// وهمي بأرقام الصورة. المحرك والخادم الحقيقيان في `report_library_cases.dart`.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/reports_center/library/report_library_controller.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_controller.dart';

import '../../helpers/real_cairo_font.dart';
import '../../helpers/reports_center_fixture.dart';
import '../../helpers/reports_center_workspace_fixture.dart';

void main() {
  // العناصرُ المحاسبيّة هنا من «الكاملة»؛ والافتراضيُّ في الاختبارات «لايت».
  EffectiveEdition.debugOverride = 'full';
  setUp(() => EffectiveEdition.debugOverride = 'full');
  tearDown(() => EffectiveEdition.debugOverride = null);
  setUpAll(loadRealCairoFont);

  late MockupLedgerEngine engine;
  late MemoryLibraryStore store;
  late MockupDocuments documents;
  late ReportsCenterController center;
  late ReportLibraryController library;

  void create({MemoryLibraryStore? using}) {
    engine = MockupLedgerEngine();
    store = using ?? MemoryLibraryStore();
    documents = MockupDocuments();
    center = reportsController(engine: engine);
    library = ReportLibraryController(store: store, center: center);
  }

  setUp(create);
  tearDown(() {
    library.dispose();
    center.dispose();
  });

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  Future<void> show(
    WidgetTester tester, {
    String report = 'sales_main',
    Size size = const Size(1366, 768),
    bool dark = false,
  }) async {
    await library.load();
    center.open(report);
    await pumpWorkspace(tester, library,
        documents: documents, size: size, dark: dark);
    await tap(tester, key('report_run'));
  }

  Future<void> choose(WidgetTester tester, String menu, String option) async {
    await tap(tester, key(menu));
    await tap(tester, find.widgetWithText(MenuItemButton, option));
  }

  String total(WidgetTester tester) => [
        for (final t in tester.widgetList<Text>(find.descendant(
            of: key('report_chart_total'), matching: find.byType(Text))))
          t.data,
      ].join(' ');

  group('مسار التفاصيل', () {
    testWidgets('الشركة ← إربد ← الخليج ← 100457، والعودة كما تُرك',
        (tester) async {
      await show(tester);
      center.setPageSize(3);
      await tester.pumpAndSettle();
      center.goToPage(2);
      await tester.pumpAndSettle();
      final filters = center.current!.applied;

      await tap(tester, key('report_view_drill'));
      expect(find.text('الإجمالي  9,271.550'), findsOneWidget);
      await tap(tester, find.text('إربد'));
      expect(find.text('إربد  3,172.550'), findsOneWidget);
      await tap(tester, find.text('مؤسسة الخليج'));
      expect(find.text('مؤسسة الخليج  877.400'), findsOneWidget);
      expect(engine.requests.last.filters, {'branch': 2, 'customer': 12});

      await tap(tester, find.text('100457'));
      expect(documents.opened, [('sales_main', 100457)]);
      expect(find.text('ورق طباعة A4 (P-100)'), findsOneWidget);
      expect(find.text('ضريبة المخرجات'), findsOneWidget);
      await tap(tester, find.text('عودة إلى التقرير'));
      expect(find.text('مؤسسة الخليج  877.400'), findsOneWidget);

      final queries = engine.requests.length;
      await tap(tester, key('report_crumb_1'));
      expect(find.text('شركة الرائد'), findsOneWidget);
      expect(find.text('مؤسسة الخليج  877.400'), findsNothing);
      await tap(tester, key('report_view_table'));
      expect(engine.requests, hasLength(queries),
          reason: 'العودة لا تستعلم من جديد');
      expect(find.text('الصفحة 2 من 3'), findsOneWidget);
      expect(center.current!.applied, filters);
    });

    testWidgets('المستند من الجدول: الإغلاق يبقي الصفحة والفرز',
        (tester) async {
      await show(tester);
      center
        ..setPageSize(3)
        ..toggleSort('sales_total');
      await tester.pumpAndSettle();
      center.goToPage(2);
      await tester.pumpAndSettle();
      final queries = engine.requests.length;
      final number = engine.invoices.map((r) => r['document']).firstWhere(
          (n) => find.text('$n').evaluate().isNotEmpty);
      await tap(tester, find.text('$number'));
      expect(key('report_document'), findsOneWidget);
      await tap(tester, find.text('عودة إلى التقرير'));
      expect(find.text('الصفحة 2 من 3'), findsOneWidget);
      expect(engine.requests, hasLength(queries));
    });

    testWidgets('فشل المستوى: رسالة وإعادة، بلا رقم', (tester) async {
      await show(tester);
      engine.before = (r) async =>
          r.groupBy == null ? null : throw StateError('انقطع');
      await tap(tester, key('report_view_drill'));
      expect(find.textContaining('تعذر تنفيذ التقرير'), findsOneWidget);
      expect(find.textContaining('انقطع'), findsNothing);
      engine.before = null;
      await tap(tester, key('report_analysis_retry'));
      expect(find.text('الإجمالي  9,271.550'), findsOneWidget);
    });
  });

  group('الرسم والمقارنة', () {
    testWidgets('مجموع الرسم إجمالي الجدول، والشريط يفتح تفاصيله',
        (tester) async {
      await show(tester);
      await tap(tester, key('report_view_chart'));
      expect(total(tester), 'المجموع 9,271.550 JOD');
      expect(find.text('4,483.300'), findsOneWidget);
      final queries = engine.requests.length;

      await choose(tester, 'report_chart_measure', 'الضريبة');
      expect(total(tester), 'المجموع 606.550 JOD');
      await tap(tester, key('report_view_table'));
      await tap(tester, key('report_view_chart'));
      expect(engine.requests, hasLength(queries),
          reason: 'المقياس والتبديل من النتيجة نفسها');

      await tap(tester, key('report_bar_2'));
      expect(center.current!.viewId, 'drill');
      expect(find.text('إربد  3,172.550'), findsOneWidget);
      expect(engine.requests.last.filters, {'branch': 2});
    });

    testWidgets('رسم الأيام يُظهر كل يوم في الفترة', (tester) async {
      await show(tester);
      await tap(tester, key('report_view_chart'));
      await choose(tester, 'report_chart_by', 'التاريخ');
      expect(total(tester), 'المجموع 9,271.550 JOD');
      expect(key('report_column_bar_2026-12-01'), findsOneWidget);
      expect(key('report_column_bar_2026-12-27'), findsOneWidget);
      expect(
          tester.getSize(key('report_column_bar_2026-12-26')).height,
          greaterThan(
              tester.getSize(key('report_column_bar_2026-12-24')).height));
    });

    testWidgets('بيانات تغيرت بعد الجدول: تنبيه، والتحديث يوحّدهما',
        (tester) async {
      await show(tester);
      engine.invoices.removeLast();
      await tap(tester, key('report_view_chart'));
      expect(find.textContaining('تغيرت البيانات بعد عرض الجدول'),
          findsOneWidget);
      await tap(tester, key('report_chart_refresh'));
      expect(find.textContaining('تغيرت البيانات بعد عرض الجدول'), findsNothing);
      expect(total(tester), 'المجموع 8,848.900 JOD');
      expect(find.text('8,848.900 JOD'), findsOneWidget, reason: 'المؤشر');
    });

    testWidgets('مقارنة الفترتين، ثم الفروع بفرع مرجعي', (tester) async {
      await show(tester);
      await tap(tester, key('report_view_comparison'));
      Finder cell(String text) => find.descendant(
          of: key('report_comparison_table'), matching: find.text(text));
      expect(cell('2,241.650'), findsOneWidget, reason: 'المرجعي');
      expect(cell('\u2066+2,241.650\u2069'), findsOneWidget, reason: 'الفرق');
      expect(cell('100.00%'), findsNWidgets(2));
      expect(cell('غير قابلة للاحتساب'), findsOneWidget,
          reason: 'الزرقاء بلا مرجع');

      await choose(tester, 'report_compare_reference', 'بين السجلات');
      expect(cell('المرجع'), findsOneWidget);
      expect(cell('48.36%'), findsOneWidget, reason: 'حصة الرئيسي');
      expect(cell('100.00%'), findsOneWidget);
      await choose(tester, 'report_compare_base', 'إربد');
      expect(cell('41.32%'), findsOneWidget,
          reason: '(4,483.300 − 3,172.550) ÷ 3,172.550');
    });
  });

  group('المكتبة', () {
    testWidgets('حفظ العرض ثم فتحه يعيد الفلاتر والأعمدة والتجميع',
        (tester) async {
      await show(tester);
      center
        ..setDraft(center.current!.draft
            .withValues('branch', const [2], center.registry))
        ..setGroupBy('customer')
        ..setLayout(
            center.current!.layout.withVisible('sales_paid', visible: false));
      await tester.pumpAndSettle();
      await tap(tester, key('report_run'));
      await tap(tester, key('report_save_view'));
      await tester.enterText(key('report_view_name'), 'إربد حسب العميل');
      await tap(tester, find.text('حفظ'));
      final saved = store.views.values.single;
      expect(saved.config.relativePeriod, ReportRelativePeriod.thisMonth);
      expect(saved.config.from, isNull, reason: 'الفترة تتحرك مع اليوم');

      center
        ..resetFilters()
        ..setGroupBy(null)
        ..setLayout(center.current!.initialLayout);
      await tester.pumpAndSettle();
      await tap(tester, key('report_saved_views'));
      await tap(tester, find.text('إربد حسب العميل'));
      final request = engine.requests.last;
      expect(request.filters, {'branch': [2]});
      expect(request.subtotalBy, ['customer']);
      expect(request.measures, isNot(contains('sales_paid')));
      expect(find.text('3,172.550 JOD'), findsOneWidget);
      expect(store.opened.last, saved.key);
    });

    testWidgets('الفشل يبقى في النافذة، ولا مشاركة لمن لا يملكها',
        (tester) async {
      await show(tester);
      store.failure =
          const ReportLibraryRejected(ReportLibraryIssue.duplicateName);
      await tap(tester, key('report_save_view'));
      expect(key('report_view_audience'), findsNothing);
      await tap(tester, find.text('حفظ'));
      expect(find.text('اكتب اسم العرض'), findsOneWidget);
      await tester.enterText(key('report_view_name'), 'مكرر');
      await tap(tester, find.text('حفظ'));
      expect(find.text('لديك عرض بهذا الاسم لهذا التقرير'), findsOneWidget);
      expect(find.text('مكرر'), findsOneWidget);
    });

    testWidgets('المشاركة والتعديل والحذف من إدارة العروض', (tester) async {
      library.dispose();
      center.dispose();
      create(using: MemoryLibraryStore(shareBranches: {2: 'إربد'}));
      await show(tester);
      await tap(tester, key('report_save_view'));
      await tester.enterText(key('report_view_name'), 'مشترك');
      await tap(tester, key('report_view_audience'));
      await tap(tester, find.text('مستخدمو فرع إربد').last);
      await tap(tester, find.text('حفظ'));
      final saved = store.views.values.single;
      expect((saved.visibility, saved.branchId),
          (ReportViewVisibility.branch, 2));

      await tap(tester, key('report_saved_views'));
      await tap(tester, key('report_view_edit_مشترك'));
      await tester.enterText(key('report_view_name'), 'اسم جديد');
      await tap(tester, find.text('حفظ التعديل'));
      expect(store.views.values.single.name, 'اسم جديد');
      expect(store.views.values.single.config.encode(), saved.config.encode());
      await tap(tester, key('report_view_delete_اسم جديد'));
      expect(store.views, hasLength(1), reason: 'لا حذف قبل التأكيد');
      await tap(tester, key('report_view_delete_confirm'));
      expect(store.views, isEmpty);
    });

    testWidgets('تعارض من جهاز آخر: رسالة، ثم تنجح الإعادة على آخر إصدار',
        (tester) async {
      await show(tester);
      await tap(tester, key('report_save_view'));
      await tester.enterText(key('report_view_name'), 'عرضي');
      await tap(tester, find.text('حفظ'));
      final first = store.views.values.single;
      await store.saveView(ReportViewDraft(
          id: first.id,
          version: first.version,
          reportId: first.reportId,
          name: 'من جهاز آخر',
          config: first.config));

      await tap(tester, key('report_save_view'));
      await tester.enterText(key('report_view_name'), 'تعديلي');
      await tap(tester, find.text('حفظ التعديل'));
      expect(find.textContaining('عُدّل هذا العرض من جهاز آخر'), findsOneWidget);
      expect(store.views.values.single.name, 'من جهاز آخر');
      await tap(tester, find.text('حفظ التعديل'));
      expect(store.views.values.single.name, 'تعديلي');
      expect(center.current!.saved!.version, 3);
    });

    testWidgets('العرض الافتراضي يضبط التقرير عند فتحه ولا يستعلم',
        (tester) async {
      await store.saveView(const ReportViewDraft(
        reportId: 'sales_main',
        name: 'افتراضي',
        isDefault: true,
        config: ReportViewConfig(
          relativePeriod: ReportRelativePeriod.lastMonth,
          filters: {
            'branch': [3],
          },
        ),
      ));
      center.open('sales_main');
      await library.load();
      await pumpWorkspace(tester, library);
      expect(find.text('2026-11-01'), findsOneWidget);
      expect(center.current!.draft.valuesOf('branch'), [3]);
      expect(engine.requests, isEmpty);

      center
        ..resetFilters()
        ..open('sales_summary')
        ..open('sales_main');
      await tester.pumpAndSettle();
      expect(center.current!.draft.valuesOf('branch'), isEmpty,
          reason: 'لا يُعاد فوق ما غيّره المستخدم');
    });

    testWidgets('النجمة تُحفظ، والفشل يعيدها ويقول السبب', (tester) async {
      await show(tester);
      await tap(tester, key('report_favorite_sales_main'));
      expect(store.favorites, {'sales_main'});
      store.failure = StateError('انقطع');
      await tester.tap(key('report_favorite_sales_main'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(library.library.favorites, ['sales_main']);
      expect(find.textContaining('تعذر الوصول إلى المفضلة'), findsOneWidget);
      // الرسالة تُغلق نفسها بعد ثوانٍ.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  });

  const sizes = [
    Size(1366, 768),
    Size(1100, 700),
    Size(1024, 768),
    Size(1600, 900),
    Size(900, 637),
  ];
  for (final size in sizes) {
    for (final dark in [false, true]) {
      testWidgets(
          'لا تجاوز ${size.width.toInt()}×${size.height.toInt()} '
          '${dark ? 'ليلاً' : 'نهاراً'} في الرسم والمقارنة والتفاصيل والحفظ',
          (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        await show(tester, size: size, dark: dark);
        center.showView('chart');
        await tester.pumpAndSettle();
        await choose(tester, 'report_chart_by', 'التاريخ');
        center.showView('comparison');
        await tester.pumpAndSettle();
        await choose(tester, 'report_compare_reference', 'بين السجلات');
        center.showView('drill');
        await tester.pumpAndSettle();
        await tap(tester, find.text('إربد'));
        await tap(tester, find.text('مؤسسة الخليج'));
        await tap(tester, find.text('100457'));
        await tap(tester, find.text('عودة إلى التقرير'));
        await tap(tester, key('report_expand'));
        await tap(tester, key('report_expand'));
        center.showView(null);
        await tester.pumpAndSettle();
        // أي فيضان في ما سبق يُسقط الاختبار من تلقائه.
        expect(find.text('9,271.550 JOD'), findsOneWidget);
        debugDefaultTargetPlatformOverride = null;
      });
    }
  }
}
