// ت1: سلامةُ المسجّل — لا معرّفَ مكرر، ولا مقياسَ يتضاعف بحبيبةٍ أدقّ منه.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

ReportDefinition _definition({
  String id = 'probe',
  String datasetId = 'sales_lines',
  List<String> columns = const ['document'],
  List<String> measures = const ['line_net_sales'],
  List<String> filters = const [],
  Map<String, Object> locked = const {},
}) =>
    ReportDefinition(
      id: id,
      section: ReportSection.sales,
      datasetId: datasetId,
      title: () => 'probe',
      subtitle: () => 'probe',
      timing: ReportTiming.period,
      columns: columns,
      measures: measures,
      sort: [ReportSort(columns.first)],
      filters: filters,
      locked: locked,
      permissions: const [PermissionCodes.reportsSales],
    );

ReportRegistry _with(List<ReportDefinition> definitions) => ReportRegistry(
      fields: reportFields(),
      measures: reportMeasures(),
      filters: reportFilters(),
      datasets: reportDatasets(),
      definitions: definitions,
    );

Matcher _throwsContract(String fragment) => throwsA(isA<ReportContractError>()
    .having((e) => e.toString(), 'message', contains(fragment)));

/// الرفضُ لأن القيمة تتكرر، لا لأن المصدر لا يعرض المقياس.
Matcher _throwsRepeats(String measureId) =>
    throwsA(isA<ReportContractError>().having((e) => e.toString(), 'message',
        matches(RegExp('measure $measureId .*repeats on grain'))));

