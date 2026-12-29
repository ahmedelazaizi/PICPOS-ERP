@Tags(['golden'])
library;

// لقطات الشاشة الموصولة والمصمم والشريط للمراجعة البصرية، لا مقارنة بكسل:
//   $env:PICPOS_GOLDENS='1'; flutter test --no-pub <هذا الملف>
// الناتج في `build/reports_center_screen_shots/`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/data/providers/report_center_providers.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/providers/pending_picpos_report.dart';
import 'package:picpos_erp/presentation/shell/report_category_nav.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/reports_center_fixture.dart';
import '../../helpers/reports_center_screen_fixture.dart';
import '../../helpers/screenshot_fonts.dart';
import '../design_b/design_b_rig.dart' show designBSkip;

void main() {
  testWidgets('لقطات شاشة التقارير', skip: designBSkip != null, (tester) async {
    SharedPreferences.setMockInitialValues({});
    await loadScreenshotFonts();
    await (FontLoader('packages/phosphor_flutter/PhosphorFill')
          ..addFont(rootBundle.load(
              'packages/phosphor_flutter/lib/fonts/Phosphor-Fill.ttf')))
        .load();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    for (final (size, dark) in const [
      (Size(1366, 768), false),
      (Size(1100, 700), false),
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
          File('build/reports_center_screen_shots/${tag}_$name.png')
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(png!.buffer.asUint8List());
        });
      }

      await pumpReportsScreen(tester, size: size, dark: dark);
      await save('1_open');
      pendingPicposReport.request(categoryId: 'sales', reportId: 'sales_main');
      await tester.pumpAndSettle();
      final center = reportsScreenCenter(tester);
      await center.run();
      await save('2_sales');

      if (find.byKey(const Key('report_list_open')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('report_list_open')));
        await tester.pumpAndSettle();
      }
      final search = find.byKey(const Key('report_list_search'));
      await tester.enterText(search, 'ربح');
      await save('3_search');
      await tester.enterText(search, '100457');
      await save('4_search_document');
      await tester.tap(find.byKey(const Key('report_find_document')));
      await save('5_document');

      await pumpReportsScreen(tester, size: size, dark: dark, designer: true);
      await save('6_designer');
      await tester.tap(find.byKey(const ValueKey('report_design_row_branch')));
      await save('7_designer_grouped');
      await tester.ensureVisible(find.text('عرض التقرير').last);
      await tester.tap(find.text('عرض التقرير').last);
      await save('8_custom_result');
    }

    // الشريط الجانبي بقسم مفتوح.
    tester.view.physicalSize = const Size(260, 620);
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        reportMenuAccessProvider
            .overrideWith((ref) async => ReportAccess(can: (_) => true)),
        reportEnvironmentProvider.overrideWith((ref) async => reportEnvironment()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: PicPosTheme.lightTheme,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: const Color(0xFF0F1629),
            body: SingleChildScrollView(
                child: ReportCategoryNav(onOpen: (_, _) {})),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text(ReportSection.sales.label));
    await tester.pumpAndSettle();
    final layer =
        // ignore: invalid_use_of_protected_member
        tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    await tester.runAsync(() async {
      final image = await layer.toImage(Offset.zero & const Size(260, 620));
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('build/reports_center_screen_shots/sidebar.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
    debugDefaultTargetPlatformOverride = null;
    tester.view.reset();
  });
}
