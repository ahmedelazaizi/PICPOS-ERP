// «ت10 وت11» — نوافذ التصدير والطباعة والجدولة واختيار الصفوف.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_header_actions.dart';
import 'package:picpos_erp/presentation/reports_center/schedule/report_schedule_controller.dart';

import '../../helpers/reports_center_export_fixture.dart';
import '../../helpers/reports_center_workspace_fixture.dart';

void main() {
  late MockupLedgerEngine engine;
  late FakeExportSource source;
  late MemoryFileOutput output;

  setUp(() {
    engine = MockupLedgerEngine();
    source = FakeExportSource(engine);
    output = MemoryFileOutput();
  });

  const overflowLabels = {
    'report_export': 'تصدير',
    'report_print': 'طباعة',
    'report_schedule': 'جدولة',
    'report_schedules': 'المجدولة',
  };

  /// بالمفتاح، أو من قائمة «⋯» حين لا يتسع الشريط للزر.
  Future<void> tapKey(WidgetTester tester, String key) async {
    final direct = find.byKey(Key(key));
    if (direct.evaluate().isNotEmpty) {
      await tester.tap(direct);
    } else {
      final menus = find.byKey(PicPosHeaderActionsBar.overflowKey);
      await tester.tap(key == 'report_schedules' ? menus.first : menus.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(overflowLabels[key]!).last);
    }
    await tester.pumpAndSettle();
  }

  /// كتابة الملف في عزل حقيقي، فلا تتقدم بساعة الاختبار الوهمية.
  Future<void> settleFile(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await tester.pump();
  }

  List<String> csvLines() => const LineSplitter()
      .convert(utf8.decode(output.saved.values.single));

  Future<void> chooseCsv(WidgetTester tester) async {
    await tester.tap(find.text('CSV'));
    await tester.pumpAndSettle();
  }

  testWidgets('تصدير كل النتائج من صفحة واحدة، بالفلاتر المطبَّقة',
      (tester) async {
    final center = exportController(engine);
    addTearDown(center.dispose);
    await pumpExportCenter(tester, center, source: source, output: output);
    await tapKey(tester, 'report_run');
    center.setPageSize(2);
    await tester.pumpAndSettle();

    await tapKey(tester, 'report_export');
    await chooseCsv(tester);
    await submit(tester, 'تصدير');
    await settleFile(tester, () => output.saved.isNotEmpty);

    expect(csvLines(), hasLength(9));
    expect(source.calls.single, (ReportUse.export, null));
    expect(output.suggested.single, endsWith('.csv'));
    expect(find.textContaining('حُفظ الملف'), findsOneWidget);
    expect(find.text('فتح مكان الملف'), findsOneWidget);
  });

  testWidgets('تحديد 3 من صفحتين: الملف 3 صفوف بقيمها', (tester) async {
    final center = exportController(engine);
    addTearDown(center.dispose);
    await pumpExportCenter(tester, center, source: source, output: output);
    await tapKey(tester, 'report_run');
    center.setPageSize(4);
    await tester.pumpAndSettle();
    final wanted = <String>[];
    Future<void> pick(int row) async {
      wanted.add('${center.current!.result!.rows[row]['document']}');
      await tester.tap(find.byKey(ValueKey('report_select_$row')));
      await tester.pumpAndSettle();
    }

    await pick(0);
    await pick(2);
    center.goToPage(2);
    await tester.pumpAndSettle();
    expect(center.selectedOnPage, isEmpty);
    await pick(1);
    expect(find.text('إلغاء تحديد 3'), findsOneWidget);

    await tapKey(tester, 'report_export');
    expect(find.text('المحددة (3)'), findsOneWidget);
    await chooseCsv(tester);
    await submit(tester, 'تصدير');
    await settleFile(tester, () => output.saved.isNotEmpty);

    final out = csvLines();
    expect([for (final l in out.skip(1)) l.split(',').first], wanted);
    expect(source.calls.single, (ReportUse.export, 3));
  });

  testWidgets('التحديد يُمسح حين تتغير النتائج، والصفحة كلها بنقرة',
      (tester) async {
    final center = exportController(engine);
    addTearDown(center.dispose);
    await pumpExportCenter(tester, center, source: source, output: output);
    await tapKey(tester, 'report_run');
    await tapKey(tester, 'report_select_page');
    expect(center.current!.selection, hasLength(8));
    await tapKey(tester, 'report_select_page');
    expect(center.current!.selection, isEmpty);

    // Ctrl+Space يختار صف المؤشر.
    await tester.tap(find.text('مؤسسة الخليج'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(center.current!.selection.values.single['customer'], 'مؤسسة الخليج');

    center.toggleSort('sales_total');
    await tester.pumpAndSettle();
    expect(center.current!.selection, isEmpty);
  });

  testWidgets('إغلاق نافذة الحفظ ليس خطأً، ولا يطلب بيانات', (tester) async {
    final center = exportController(engine);
    addTearDown(center.dispose);
    output.path = null;
    await pumpExportCenter(tester, center, source: source, output: output);
    await tapKey(tester, 'report_run');
    await tapKey(tester, 'report_export');
    await submit(tester, 'تصدير');
    await tester.pumpAndSettle();

    expect(source.calls, isEmpty);
    expect(find.text('تصدير التقرير'), findsOneWidget);
    expect(find.textContaining('تعذر'), findsNothing);
  });

  testWidgets('إيقاف أثناء التحميل: لا ملف، وتعود الخيارات', (tester) async {
    final center = exportController(engine);
    addTearDown(center.dispose);
    final gate = Completer<void>();
    source.before = () => gate.future;
    await pumpExportCenter(tester, center, source: source, output: output);
    await tapKey(tester, 'report_run');
    await tapKey(tester, 'report_export');
    await submit(tester, 'تصدير');
    await tester.pump();
    expect(find.text('جارٍ تحميل صفوف التقرير…'), findsOneWidget);

    await tester.tap(find.text('إيقاف'));
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(output.saved, isEmpty);
    expect(find.text('الصيغة'), findsOneWidget);
  });

  testWidgets('ملف مفتوح في برنامج آخر: رسالة وإعادة', (tester) async {
    final center = exportController(engine);
    addTearDown(center.dispose);
    output.failure = const FileSystemException('locked');
    await pumpExportCenter(tester, center, source: source, output: output);
    await tapKey(tester, 'report_run');
    await tapKey(tester, 'report_export');
    await chooseCsv(tester);
    await submit(tester, 'تصدير');
    await settleFile(tester,
        () => find.textContaining('تعذر حفظ الملف').evaluate().isNotEmpty);
    expect(find.textContaining('تعذر حفظ الملف'), findsOneWidget);
    expect(find.text('الصيغة'), findsOneWidget);
  });

  testWidgets('الطباعة عرضية أو طولية كما اختيرت', (tester) async {
    final center = exportController(engine);
    addTearDown(center.dispose);
    await pumpExportCenter(tester, center, source: source, output: output);
    await tapKey(tester, 'report_run');
    await tapKey(tester, 'report_print');
    expect(find.text('CSV'), findsNothing);
    await tester.tap(find.text('طولي'));
    await tester.pumpAndSettle();
    await submit(tester, 'طباعة');
    await settleFile(tester, () => output.printed.isNotEmpty);

    final (_, page) = output.printed.single;
    expect(page.width < page.height, isTrue);
    expect(source.calls.single, (ReportUse.print, null));
    expect(find.text('طباعة التقرير'), findsNothing);
  });

  testWidgets('بلا reports_export: لا تصدير ولا جدولة، والطباعة باقية',
      (tester) async {
    final center = exportController(engine,
        without: {PermissionCodes.reportsExport});
    addTearDown(center.dispose);
    await pumpExportCenter(tester, center, source: source, output: output);
    await tapKey(tester, 'report_run');
    expect(find.byKey(const Key('report_export')), findsNothing);
    expect(find.byKey(const Key('report_schedule')), findsNothing);
    expect(find.byKey(const Key('report_schedules')), findsNothing);
    await tapKey(tester, 'report_print');
    expect(find.text('طباعة التقرير'), findsOneWidget);
  });

  group('الجدولة', () {
    late MemoryScheduleStore store;

    Future<ReportScheduleController> open(WidgetTester tester,
        {bool onHost = true}) async {
      final center = exportController(engine);
      addTearDown(center.dispose);
      store = MemoryScheduleStore(onHost: onHost);
      final schedules = ReportScheduleController(store: store, center: center);
      addTearDown(schedules.dispose);
      await pumpExportCenter(tester, center,
          source: source, output: output, schedules: schedules);
      await tapKey(tester, 'report_run');
      return schedules;
    }

    Future<void> pick(WidgetTester tester, String menu, String option) async {
      await tester.tap(find.byKey(Key(menu)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    testWidgets('جدولة ما يعرضه الجدول: أسبوعية بيومين وفترة ومجلد',
        (tester) async {
      await open(tester);
      await tapKey(tester, 'report_schedule');
      await tester.enterText(
          find.byKey(const Key('report_schedule_name')), 'مبيعات الأسبوع');
      await pick(tester, 'report_schedule_frequency', 'أسبوعي');
      await tester.tap(
          find.byKey(const ValueKey('report_schedule_day_${DateTime.wednesday}')));
      await tester.pumpAndSettle();
      await pick(tester, 'report_schedule_period', 'الأسبوع الماضي');
      await pick(tester, 'report_schedule_format', 'Excel');
      await tester.ensureVisible(find.byKey(const Key('report_schedule_folder')));
      await tapKey(tester, 'report_schedule_folder');
      await submit(tester, 'حفظ');
      await tester.pumpAndSettle();

      final s = store.all.values.single;
      expect(s.name, 'مبيعات الأسبوع');
      expect(s.period, ReportRelativePeriod.lastWeek);
      expect(s.recurrence.weekdays, {DateTime.saturday, DateTime.wednesday});
      expect(s.recurrence.minuteOfDay, 480);
      expect(s.format, ReportFileFormat.xlsx);
      expect(s.folder, r'D:\reports');
      expect(s.config.order, isNotEmpty);
      expect(find.text('جدولة التقرير'), findsNothing);
    });

    testWidgets('من جهاز فرعي لا يُختار مجلد', (tester) async {
      await open(tester, onHost: false);
      await tapKey(tester, 'report_schedule');
      expect(find.byKey(const Key('report_schedule_folder')), findsNothing);
      expect(find.text('يُحدَّد من الجهاز الرئيسي نفسه'), findsOneWidget);
    });

    testWidgets('الإدارة: إيقاف وسجل وملف وحذف بتأكيد', (tester) async {
      final schedules = await open(tester);
      await tapKey(tester, 'report_schedule');
      await tester.enterText(
          find.byKey(const Key('report_schedule_name')), 'يومية');
      await submit(tester, 'حفظ');
      await tester.pumpAndSettle();
      final s = store.all.values.single;
      store.all[s.id] = ReportSchedule(
        id: s.id,
        version: s.version,
        name: s.name,
        reportId: s.reportId,
        config: s.config,
        period: s.period,
        recurrence: s.recurrence,
        format: s.format,
        isActive: true,
        nextRunAt: s.nextRunAt,
        runs: [
          ReportScheduleRun(
            id: 'r1',
            dueAt: DateTime(2026, 12, 27, 8),
            state: ReportRunState.succeeded,
            attempts: 2,
            rowCount: 1250,
            format: ReportFileFormat.pdf,
            hasFile: true,
          ),
          ReportScheduleRun(
            id: 'r0',
            dueAt: DateTime(2026, 12, 26, 8),
            state: ReportRunState.missed,
            attempts: 0,
          ),
        ],
      );

      await tapKey(tester, 'report_schedules');
      expect(find.text('اكتمل'), findsOneWidget);
      await tester.tap(find.text('يومية'));
      await tester.pumpAndSettle();
      expect(find.text('1,250 صف • المحاولات: 2'), findsOneWidget);
      expect(find.text('فات موعده'), findsOneWidget);
      expect(find.byKey(const ValueKey('report_run_file_r0')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('report_run_file_r1')));
      await tester.pumpAndSettle();
      expect(output.saved.values.single, [1, 2, 3]);

      await tester.tap(find.byKey(const ValueKey('report_schedule_active_يومية')));
      await tester.pumpAndSettle();
      expect(store.all.values.single.isActive, isFalse);
      expect(find.text('موقوفة'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('report_schedule_delete_يومية')));
      await tester.pumpAndSettle();
      expect(store.all, isNotEmpty);
      await tapKey(tester, 'report_schedule_delete_confirm');
      expect(store.all, isEmpty);
      expect(schedules.book.schedules, isEmpty);
      expect(find.text('لا تقارير مجدولة'), findsOneWidget);
    });

    testWidgets('رفض الرئيسي يبقي النافذة وما كُتب فيها', (tester) async {
      await open(tester);
      store.failure =
          const ReportScheduleRejected(ReportScheduleIssue.folderMissing);
      await tapKey(tester, 'report_schedule');
      await tester.enterText(
          find.byKey(const Key('report_schedule_name')), 'لن تُحفظ');
      await submit(tester, 'حفظ');
      await tester.pumpAndSettle();
      expect(find.text('المجلد غير موجود على الجهاز الرئيسي'), findsOneWidget);
      expect(find.text('لن تُحفظ'), findsOneWidget);
    });
  });

  testWidgets('لا تجاوز في النوافذ على 1100×700 و1024×768 نهاراً وليلاً',
      (tester) async {
    for (final size in const [Size(1100, 700), Size(1024, 768)]) {
      for (final dark in [false, true]) {
        final center = exportController(engine);
        await pumpExportCenter(tester, center,
            source: source, output: output, size: size, dark: dark);
        await tapKey(tester, 'report_run');
        for (final key in [
          'report_export', 'report_print', 'report_schedule', //
          'report_schedules',
        ]) {
          await tapKey(tester, key);
          expect(tester.takeException(), isNull, reason: '$key $size $dark');
          await tester.tap(find.byIcon(Icons.close).evaluate().isEmpty
              ? find.text(key == 'report_schedules' ? 'إغلاق' : 'إلغاء').last
              : find.text(key == 'report_schedules' ? 'إغلاق' : 'إلغاء').last);
          await tester.pumpAndSettle();
        }
        await tester.pumpWidget(const SizedBox());
        center.dispose();
      }
    }
  });
}