void main() {
  // العناصرُ المحاسبيّة هنا من «الكاملة»؛ والافتراضيُّ في الاختبارات «لايت».
  EffectiveEdition.debugOverride = 'full';
  setUp(() => EffectiveEdition.debugOverride = 'full');
  tearDown(() => EffectiveEdition.debugOverride = null);
  final registry = ReportRegistry.standard;

  test('صفر معرّف مكرر في كل القوائم', () {
    void unique(String what, Iterable<String> ids) {
      expect(ids.toSet(), hasLength(ids.length), reason: what);
    }

    unique('definitions', reportDefinitions().map((d) => d.id));
    unique('fields', reportFields().map((f) => f.id));
    unique('measures', reportMeasures().map((m) => m.id));
    unique('filters', reportFilters().map((f) => f.id));
    unique('datasets', reportDatasets().map((d) => d.id));
  });

  test('معرّفُ تقريرٍ مكرر مرفوض عند بناء المسجّل', () {
    expect(() => _with([_definition(), _definition()]),
        _throwsContract('duplicate definition: probe'));
  });

  test('لا تقريران بالمحتوى نفسِه تحت اسمين', () {
    final seen = <String, String>{};
    for (final d in registry.definitions) {
      final locked = (d.locked.entries.map((e) => '${e.key}=${e.value}').toList()
            ..sort())
          .join(',');
      final signature = [
        d.datasetId,
        d.groupBy,
        d.columns,
        d.measures,
        locked,
        d.defaultComparison,
      ].join('|');
      expect(seen[signature], isNull,
          reason: '${d.id} هو ${seen[signature]} باسمٍ آخر');
      seen[signature] = d.id;
    }
  });

  group('الحبيبة', () {
    test('مقياسُ رأسٍ على حبيبة السطر مرفوض في التعريف', () {
      expect(() => _with([_definition(measures: ['sales_total'])]),
          _throwsRepeats('sales_total'));
    });

    test('ومتوسطُ الفاتورة مرفوضٌ عليها لأن بسطَه مقياسُ رأس', () {
      expect(() => _with([_definition(measures: ['average_invoice'])]),
          _throwsRepeats('average_invoice'));
    });

    test('ومقياسُ الرأس مرفوضٌ على حبيبة الدفعة كذلك', () {
      expect(
          () => _with([
                _definition(
                    datasetId: 'sales_payments', measures: ['sales_total']),
              ]),
          _throwsRepeats('sales_total'));
    });

    test('ومقياسُ السطر مرفوضٌ على حبيبة الدفعة: فرعان لأبٍ واحد', () {
      expect(
          () => _with([
                _definition(
                    datasetId: 'sales_payments', measures: ['sales_cost']),
              ]),
          _throwsRepeats('sales_cost'));
    });

    test('ومصدرٌ يصرّح بمقياس رأسٍ على سطرٍ مرفوضٌ من أصله', () {
      expect(
          () => ReportRegistry(
                fields: reportFields(),
                measures: reportMeasures(),
                filters: reportFilters(),
                datasets: const [
                  ReportDataset(
                    id: 'bad_lines',
                    grain: ReportGrain.salesLine,
                    basis: ReportBasis.documents,
                    fieldIds: ['document'],
                    measureIds: ['sales_tax'],
                    filterIds: [],
                  ),
                ],
                definitions: const [],
              ),
          _throwsRepeats('sales_tax'));
    });

    test('العدُّ المميَّز للفواتير مسموحٌ على السطر، والتجميعُ لأعلى مسموح', () {
      final m = {for (final x in reportMeasures()) x.id: x};
      expect(m['sales_count']!.fits(ReportGrain.salesLine, m), isTrue);
      expect(m['sales_cost']!.fits(ReportGrain.salesDocument, m), isTrue);
      expect(m['line_net_sales']!.fits(ReportGrain.salesLine, m), isTrue);
    });
  });

  test('حقلٌ أو فلترٌ أو مصدرٌ غيرُ معرّفٍ مرفوض', () {
    expect(() => _with([_definition(columns: ['no_such_field'])]),
        _throwsContract('no_such_field'));
    expect(() => _with([_definition(filters: ['no_such_filter'])]),
        _throwsContract('no_such_filter'));
    expect(() => _with([_definition(datasetId: 'no_such_dataset')]),
        _throwsContract('no_such_dataset'));
    expect(
        () => _with([
              _definition(locked: {'payment_method': 'gold'}),
            ]),
        _throwsContract('payment_method'));
  });

  group('الصلاحيات', () {
    test('كلُّ رمزٍ من السجل، والرموزُ الستة المقفلة لها تقاريرُ تحرسها', () {
      final known = PermissionCodes.masterList.map((p) => p['code']).toSet();
      final used = <String>{
        for (final d in registry.definitions) ...d.permissions,
        for (final m in registry.measures) ?m.permission,
      };
      expect(used.difference(known.cast<String>()), isEmpty);
      expect(
          used,
          containsAll([
            PermissionCodes.reportsCustomers,
            PermissionCodes.reportsInventory,
            PermissionCodes.reportsProducts,
            PermissionCodes.reportsProfit,
            PermissionCodes.reportsPurchases,
            PermissionCodes.reportsShifts,
          ]));
    });

    test('مقاييسُ التكلفة والربح برمز التكلفة، والرواتبُ برمزها', () {
      final m = {for (final x in reportMeasures()) x.id: x};
      for (final id in [
        'sales_cost', 'gross_profit', 'gross_margin', //
        'line_gross_profit', 'line_margin', 'stock_value', 'stock_unit_cost',
        'expected_profit', 'movement_value', 'batch_value', 'van_value',
        'consumed_cost', 'production_cost', 'turnover_cost',
      ]) {
        expect(m[id]!.permission, PermissionCodes.productsCostView, reason: id);
      }
      for (final id in ['gross_salary', 'salary_deductions', 'net_salary']) {
        expect(m[id]!.permission, PermissionCodes.hrPayrollView, reason: id);
      }
      expect(registry.report('payroll_report')!.permissions,
          contains(PermissionCodes.hrPayrollView));
    });

    test('النسبةُ لا تكشف ما تحجبه مكوّناتُها', () {
      final m = {for (final x in reportMeasures()) x.id: x};
      for (final x in m.values) {
        for (final part in [x.numerator, x.denominator]) {
          final needed = part == null ? null : m[part]!.permission;
          if (needed == null) continue;
          expect(x.permission, needed, reason: '${x.id} يكشف $part');
        }
      }
    });
  });

  test('الأقسام والتقارير المطلوبة في المرجع لها تعريف', () {
    const required = {
      ReportSection.sales: [
        'sales_main', 'sales_summary', 'sales_by_item', 'sales_by_branch', //
        'sales_by_rep', 'sales_by_customer', 'sales_by_payment',
        'sales_returns', 'sales_comparison',
      ],
      ReportSection.purchases: [
        'purch_main', 'purchases_by_item', 'purchases_by_supplier', //
        'purchases_by_branch', 'purchase_returns',
      ],
      ReportSection.inventory: [
        'inv_current', 'inv_movement', 'stock_valuation', 'stagnant_stock', //
        'low_stock',
      ],
      ReportSection.accounting: [
        'trial_balance', 'account_statement', 'income_statement', //
        'balance_sheet', 'tx_main',
      ],
      ReportSection.profit: [
        'gross_profit_report', 'profit_by_item', 'cost_center_profit', //
      ],
      ReportSection.parties: [
        'customer_balances', 'supplier_balances', 'cust_aging', 'sup_aging', //
        'rep_summary', 'rep_commissions',
      ],
      ReportSection.operations: [
        'production_orders', 'assets_register', 'assets_depreciation_report', //
        'attendance_report', 'payroll_report',
      ],
      ReportSection.control: ['a_ops', 'a_void'],
    };
    for (final section in required.entries) {
      for (final id in section.value) {
        expect(registry.report(id)?.section, section.key, reason: id);
      }
    }
    expect(required.keys.toSet(), ReportSection.values.toSet());
  });

  test('المبيعات التفصيلية بأعمدة الصورة ومؤشراتها الخمسة وترتيبها', () {
    final d = registry.report('sales_main')!;
    expect(d.columns.take(4), ['document', 'date', 'customer', 'branch']);
    expect(d.measures.take(3), ['sales_before_tax', 'sales_tax', 'sales_total']);
    expect(d.kpis, [
      'sales_total', 'sales_before_tax', 'sales_tax', 'sales_count', //
      'average_invoice',
    ]);
    expect(d.filters.take(2), ['branch', 'warehouse']);
    expect(
        d.filters,
        containsAll([
          'cost_center', 'customer', 'rep', 'payment_method', 'sale_type', //
          'shift', 'user', 'sales_status', 'currency',
        ]));
  });

  test('كلُّ نصٍّ معروضٍ له ترجمةٌ إنجليزية، ولا يتجمّد على لغة البناء', () {
    final english = (jsonDecode(File('assets/i18n/en.json').readAsStringSync())
            as Map<String, dynamic>)
        .cast<String, String>();
    addTearDown(() {
      I18nCatalog.setLocale(const Locale('ar', 'EG'));
      I18nCatalog.setCatalog(const {});
    });
    final labels = <String, String Function()>{
      for (final d in registry.definitions) 'title ${d.id}': d.title,
      for (final d in registry.definitions) 'subtitle ${d.id}': d.subtitle,
      for (final f in reportFields()) 'field ${f.id}': f.label,
      for (final m in reportMeasures()) 'measure ${m.id}': m.label,
      for (final f in reportFilters()) 'filter ${f.id}': f.label,
      for (final f in reportFilters())
        for (final o in f.options) 'option ${f.id}.${o.value}': o.label,
      for (final s in ReportSection.values) 'section $s': () => s.label,
    };
    final arabic = {for (final e in labels.entries) e.key: e.value()};
    I18nCatalog.setCatalog(english);
    I18nCatalog.setLocale(const Locale('en'));
    final hasArabic = RegExp('[\u0600-\u06FF]');
    for (final e in labels.entries) {
      expect(arabic[e.key], matches(hasArabic), reason: e.key);
      expect(e.value(), isNot(matches(hasArabic)), reason: e.key);
    }
  });
}
