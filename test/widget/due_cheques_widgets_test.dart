// «شيكات مستحقة خلال 7 أيام» في بطاقة مؤشرات المتابعة (المالية) ولوحة تنبيهات
// الرئيسية: تظهر بالصلاحية والعدد فقط، وتختفي بلا الصلاحية أو بلا شيكات.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/finance_dashboard_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/due_cheques_summary.dart';
import 'package:picpos_erp/domain/models/finance_dashboard_models.dart';
import 'package:picpos_erp/domain/models/finance_dashboard_rows.dart';
import 'package:picpos_erp/presentation/dashboard_picpos/widgets/home_alerts_panel.dart';
import 'package:picpos_erp/presentation/finance_performance_picpos/finance_follow_up_card.dart';

Future<void> _pump(
  WidgetTester t,
  Widget child, {
  required FinanceResult<DueChequesSummary> cheques,
  Size size = const Size(1366, 900),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        financeDueChequesProvider.overrideWith((ref) async => cheques),
        homeDueChequesProvider.overrideWith((ref) async => cheques),
        financeFollowUpProvider.overrideWith(
          (ref) async => const FinanceData(
            FinanceFollowUp(
              parties: PartyBalanceTotals(
                receivables: 10,
                payables: 5,
                overdueReceivables: 0,
                overduePayables: 0,
              ),
              pendingApprovals: 0,
            ),
          ),
        ),
        homePartyBalancesProvider.overrideWith(
          (ref) async => const FinanceLocked(),
        ),
        userAllowedScreensProvider.overrideWith((ref) async => const <int>[]),
        hasPermissionProvider.overrideWith((ref, code) async => false),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  const some = FinanceData(DueChequesSummary(count: 3, total: 350));

  testWidgets('بطاقة المتابعة: صف الشيكات المستحقة بالعدد والمجموع', (t) async {
    await _pump(t, const FinanceFollowUpCard(), cheques: some);
    final row = find.byKey(const Key('finance_due_cheques_row'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('3')),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('بطاقة المتابعة: بلا شيكات مستحقة العدد صفر والبطاقة تعمل',
      (t) async {
    await _pump(
      t,
      const FinanceFollowUpCard(),
      cheques: const FinanceData(DueChequesSummary.empty),
    );
    final row = find.byKey(const Key('finance_due_cheques_row'));
    expect(
      find.descendant(of: row, matching: find.text('0')),
      findsOneWidget,
    );
  });

  testWidgets('لوحة التنبيهات: صف الشيكات يظهر بالعدد', (t) async {
    await _pump(t, const HomeAlertsPanel(), cheques: some);
    expect(find.byKey(const Key('home_alert_due_cheques')), findsOneWidget);
    expect(find.textContaining('3'), findsWidgets);
  });

  testWidgets('لوحة التنبيهات: بلا الصلاحية (FinanceLocked) لا صف', (t) async {
    await _pump(t, const HomeAlertsPanel(), cheques: const FinanceLocked());
    expect(find.byKey(const Key('home_alert_due_cheques')), findsNothing);
  });

  testWidgets('لوحة التنبيهات: العدد صفر لا صف', (t) async {
    await _pump(
      t,
      const HomeAlertsPanel(),
      cheques: const FinanceData(DueChequesSummary.empty),
    );
    expect(find.byKey(const Key('home_alert_due_cheques')), findsNothing);
  });

  for (final w in [1024.0, 1920.0]) {
    testWidgets('بلا فيض عند عرض ${w.toInt()}', (t) async {
      await _pump(
        t,
        const FinanceFollowUpCard(),
        cheques: some,
        size: Size(w, 800),
      );
      expect(t.takeException(), isNull);
    });
  }
}
