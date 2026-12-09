// `_consumePending` في مركز التقارير: طلبُ المساعد بتعبئةٍ يفتح المدخلَ بها، وبلا
// تعبئةٍ يفتحه كما كان تماماً (ب2 + ج1).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/reports_hub_kpi_provider.dart';
import 'package:picpos_erp/presentation/party_statement_picpos/screens/party_statement_picpos_screen.dart';
import 'package:picpos_erp/presentation/providers/pending_picpos_report.dart';
import 'package:picpos_erp/presentation/providers/screen_prefill.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/reports_picpos_screen.dart';

const _kpi = ReportsHubKpi(
  revenue: (today: 0, yesterday: 0),
  netProfit: (today: 0, yesterday: 0),
  invoices: (today: 0, yesterday: 0),
  salesReturns: (today: 0, yesterday: 0),
);

final _prefill = ScreenPrefill(
  range: DateTimeRange(start: DateTime(2026, 10, 1), end: DateTime(2026, 12, 9)),
  partyQuery: 'عميل نقدي',
  partyKind: 'customer',
);

Future<void> _pump(WidgetTester tester, {bool requestBefore = true,
    ScreenPrefill? prefill, String category = 'customers',
    String report = 'cust_statement'}) async {
  tester.view.physicalSize = const Size(3000, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final previous = FlutterError.onError;
  FlutterError.onError = (d) {
    if (d.exceptionAsString().contains('A RenderFlex overflowed')) return;
    previous?.call(d);
  };
  addTearDown(() => FlutterError.onError = previous);
  if (requestBefore) {
    pendingPicposReport.request(
        categoryId: category, reportId: report, prefill: prefill);
  }
  await tester.pumpWidget(ProviderScope(
    overrides: [
      reportsHubKpiProvider.overrideWith((ref) async => _kpi),
      currentUserPermissionsProvider
          .overrideWith((ref) async => const ['system_admin']),
    ],
    child: MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        // يُبقي مزوّدَ الصلاحيات حيّاً ومحمَّلاً كما في التطبيق (ensurePermission`n        // يقرأ قيمتَه الحاليّة ولا ينتظرها).
        child: Consumer(builder: (context, ref, _) {
          ref.watch(currentUserPermissionsProvider);
          return const Scaffold(body: ReportsPicposScreen());
        }),
      ),
    ),
  ));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
  if (!requestBefore) {
    pendingPicposReport.request(
        categoryId: category, reportId: report, prefill: prefill);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }
}

void main() {
  setUp(pendingPicposReport.clear);

  testWidgets('🔴 طلبٌ بتعبئة قبل البناء ⇒ كشفُ العميل يُفتح بها', (tester) async {
    await _pump(tester, prefill: _prefill);
    final screen = tester
        .widget<PartyStatementPicposScreen>(find.byType(PartyStatementPicposScreen));
    expect(screen.prefill, same(_prefill));
    expect(screen.isSupplier, isFalse);
  });

  testWidgets('🔴 طلبٌ بتعبئة والشاشةُ معروضةٌ أصلاً (المستمِع) يمرّ أيضاً',
      (tester) async {
    await _pump(tester, prefill: _prefill, requestBefore: false);
    final screen = tester
        .widget<PartyStatementPicposScreen>(find.byType(PartyStatementPicposScreen));
    expect(screen.prefill, same(_prefill));
  });

  testWidgets('كشفُ المورد يُفتح بالتعبئة ونوعِه', (tester) async {
    await _pump(tester,
        prefill: _prefill,
        category: 'suppliers',
        report: 'sup_statement',
        requestBefore: false);
    final screen = tester
        .widget<PartyStatementPicposScreen>(find.byType(PartyStatementPicposScreen));
    expect(screen.prefill, same(_prefill));
    expect(screen.isSupplier, isTrue);
  });

  testWidgets('🔴 بلا تعبئة ⇒ يُفتح كما كان بلا prefill', (tester) async {
    await _pump(tester);
    final screen = tester
        .widget<PartyStatementPicposScreen>(find.byType(PartyStatementPicposScreen));
    expect(screen.prefill, isNull);
    expect(screen.partyId, isNull);
  });
}
