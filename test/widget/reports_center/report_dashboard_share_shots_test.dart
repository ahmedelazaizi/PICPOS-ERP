@Tags(['golden'])
library;

// لقطات اللوحة والمشاركة وحساب البريد للمراجعة البصرية، لا مقارنة بكسل:
//   $env:PICPOS_GOLDENS='1'; flutter test --no-pub <هذا الملف>
// الناتج في `build/reports_center_dashboard_shots/`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/presentation/reports_center/dashboard/report_dashboard_actions.dart';
import 'package:picpos_erp/presentation/reports_center/schedule/report_schedule_controller.dart';
import 'package:picpos_erp/presentation/reports_center/schedule/report_schedule_dialog.dart';
import 'package:picpos_erp/presentation/reports_center/share/report_share_dialog.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/mail_account_card.dart';
import 'package:picpos_erp/services/mail/smtp_account_store.dart';
import 'package:picpos_erp/services/secret_store.dart';

import '../../helpers/report_dashboard_fixture.dart';
import '../../helpers/reports_center_export_fixture.dart';
import '../../helpers/reports_center_fixture.dart';
import '../../helpers/reports_center_workspace_fixture.dart';
import '../../helpers/screenshot_fonts.dart';
import '../design_b/design_b_rig.dart' show designBSkip;

void main() {
  testWidgets('لقطات اللوحة والمشاركة', skip: designBSkip != null,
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
      (Size(1100, 700), true),
    ]) {
      final tag = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      Future<void> save(String name) async {
        await tester.pumpAndSettle();
        final layer =
            // ignore: invalid_use_of_protected_member
            tester.binding.renderViews.first.debugLayer! as OffsetLayer;
        await tester.runAsync(() async {
          final image =
              await layer.toImage(Offset.zero & tester.view.physicalSize);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          File('build/reports_center_dashboard_shots/${tag}_$name.png')
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(png!.buffer.asUint8List());
        });
      }

      Future<BuildContext> pump(Widget? body) async {
        late BuildContext context;
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(ProviderScope(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? PicPosTheme.darkTheme : PicPosTheme.lightTheme,
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(
              body: Builder(builder: (c) {
                context = c;
                return body ?? const SizedBox();
              }),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        return context;
      }

      final dashboardCenter =
          reportsController(engine: FakeReportEngine(dashboardResult));
      var context = await pump(null);
      showReportDashboard(context, controller: dashboardCenter);
      await save('1_dashboard_top');
      await tester.drag(
          find.byKey(const Key('dashboard_trend')), const Offset(0, -600));
      await save('2_dashboard_bottom');

      final engine = MockupLedgerEngine();
      final center = exportController(engine);
      await center.run();
      final store = MemoryShareStore()..deferred.add('b@example.com');
      context = await pump(null);
      showReportShareDialog(context,
          controller: center,
          shares: store,
          source: FakeExportSource(engine),
          countryCode: '962');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('report_share_recipients')),
          'owner@example.com, b@example.com');
      await tester.tap(find.text('إرسال'));
      await save('3_share_email');
      await tester.tap(find.byKey(const ValueKey('report_share_whatsapp')));
      await save('4_share_whatsapp');

      context = await pump(null);
      showReportScheduleDialog(context,
          schedules: ReportScheduleController(
              store: MemoryScheduleStore(), center: center),
          output: MemoryFileOutput());
      await tester.pumpAndSettle();
      await tester
          .ensureVisible(find.byKey(const Key('report_schedule_emails')));
      await save('5_schedule_email');

      final accounts = SmtpAccountStore(MemorySecretStore());
      await pump(SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: MailAccountCard(store: accounts, isHost: true),
      ));
      await save('6_mail_account');
    }
    debugDefaultTargetPlatformOverride = null;
    tester.view.reset();
  });
}
