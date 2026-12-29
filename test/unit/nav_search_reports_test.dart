// بحثُ الشريط يجب أن يبلغ **ما داخلَ** الشاشات — بلاغُ المالك 2026-09-12:
// «خانة البحث فى القائمة لا تظهر البحث عن الشاشات الداخلية مثل شاشات
// التقارير».
//
// المداخلُ تُشتَقُّ من مسجّل التقارير نفسِه لا من كلماتٍ مكتوبةٍ بيد: تقريرٌ
// يُضاف إلى المسجّل يصير قابلاً للبحث بلا أن يذكره أحد.

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/domain/models/nav_search.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/providers/pending_picpos_report.dart';
import 'package:picpos_erp/presentation/shell/report_category_nav.dart';

final _reportsIndex = ScreenId.reports.navigationIndex;
final _reports = [...ReportRegistry.standard.definitions];

List<NavSearchEntry> _entries({
  String query = '',
  List<ReportDefinition>? reports,
}) =>
    reportSearchEntries(
      reportsScreenIndex: _reportsIndex,
      reports: reports ?? _reports,
      query: query,
    );

void main() {
  test('كلُّ قسمٍ وكلُّ تقريرٍ مدخلٌ واحد، ولا مدخلَ مكرر', () {
    final entries = _entries();
    expect(_reports.length, greaterThanOrEqualTo(70));
    expect(entries, hasLength(_reports.length + ReportSection.values.length));
    expect(entries.map((e) => e.reportId).nonNulls.toSet(),
        {for (final r in _reports) r.id});
    // الاسمُ وقسمُه معاً لا يتكرران: لا مدخلان لا يُفرَّق بينهما.
    final seen = {for (final e in entries) (e.label, e.parentLabel)};
    expect(seen, hasLength(entries.length));
  });

  test('وكلُّها تحمل فهرسَ شاشة التقارير — فالنقرةُ لها وجهة', () {
    for (final e in _entries(query: '5')) {
      expect(e.index, _reportsIndex, reason: e.label);
    }
  });

  test('ومدخلُ التقرير يحمل قسمَه ومعرّفَه، ومدخلُ القسم بلا تقرير', () {
    final r = ReportRegistry.standard.report('sales_main')!;
    final report = _entries().firstWhere((e) => e.reportId == r.id);
    expect((report.reportCategoryId, report.label, report.parentLabel),
        ('sales', r.title(), ReportSection.sales.label));
    final section =
        _entries().firstWhere((e) => e.label == ReportSection.sales.label);
    expect((section.kind, section.reportCategoryId, section.reportId),
        (NavSearchKind.reportCategory, 'sales', null));
  });

  test('والمحجوبُ لا يدخل البحثَ، ولا المستندُ لمن لا تقريرَ له', () {
    final one = [ReportRegistry.standard.report('sales_main')!];
    final entries = _entries(reports: one);
    expect(entries.map((e) => e.reportId).nonNulls, ['sales_main']);
    expect(_entries(reports: const [], query: '100457'), isEmpty);
  });

  test('ورقمُ المستند مدخلٌ يطلبه من المركز، ولا يقول إنه موجود', () {
    final hits =
        searchNavEntries('100457', _entries(query: '100457'));
    final hit = hits.singleWhere((h) => h.reportCategoryId == kReportDocumentRequest);
    expect(hit.reportId, '100457');
    expect(hit.label, contains('100457'));
    expect(
        _entries(query: 'مبيعات')
            .where((e) => e.reportCategoryId == kReportDocumentRequest),
        isEmpty);
  });

  test('والترتيبُ يضع الشاشةَ ثمّ القسمَ ثمّ التقرير', () {
    final hits = searchNavEntries('المبيعات', [
      const NavSearchEntry(index: 17, label: 'فواتير المبيعات', group: 'sales'),
      ..._entries(),
    ]);
    expect(hits.first.kind, NavSearchKind.screen,
        reason: 'تقريرٌ سبق شاشةً تطابق اسمُها');
    final firstSection =
        hits.indexWhere((h) => h.kind == NavSearchKind.reportCategory);
    final firstReport = hits.indexWhere((h) => h.kind == NavSearchKind.report);
    expect(firstSection, greaterThan(-1));
    expect(firstReport, greaterThan(firstSection));
  });

  test('ووصفُ التقرير يُبحَث فيه لا عنوانُه وحدَه', () {
    final r = ReportRegistry.standard.report('rep_coverage')!;
    final hits = searchNavEntries('آخر زيارة', _entries());
    expect(hits.map((h) => h.reportId), contains(r.id),
        reason: 'الوصفُ «${r.subtitle()}» غيرُ مفهرس');
  });

  test('ومدخلُ التقرير مطابقةُ اسمٍ لا مطابقةُ كلمة', () {
    final title = ReportRegistry.standard.report('sales_main')!.title();
    final hit = searchNavEntries(title, _entries())
        .firstWhere((h) => h.label == title);
    expect(hit.matchedInLabel, isTrue);
  });
}
