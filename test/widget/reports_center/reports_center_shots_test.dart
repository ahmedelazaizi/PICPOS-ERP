@Tags(['golden'])
library;

// لقطات مركز التقارير للمراجعة البصرية مقابل الصورة المعتمدة، لا مقارنة بكسل:
//   $env:PICPOS_GOLDENS='1'; flutter test --no-pub <هذا الملف>
// الناتج في `build/reports_center_shots/`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

import '../../helpers/reports_center_fixture.dart';
import '../../helpers/screenshot_fonts.dart';
import '../design_b/design_b_rig.dart' show designBSizes, designBSkip;
import 'reports_center_shell_test.dart' show demoSlots;

void main() {
  testWidgets('لقطات مركز التقارير', skip: designBSkip != null, (tester) async {
    await loadScreenshotFonts();
    await (FontLoader('packages/phosphor_flutter/PhosphorFill')
          ..addFont(rootBundle.load(
              'packages/phosphor_flutter/lib/fonts/Phosphor-Fill.ttf')))
        .load();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    Future<void> save(String name) async {
      // ignore: invalid_use_of_protected_member
      final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      await tester.runAsync(() async {
        final image =
            await layer.toImage(Offset.zero & tester.view.physicalSize);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('build/reports_center_shots/$name.png')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    for (final size in [...designBSizes, const Size(900, 637)]) {
      for (final dark in [false, true]) {
        final engine = FakeReportEngine();
        final controller = reportsController(engine: engine)..open('sales_main');
        final tag = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
        await pumpReportsCenter(tester, controller,
            slots: demoSlots(), size: size, dark: dark);
        await save('${tag}_1_idle');
        await tester.tap(find.byKey(const Key('report_run')));
        await tester.pumpAndSettle();
        await save('${tag}_2_result');

        controller
          ..setLayout(
              controller.current!.layout.withPinned('document', pinned: true))
          ..setGroupBy('branch');
        await tester.pumpAndSettle();
        await save('${tag}_3_grouped');

        await tester.tap(find.byKey(const Key('report_columns')));
        await tester.pumpAndSettle();
        await save('${tag}_4_columns');
        await tester.tap(find.text('إلغاء'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('report_advanced_filters')));
        await tester.pumpAndSettle();
        await save('${tag}_5_advanced');
        await tester.tap(find.text('إلغاء'));
        await tester.pumpAndSettle();

        controller.setDraft(controller.current!.draft
            .withPeriod(from: DateTime(2027))
            .withComparison(ReportComparison.previousPeriod));
        await tester.tap(find.byKey(const Key('report_run')));
        await tester.pumpAndSettle();
        await save('${tag}_6_invalid');

        engine.respond = (_) => throw StateError('x');
        controller.resetFilters();
        await tester.tap(find.byKey(const Key('report_run')));
        await tester.pumpAndSettle();
        await save('${tag}_7_error');
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      }
    }
    debugDefaultTargetPlatformOverride = null;
  });
}