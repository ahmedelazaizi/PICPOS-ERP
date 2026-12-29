// «ت13» و«ت12-ب» على الواجهة: اللوحة ونافذة المشاركة وحساب البريد.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/reports_center/dashboard/report_dashboard_actions.dart';
import 'package:picpos_erp/presentation/reports_center/schedule/report_schedule_controller.dart';
import 'package:picpos_erp/presentation/reports_center/share/report_share_dialog.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_controller.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/mail_account_card.dart';
import 'package:picpos_erp/services/mail/smtp_account_store.dart';
import 'package:picpos_erp/services/secret_store.dart';

import '../../helpers/report_dashboard_fixture.dart';
import '../../helpers/reports_center_export_fixture.dart';
import '../../helpers/reports_center_fixture.dart';
import '../../helpers/reports_center_workspace_fixture.dart';

Widget _app(Widget home) => ProviderScope(
      child: MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: home),
        ),
      ),
    );

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  Future<ReportsCenterController> openDashboard(
    WidgetTester tester,
    Size size, {
    ReportAccess? access,
  }) async {
    _size(tester, size);
    final center = reportsController(
        engine: FakeReportEngine(dashboardResult), access: access);
    addTearDown(center.dispose);
    await tester.pumpWidget(_app(Builder(
      builder: (context) => TextButton(
        onPressed: () => showReportDashboard(context, controller: center),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return center;
  }

  Finder inCard(String metric, String text) => find.descendant(
      of: find.byKey(ValueKey('dashboard_card_$metric')),
      matching: find.textContaining(text, findRichText: true));

  for (final size in const [Size(1366, 768), Size(1100, 700)]) {
    testWidgets('اللوحة بلا تجاوز عند ${size.width.toInt()}', (tester) async {
      await openDashboard(tester, size);

      expect(inCard('netSales', '8,530.000'), findsOneWidget);
      expect(inCard('inventoryValue', 'الفرق'), findsOneWidget);
      expect(find.byKey(const Key('dashboard_branches_total')), findsOneWidget);
      expect(find.text('بلا فرع'), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard_trend_5')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('خسارة 100 صارت 50 تُعرض تحسناً', (tester) async {
    await openDashboard(tester, const Size(1366, 768));

    expect(find.byKey(const ValueKey('dashboard_up_netProfit')),
        findsOneWidget);
    expect(inCard('netProfit', '50.00%'), findsOneWidget);
    expect(inCard('netProfit', '-50.00%'), findsNothing);
  });

  testWidgets('الضغط يفتح التقرير بالفترة والفرع', (tester) async {
    final center = await openDashboard(tester, const Size(1366, 768));
    await tester.tap(find.byKey(const Key('dashboard_branch')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إربد').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('dashboard_card_receivables')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('report_dashboard_view')), findsNothing);
    final session = center.current!;
    expect(session.definition.id, 'customer_balances');
    expect(session.applied!.values['branch'], [2]);
    expect(session.applied!.asOf, DateTime(2026, 12, 27));
  });

  Future<(MemoryShareStore, MemoryFileOutput, List<Uri>)> openShare(
    WidgetTester tester, {
    bool ready = true,
  }) async {
    _size(tester, const Size(1100, 700));
    final engine = MockupLedgerEngine();
    final center = exportController(engine);
    addTearDown(center.dispose);
    await center.run();
    final store = MemoryShareStore(ready: ready);
    final output = MemoryFileOutput();
    final urls = <Uri>[];
    await tester.pumpWidget(_app(Builder(
      builder: (context) => TextButton(
        onPressed: () => showReportShareDialog(
          context,
          controller: center,
          shares: store,
          source: FakeExportSource(engine),
          countryCode: '962',
          output: output,
          openUrl: (url) async {
            urls.add(url);
            return true;
          },
        ),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return (store, output, urls);
  }

  testWidgets('البريد: بلا حساب معطل بالسبب', (tester) async {
    final (store, _, _) = await openShare(tester, ready: false);

    expect(find.textContaining('لم يُضبط حساب البريد'), findsOneWidget);
    await tester.tap(find.text('إرسال'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(store.sent, isEmpty);
  });

  testWidgets('البريد: الإعادة للمتعذرين وحدهم', (tester) async {
    final (store, _, _) = await openShare(tester);
    store.deferred.add('b@example.com');
    await tester.enterText(find.byKey(const Key('report_share_recipients')),
        'a@example.com، b@example.com');
    await tester.tap(find.text('إرسال'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('report_share_retry')));
    await tester.tap(find.byKey(const Key('report_share_retry')));
    await tester.pumpAndSettle();

    expect([for (final s in store.sent) s.recipients], [
      ['a@example.com', 'b@example.com'],
      ['b@example.com'],
    ]);
    expect(find.byKey(const Key('report_share_retry')), findsNothing);
  });

  testWidgets('واتساب: الملف يُحفظ والملخص نص الرسالة', (tester) async {
    final (store, output, urls) = await openShare(tester);
    await tester.tap(find.byKey(const ValueKey('report_share_whatsapp')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('report_share_phone')), '0790000000');
    await tester.tap(find.byKey(const ValueKey('report_share_format_csv')));
    await tester.pumpAndSettle();
    // الملف يُبنى في عزل مستقل.
    await tester.runAsync(() async {
      await tester.tap(find.text('حفظ الملف وفتح واتساب'));
      for (var i = 0; i < 100 && urls.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    expect(store.whatsapp, ['962790000000']);
    expect(output.saved, hasLength(1));
    expect(urls.single.host, 'wa.me');
    expect(Uri.decodeFull('${urls.single}'), contains('9,271.550'));
  });

  test('إيقاف جدولة ببريد لا يُسقط مستلميها', () async {
    final center = exportController(MockupLedgerEngine());
    addTearDown(center.dispose);
    final schedules = ReportScheduleController(
        store: MemoryScheduleStore(), center: center);
    await schedules.save(ReportScheduleDraft(
      name: 'يومي',
      reportId: 'sales_main',
      config: center.captureView(),
      period: ReportRelativePeriod.yesterday,
      recurrence: const ReportRecurrence(
          frequency: ReportFrequency.daily, minuteOfDay: 480),
      emails: const ['a@example.com'],
    ));

    await schedules.setActive(schedules.book.schedules.single, active: false);

    final saved = schedules.book.schedules.single;
    expect(saved.isActive, isFalse);
    expect(saved.emails, ['a@example.com']);
  });

  testWidgets('حساب البريد: كلمة المرور لا تُعرض، والفرعي لا يضبطه',
      (tester) async {
    _size(tester, const Size(1100, 700));
    final secrets = MemorySecretStore();
    final accounts = SmtpAccountStore(secrets);
    Future<void> pump({required bool isHost}) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(SingleChildScrollView(
          child: MailAccountCard(store: accounts, isHost: isHost))));
      await tester.pumpAndSettle();
    }

    await pump(isHost: true);
    await tester.enterText(
        find.byKey(const Key('mail_host')), 'smtp.example.com');
    await tester.enterText(
        find.byKey(const Key('mail_username')), 'shop@example.com');
    await tester.enterText(find.byKey(const Key('mail_password')), 'secret-77');
    await tester.tap(find.byKey(const Key('mail_save')));
    await tester.pumpAndSettle();
    expect((await accounts.accountForSending())!.password, 'secret-77');

    await pump(isHost: true);
    expect(find.text('smtp.example.com'), findsOneWidget);
    expect(find.textContaining('secret-77'), findsNothing);

    await pump(isHost: false);
    expect(find.byKey(const Key('mail_host')), findsNothing);
  });
}
