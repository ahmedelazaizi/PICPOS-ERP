// اختبارُ سطحٍ لأقسام التقارير في الشريط — بلاغُ المالك 2026-09-12:
// «شاشة التقارير موجود اختيارها ولكن ليس تحتها باقى الشاشات الداخليه».
//
// السؤالُ الوحيدُ المُجدي: **أنقر رأساً فهل يظهر تقريرٌ تحته؟** والمصدرُ منذ
// ت15 مسجّلُ مركز التقارير مُرشَّحاً بصلاحيات المستخدم.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/report_center_providers.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/shell/report_category_nav.dart';

final _environment = ReportEnvironment(
  isLite: false,
  featureEnabled: (_) => true,
  eInvoicePlatform: null,
);

/// الشريطُ الجانبيّ أرضيّتُه داكنةٌ وألوانُ الودجت بيضاءُ الشفافية، فتُوضَع
/// في حاضنٍ داكنٍ كما في الشلّ — وإلّا صار الفحصُ يقرأ نصّاً غيرَ مرئيّ.
Future<void> _pump(
  WidgetTester tester,
  void Function(String, String?) onOpen, {
  bool Function(String code)? can,
  bool lite = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        reportMenuAccessProvider
            .overrideWith((ref) async => ReportAccess(can: can ?? (_) => true)),
        reportEnvironmentProvider.overrideWith((ref) async => lite
            ? ReportEnvironment(
                isLite: true,
                featureEnabled: (_) => false,
                eInvoicePlatform: null)
            : _environment),
      ],
      child: MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: const Color(0xFF0F1629),
            body: SizedBox(
              width: 240,
              child: SingleChildScrollView(
                child: ReportCategoryNav(onOpen: onOpen),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<ReportDefinition> _in(ReportSection section) => [
      for (final r in ReportRegistry.standard
          .available(ReportAccess(can: (_) => true), _environment))
        if (r.section == section) r,
    ];

void main() {
  const sales = ReportSection.sales;

  testWidgets('رؤوسُ الأقسام الثمانية تُرسَم، ولا تقريرَ قبل النقر',
      (tester) async {
    await _pump(tester, (_, _) {});
    expect(ReportSection.values, hasLength(8));
    for (final s in ReportSection.values) {
      expect(find.text(s.label), findsOneWidget, reason: s.name);
    }
    for (final r in _in(sales)) {
      expect(find.text(r.title()), findsNothing, reason: r.id);
    }
  });

  testWidgets('ونقرُ الرأس يُظهر تقاريرَه — عينُ ما بلّغ عنه المالك',
      (tester) async {
    await _pump(tester, (_, _) {});
    await tester.tap(find.text(sales.label));
    await tester.pumpAndSettle();
    expect(_in(sales), isNotEmpty);
    for (final r in _in(sales)) {
      expect(find.text(r.title()), findsOneWidget, reason: r.id);
    }
  });

  testWidgets('ونقرُ تقريرٍ يُبلِّغ القسمَ والتقرير', (tester) async {
    final opened = <String>[];
    await _pump(tester, (c, r) => opened.add('$c/$r'));
    await tester.tap(find.text(sales.label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_in(sales).first.title()));
    await tester.pumpAndSettle();
    expect(opened, ['sales/${_in(sales).first.id}']);
  });

  testWidgets('رأسٌ واحدٌ مفتوحٌ في الحين، وإعادةُ النقر تطويه',
      (tester) async {
    await _pump(tester, (_, _) {});
    const other = ReportSection.inventory;
    final a = _in(sales).first.title(), b = _in(other).first.title();

    await tester.tap(find.text(sales.label));
    await tester.pumpAndSettle();
    expect(find.text(a), findsOneWidget);

    await tester.tap(find.text(other.label));
    await tester.pumpAndSettle();
    expect(find.text(a), findsNothing,
        reason: 'الأوّلُ بقي مفتوحاً فتراكمت الرؤوسُ في شريطٍ ضيّق');
    expect(find.text(b), findsOneWidget);

    await tester.tap(find.text(other.label));
    await tester.pumpAndSettle();
    expect(find.text(b), findsNothing);
  });

  testWidgets('قسمٌ لا يفتح المستخدمُ منه تقريراً لا يُذكر، والمحجوبُ كذلك',
      (tester) async {
    await _pump(
      tester,
      (_, _) {},
      can: (c) =>
          c == PermissionCodes.reportsView || c == PermissionCodes.reportsSales,
    );
    expect(find.text(sales.label), findsOneWidget);
    expect(find.text(ReportSection.purchases.label), findsNothing);
    expect(find.text(ReportSection.profit.label), findsNothing);
    await tester.tap(find.text(sales.label));
    await tester.pumpAndSettle();
    final byItem = ReportRegistry.standard.report('sales_by_item')!;
    expect(find.text(byItem.title()), findsNothing,
        reason: 'مبيعاتُ الأصناف تلزمها reports_products');
  });

  testWidgets('«لايت»: لا قوائمَ ماليةً ولا مطابقاتٍ في الشريط',
      (tester) async {
    await _pump(tester, (_, _) {}, lite: true);
    await tester.tap(find.text(ReportSection.accounting.label));
    await tester.pumpAndSettle();
    for (final id in ['trial_balance', 'income_statement', 'tx_vat_recon']) {
      final title = ReportRegistry.standard.report(id)!.title();
      expect(find.text(title), findsNothing, reason: id);
    }
  });
}
