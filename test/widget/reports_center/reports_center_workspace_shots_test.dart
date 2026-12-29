@Tags(['golden'])
library;

// لقطات الرسم والمقارنة والتفاصيل والمكتبة للمراجعة البصرية، لا مقارنة بكسل:
//   $env:PICPOS_GOLDENS='1'; flutter test --no-pub <هذا الملف>
// الناتج في `build/reports_center_workspace_shots/`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_header_actions.dart';
import 'package:picpos_erp/presentation/reports_center/library/report_library_controller.dart';

import '../../helpers/reports_center_fixture.dart';
import '../../helpers/reports_center_workspace_fixture.dart';
import '../../helpers/screenshot_fonts.dart';
import '../design_b/design_b_rig.dart' show designBSkip;

void main() {
  testWidgets('لقطات المكتبة والتحليل', skip: designBSkip != null,
      (tester) async {
    await loadScreenshotFonts();
    await (FontLoader('packages/phosphor_flutter/PhosphorFill')
          ..addFont(rootBundle.load(
              'packages/phosphor_flutter/lib/fonts/Phosphor-Fill.ttf')))
        .load();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    for (final (size, dark) in const [
      (Size(1366, 768), false),
      (Size(1100, 700), false),
      (Size(1366, 768), true),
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
          File('build/reports_center_workspace_shots/${tag}_$name.png')
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(png!.buffer.asUint8List());
        });
      }

      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> choose(String menu, String option) async {
        await tap(find.byKey(Key(menu)));
        await tap(find.widgetWithText(MenuItemButton, option));
      }

      final store = MemoryLibraryStore(
          shareBranches: const {1: 'الرئيسي', 2: 'إربد'}, shareAll: true)
        ..favorites.addAll(['sales_main', 'sales_summary']);
      final center = reportsController(engine: MockupLedgerEngine());
      final library = ReportLibraryController(store: store, center: center);
      await library.load();
      center.open('sales_main');
      await pumpWorkspace(tester, library, size: size, dark: dark);
      await tap(find.byKey(const Key('report_run')));
      await save('1_table');
      await tap(find.byKey(const Key('report_view_chart')));
      await save('2_chart_branch');
      await choose('report_chart_by', 'التاريخ');
      await save('3_chart_days');
      await tap(find.byKey(const Key('report_view_comparison')));
      await save('4_compare_periods');
      await choose('report_compare_reference', 'بين السجلات');
      await save('5_compare_branches');
      await tap(find.byKey(const Key('report_view_drill')));
      await tap(find.text('إربد'));
      await save('6_drill_customers');
      await tap(find.text('مؤسسة الخليج'));
      await save('7_drill_documents');
      await tap(find.text('100457'));
      await save('8_document');
      await tap(find.text('عودة إلى التقرير'));
      await tap(find.byKey(const Key('report_view_table')));
      center.showView(null);
      await library.save(ReportViewDraft(
        reportId: 'sales_main',
        name: 'مبيعات إربد هذا الشهر',
        config: center.captureView(
            relativePeriod: ReportRelativePeriod.thisMonth),
        visibility: ReportViewVisibility.branch,
        branchId: 2,
      ));
      center.setSavedView(null);
      await tester.pumpAndSettle();
      await library.save(const ReportViewDraft(
        reportId: 'sales_summary',
        name: 'ملخص الأسبوع',
        config:
            ReportViewConfig(relativePeriod: ReportRelativePeriod.thisWeek),
        isDefault: true,
      ));
      await tester.pumpAndSettle();
      await tap(find.byKey(const Key('report_saved_views')));
      await save('9_views');
      await tap(find.text('إغلاق'));
      // على الضيق ينتقل الزر إلى قائمة «⋯».
      final direct = find.byKey(const Key('report_save_view'));
      if (direct.evaluate().isNotEmpty) {
        await tap(direct);
      } else {
        await tap(find.byKey(PicPosHeaderActionsBar.overflowKey).last);
        await tap(find.text('حفظ العرض'));
      }
      await tester.enterText(
          find.byKey(const Key('report_view_name')), 'مبيعات الشهر');
      await save('10_save');
      await tap(find.text('إلغاء'));
      await tester.pumpWidget(const SizedBox());
      library.dispose();
      center.dispose();
    }
    debugDefaultTargetPlatformOverride = null;
  });
}
