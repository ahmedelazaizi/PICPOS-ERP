@Tags(['golden'])
library;

// لقطات التصدير والجدولة للمراجعة البصرية، لا مقارنة بكسل:
//   $env:PICPOS_GOLDENS='1'; flutter test --no-pub <هذا الملف>
// الناتج في `build/reports_center_export_shots/`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_header_actions.dart';
import 'package:picpos_erp/presentation/reports_center/schedule/report_schedule_controller.dart';

import '../../helpers/reports_center_export_fixture.dart';
import '../../helpers/reports_center_workspace_fixture.dart';
import '../../helpers/screenshot_fonts.dart';
import '../design_b/design_b_rig.dart' show designBSkip;

ReportScheduleRun _run(String id, int day, ReportRunState state,
        {int attempts = 1, bool hasFile = false, ReportRunError? error}) =>
    ReportScheduleRun(
      id: id,
      dueAt: DateTime(2026, 12, day, 8),
      state: state,
      attempts: attempts,
      rowCount: hasFile ? 1250 : null,
      format: ReportFileFormat.pdf,
      hasFile: hasFile,
      error: error,
    );

void main() {
  testWidgets('لقطات التصدير والجدولة', skip: designBSkip != null,
      (tester) async {
    await loadScreenshotFonts();
    await (FontLoader('packages/phosphor_flutter/PhosphorFill')
          ..addFont(rootBundle.load(
              'packages/phosphor_flutter/lib/fonts/Phosphor-Fill.ttf')))
        .load();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    for (final (size, dark) in const [
      (Size(1366, 768), false),
      (Size(1100, 700), true),
    ]) {
      final tag = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
      Future<void> save(String name) async {
        await tester.pumpAndSettle();
        final layer =
            // ignore: invalid_use_of_protected_member
            tester.binding.renderViews.first.debugLayer! as OffsetLayer;
        await tester.runAsync(() async {
          final image =
              await layer.toImage(Offset.zero & tester.view.physicalSize);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          File('build/reports_center_export_shots/${tag}_$name.png')
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(png!.buffer.asUint8List());
        });
      }

      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> action(String key, String label, {bool header = false}) async {
        final direct = find.byKey(Key(key));
        if (direct.evaluate().isNotEmpty) return tap(direct);
        final menus = find.byKey(PicPosHeaderActionsBar.overflowKey);
        await tap(header ? menus.first : menus.last);
        await tap(find.text(label).last);
      }

      final engine = MockupLedgerEngine();
      final center = exportController(engine);
      final store = MemoryScheduleStore();
      final schedules = ReportScheduleController(store: store, center: center);
      ReportSchedule plan(String id, String name, ReportRecurrence recurrence,
              List<ReportScheduleRun> runs, {bool isActive = true}) =>
          store.all[id] = ReportSchedule(
            id: id,
            version: 1,
            name: name,
            reportId: 'sales_main',
            config: center.captureView(),
            period: ReportRelativePeriod.yesterday,
            recurrence: recurrence,
            format: ReportFileFormat.pdf,
            isActive: isActive,
            nextRunAt: isActive ? DateTime(2026, 12, 28, 8) : null,
            runs: runs,
          );
      plan('a', 'مبيعات أمس لكل الفروع',
          const ReportRecurrence(
              frequency: ReportFrequency.daily, minuteOfDay: 480),
          [
            _run('1', 27, ReportRunState.succeeded, hasFile: true),
            _run('2', 26, ReportRunState.partial,
                attempts: 3, hasFile: true, error: ReportRunError.folder),
            _run('3', 25, ReportRunState.missed, attempts: 0),
            _run('4', 24, ReportRunState.failed,
                attempts: 3, error: ReportRunError.generation),
          ]);
      plan('b', 'ملخص الأسبوع',
          const ReportRecurrence(
              frequency: ReportFrequency.weekly,
              minuteOfDay: 1080,
              weekdays: {DateTime.saturday, DateTime.wednesday}),
          [_run('5', 26, ReportRunState.denied, error: ReportRunError.permission)],
          isActive: false);

      await pumpExportCenter(tester, center,
          source: FakeExportSource(engine),
          output: MemoryFileOutput(),
          schedules: schedules,
          size: size,
          dark: dark);
      await tap(find.byKey(const Key('report_run')));
      for (final row in [0, 2, 3]) {
        await tap(find.byKey(ValueKey('report_select_$row')));
      }
      await save('1_selection');
      await action('report_export', 'تصدير');
      await save('2_export');
      await tap(find.text('PDF'));
      await save('3_export_pdf');
      await tap(find.text('إلغاء').last);
      await action('report_schedule', 'جدولة');
      await tap(find.byKey(const Key('report_schedule_frequency')));
      await tap(find.text('أسبوعي').last);
      await save('4_schedule');
      await tap(find.text('إلغاء').last);
      await action('report_schedules', 'المجدولة', header: true);
      await tap(find.text('مبيعات أمس لكل الفروع'));
      await save('5_schedules');
      await tap(find.text('إغلاق').last);
      await tester.pumpWidget(const SizedBox());
      schedules.dispose();
      center.dispose();
    }
    debugDefaultTargetPlatformOverride = null;
  });
}
