import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_header_actions.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_controller.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_slots.dart';

import '../../helpers/real_cairo_font.dart';
import '../../helpers/reports_center_fixture.dart';

void main() {
  setUpAll(loadRealCairoFont);

  late FakeReportEngine engine;
  late ReportsCenterController controller;

  setUp(() {
    engine = FakeReportEngine();
    controller = reportsController(engine: engine);
  });
  tearDown(() => controller.dispose());

  Future<void> show(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('report_run')));
    await tester.pumpAndSettle();
  }

  testWidgets('تغيير الفرع والتاريخ صفر استعلام قبل «عرض التقرير»',
      (tester) async {
    controller.open('sales_main');
    await pumpReportsCenter(tester, controller);
    expect(find.text('اضبط الفلاتر ثم اضغط «عرض التقرير»'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('report_filter_branch')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إربد'));
    await tester.tap(find.text('تم'));
    await tester.pumpAndSettle();
    expect(find.text('إربد'), findsOneWidget);
    await tester.tap(find.byKey(const Key('report_period_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الشهر الماضي'));
    await tester.pumpAndSettle();
    expect(find.text('2026-11-01'), findsOneWidget);
    expect(engine.requests, isEmpty);

    await show(tester);
    final request = engine.requests.single;
    expect(request.filters, {'branch': [2]});
    expect(request.period,
        ReportPeriod(DateTime(2026, 11), DateTime(2026, 11, 30)));
    expect(find.text('9,271.550 JOD'), findsOneWidget, reason: 'المؤشر');
    expect(find.text('9,271.550'), findsNWidgets(2),
        reason: 'الإجمالي والمدفوع في السطر العام');
  });

  testWidgets('فترة مقلوبة: رسالة ظاهرة وصفر استعلام', (tester) async {
    controller
      ..open('sales_main')
      ..setDraft(controller.current!.draft.withPeriod(from: DateTime(2027)));
    await pumpReportsCenter(tester, controller);
    await show(tester);
    expect(find.text('تاريخ البداية بعد تاريخ النهاية'), findsOneWidget);
    expect(engine.requests, isEmpty);

    controller.resetFilters();
    await show(tester);
    controller
        .setDraft(controller.current!.draft.withPeriod(from: DateTime(2027)));
    await show(tester);
    expect(engine.requests, hasLength(1));
    expect(find.textContaining('النتائج أدناه بالفلاتر السابقة'), findsOneWidget);
  });

  testWidgets('الخطأ رسالة وإعادة محاولة، بلا أي رقم', (tester) async {
    engine.respond = (_) => throw StateError('انقطع الاتصال');
    controller.open('sales_main');
    await pumpReportsCenter(tester, controller);
    await show(tester);
    expect(find.text('لم يُعرض التقرير'), findsOneWidget);
    expect(find.textContaining('0.000'), findsNothing);
    expect(find.byKey(const ValueKey('report_kpi_sales_total')), findsNothing);
    expect(find.textContaining('انقطع الاتصال'), findsNothing,
        reason: 'نص الاستثناء للسجل لا للمستخدم');

    engine.respond = (r) async => mockupResult(r);
    await tester.tap(find.byKey(const Key('report_retry')));
    await tester.pumpAndSettle();
    expect(find.text('9,271.550 JOD'), findsOneWidget);
  });

  testWidgets('التصفية المتقدمة: الإلغاء لا يغيّر، و«عرض التقرير» ينفّذ',
      (tester) async {
    controller.open('sales_main');
    await pumpReportsCenter(tester, controller);
    Future<void> pick() async {
      await tester.tap(find.byKey(const Key('report_advanced_filters')));
      await tester.pumpAndSettle();
      await tester.tap(
          find.byKey(const ValueKey('report_advanced_payment_method')));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox).first);
      await tester.tap(find.text('تم').last);
      await tester.pumpAndSettle();
    }

    await pick();
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(controller.current!.draft.values, isEmpty);

    await pick();
    await tester.tap(find.text('عرض التقرير').last);
    await tester.pumpAndSettle();
    expect(engine.requests.single.filters.keys, ['payment_method']);
    expect(find.text('تصفية متقدمة (1)'), findsOneWidget);
  });

  testWidgets('نتيجة محلية ومقارنة: الشريط ونسبة التغير', (tester) async {
    engine.respond = (r) async => mockupResult(
          r,
          localCopyAsOf: DateTime(2026, 12, 26, 9),
          referenceKpis: const {
            'sales_total': 8000000,
            'sales_before_tax': 8000000,
            'sales_tax': 0,
            'sales_count': 8,
            'average_invoice': null,
          },
        );
    controller
      ..open('sales_main')
      ..setDraft(controller.current!.draft
          .withComparison(ReportComparison.previousPeriod));
    await pumpReportsCenter(tester, controller);
    await show(tester);
    expect(find.textContaining('نسخة هذا الجهاز حتى \u20662026-12-26'),
        findsOneWidget);
    expect(find.text('▲ 8.31%'), findsOneWidget, reason: '8,000 ← 8,665');
    expect(find.text('غير قابلة للاحتساب'), findsNWidgets(2),
        reason: 'مرجعي صفر، ومرجعي غير محسوب');
  });

  testWidgets('مؤشر حجبه المنفّذ لا بطاقة له', (tester) async {
    engine.respond = (r) async =>
        mockupResult(r, kpis: const {'sales_total': 9271550});
    controller.open('sales_main');
    await pumpReportsCenter(tester, controller);
    await show(tester);
    expect(find.byKey(const ValueKey('report_kpi_sales_total')), findsOneWidget);
    expect(find.byKey(const ValueKey('report_kpi_sales_tax')), findsNothing);
  });

  testWidgets('الترقيم: التالي يطلب الصفحة الثانية من كامل النتائج',
      (tester) async {
    engine.respond = (r) async => mockupResult(r, rowCount: 1250);
    controller.open('sales_main');
    await pumpReportsCenter(tester, controller);
    await show(tester);
    expect(find.text('عدد النتائج: 1,250'), findsOneWidget);
    expect(find.text('الصفحة 1 من 25'), findsOneWidget);
    await tester.tap(find.byTooltip('التالي'));
    await tester.pumpAndSettle();
    expect(engine.requests.last.page, 2);
    expect(find.text('الصفحة 2 من 25'), findsOneWidget);
  });

  testWidgets('القائمة: القسم يبدّل التقارير، والطي يوسّع النتائج',
      (tester) async {
    await pumpReportsCenter(tester, controller);
    expect(find.byKey(const ValueKey('report_tile_sales_main')), findsOneWidget);
    await tester.tap(find.byKey(const Key('report_section_picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('report_section_purchases')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('report_tile_sales_main')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('report_tile_purch_main')));
    await tester.pumpAndSettle();
    expect(controller.current!.definition.id, 'purch_main');

    double workWidth() =>
        tester.getSize(find.byKey(const ValueKey('report_work_area'))).width;
    final before = workWidth();
    await tester.tap(find.byKey(const Key('report_list_collapse')));
    await tester.pumpAndSettle();
    expect(workWidth(), greaterThan(before + 200));
    await tester.tap(find.byKey(const Key('report_list_open')));
    await tester.pumpAndSettle();
    expect(workWidth(), before);
  });

  testWidgets('على الضيق: القائمة لوحة تُفتح وتُغلق بفتح تقرير',
      (tester) async {
    await pumpReportsCenter(tester, controller, size: const Size(900, 640));
    expect(find.byKey(const ValueKey('report_tile_sales_main')), findsNothing);
    await tester.tap(find.byKey(const Key('report_list_open')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('report_tile_sales_main')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('report_tile_sales_main')), findsNothing);
    expect(controller.current!.definition.id, 'sales_main');
  });

  testWidgets('المفضلة والروابط لا تُرسم إلا حين تُمرَّر', (tester) async {
    await pumpReportsCenter(tester, controller);
    expect(find.byKey(const ValueKey('report_favorite_sales_main')),
        findsNothing);
    final toggled = <String>[];
    await pumpReportsCenter(tester, controller,
        slots: ReportsCenterSlots(
          favorites: ReportFavorites(ids: const {}, onToggle: toggled.add),
        ));
    await tester
        .tap(find.byKey(const ValueKey('report_favorite_sales_main')));
    expect(toggled, ['sales_main']);
    expect(controller.current, isNull, reason: 'النجمة لا تفتح التقرير');
  });

  // خطة ت6: 1024×768 و1600×900؛ وقبول التصميم B: 1366×768 و1100×700؛
  // والأخيران مساحة المحتوى داخل البرنامج بجانب شريط التنقل.
  const sizes = [
    Size(1024, 768),
    Size(1600, 900),
    Size(1366, 768),
    Size(1100, 700),
    Size(1166, 705),
    Size(900, 637),
  ];
  for (final size in sizes) {
    for (final dark in [false, true]) {
      testWidgets(
          'لا تجاوز ${size.width.toInt()}×${size.height.toInt()} '
          '${dark ? 'ليلاً' : 'نهاراً'} في كل الحالات', (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        final slots = demoSlots();
        Future<void> frame() =>
            pumpReportsCenter(tester, controller,
                slots: slots, size: size, dark: dark);

        controller.open('sales_main');
        await frame();
        await show(tester);
        controller.setGroupBy('branch');
        await tester.pumpAndSettle();
        controller.setDraft(controller.current!.draft
            .withPeriod(from: DateTime(2027))
            .withComparison(ReportComparison.sameLastYear));
        await show(tester);
        await tester.tap(find.byKey(const Key('report_expand')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('report_expand')));
        await tester.pumpAndSettle();
        // أكثر التقارير مؤشرات، وآخر بفلتر إلزامي وتاريخ واحد.
        for (final id in ['sales_summary', 'cust_statement', 'inv_current']) {
          controller.open(id);
          await tester.pumpAndSettle();
        }
        engine.respond = (_) => throw StateError('x');
        controller.open('purch_main');
        await tester.pumpAndSettle();
        await show(tester);
        final pending = Completer<ReportResult>();
        engine.respond = (_) => pending.future;
        await tester.tap(find.byKey(const Key('report_run')));
        await tester.pump(const Duration(milliseconds: 50));
        pending.complete(mockupResult(engine.requests.last, rows: const []));
        await tester.pumpAndSettle();
        debugDefaultTargetPlatformOverride = null;
        // أي فيضان في ما سبق يُسقط الاختبار من تلقائه.
        expect(find.text('لا توجد نتائج'), findsOneWidget);
      });
    }
  }
}

/// مداخل الدفعات اللاحقة كما في الصورة، لقياس اتساع الأشرطة لها.
ReportsCenterSlots demoSlots() {
  PicPosHeaderAction action(String label, IconData icon) =>
      PicPosHeaderAction(label: label, icon: icon, onPressed: () {});
  return ReportsCenterSlots(
    links: [
      action('المفضلة', Icons.star_border),
      action('الأخيرة', Icons.history),
      action('المجدولة', Icons.schedule),
      action('لوحة الإدارة', Icons.dashboard_outlined),
    ],
    resultActions: [
      action('حفظ العرض', Icons.bookmark_border),
      action('Excel', Icons.table_view_outlined),
      action('PDF', Icons.picture_as_pdf_outlined),
      action('طباعة', Icons.print_outlined),
    ],
    views: [
      ReportsCenterView(
          id: 'chart', label: 'التحليل البياني', builder: (_) => const SizedBox()),
    ],
    favorites: ReportFavorites(ids: const {'sales_main'}, onToggle: (_) {}),
    onOpenDocument: (_) {},
  );
}