// «ت0» — البحثُ والمفضّلةُ لا تفتح تقريراً محجوباً، وتصديرُ المناديب محروس.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/reports_hub_kpi_provider.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/rep_reports_picpos_screen.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/reports_picpos_screen.dart';
import 'package:picpos_erp/presentation/screens/reports/sales_report_screen.dart';
import 'package:picpos_erp/presentation/widgets/manager_approval_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kpi = ReportsHubKpi(
  revenue: (today: 0, yesterday: 0),
  netProfit: (today: 0, yesterday: 0),
  invoices: (today: 0, yesterday: 0),
  salesReturns: (today: 0, yesterday: 0),
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// قاعدةُ الاختبار الجاري — تُغلق في [_unmount] خارج الساعة المزيّفة.
late AppDatabase _db;

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(3000, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final previous = FlutterError.onError;
  FlutterError.onError = (d) {
    if (d.exceptionAsString().contains('A RenderFlex overflowed')) return;
    previous?.call(d);
  };
  addTearDown(() => FlutterError.onError = previous);
  // الفتحُ والبذرُ خارج `FakeAsync`: داخلها لا يكتملان، فيعلق الإغلاقُ
  // إلى مهلة الاختبار.
  final db = _db = AppDatabase.forTesting();
  await tester.runAsync(() => db.customSelect('SELECT 1').get());
  await tester.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      reportsHubKpiProvider.overrideWith((ref) async => _kpi),
      // يملك «التقارير» وحدَها: لا `reports_sales` ولا `reports_export`.
      currentUserPermissionsProvider
          .overrideWith((ref) async => const ['reports_view']),
    ],
    child: MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Consumer(builder: (context, ref, _) {
          ref.watch(currentUserPermissionsProvider);
          return Scaffold(body: screen);
        }),
      ),
    ),
  ));
  await _settle(tester);
}

/// تفكيكُ الشجرة قبل نهاية الاختبار كي تنقضي مؤقّتاتُ قاعدة البيانات.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(_db.close);
}

void _expectRefused() {
  expect(find.byType(ManagerApprovalDialog), findsOneWidget);
  expect(find.byType(SalesReportScreen), findsNothing);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('نتيجةُ البحث لتقرير محجوب تُرفض', (tester) async {
    await _pump(tester, const ReportsPicposScreen());
    await tester.enterText(find.byType(TextField).first, 'تقرير المبيعات الرئيسي');
    await _settle(tester);

    await tester.tap(find.text('تقرير المبيعات'));
    await _settle(tester);

    _expectRefused();
    await _unmount(tester);
  });

  testWidgets('المفضّلةُ لتقرير محجوب تُرفض ولا تُسجَّل «أخيرة»', (tester) async {
    SharedPreferences.setMockInitialValues({
      'reports_favorites': ['sales_main'],
    });
    await _pump(tester, const ReportsPicposScreen());

    await tester.tap(find.text('مفضّل · تقارير المبيعات'));
    await _settle(tester);

    _expectRefused();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('reports_recent') ?? const [], isEmpty);
    await _unmount(tester);
  });

  testWidgets('«الأخيرة» لتقرير محجوب تُرفض', (tester) async {
    SharedPreferences.setMockInitialValues({
      'reports_recent': ['sales_main'],
    });
    await _pump(tester, const ReportsPicposScreen());

    await tester.tap(find.text('فُتح مؤخّراً · تقارير المبيعات'));
    await _settle(tester);

    _expectRefused();
    await _unmount(tester);
  });

  testWidgets('تصديرُ تقارير المناديب بلا reports_export يطلب موافقة',
      (tester) async {
    await _pump(
        tester, const RepReportsPicposScreen(kind: RepReportKind.summary));

    // جدولُ التقرير يُقرأ من القاعدة: يُنتظر حتى يظهر زرُّ التصدير.
    final export = find.byKey(const Key('rep_report_export'));
    for (var i = 0; i < 40 && export.evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(export, findsOneWidget,
        reason: find
            .byType(Text)
            .evaluate()
            .map((e) => (e.widget as Text).data)
            .join(' | '));

    await tester.tap(export, warnIfMissed: false);
    await _settle(tester);

    expect(find.byType(ManagerApprovalDialog), findsOneWidget);
    await _unmount(tester);
  });
}
