import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../filters/report_filter_bar.dart';
import '../filters/report_menu_button.dart';
import '../grid/report_value_format.dart';
import '../shell/report_session.dart';
import '../shell/reports_center_controller.dart';
import 'report_analysis_parts.dart';
import 'report_breakdown.dart';

/// «المقارنة»: الفترة مع السابقة أو مع مثلها من العام الماضي، أو السجلات
/// بعضها ببعض (فرع بفرع، ومركز تكلفة بآخر).
///
/// المرجعي صفر ← «غير قابلة للاحتساب»، لا صفر ولا 100%.
class ReportComparisonView extends StatelessWidget {
  const ReportComparisonView({
    super.key,
    required this.controller,
    required this.session,
  });

  final ReportsCenterController controller;
  final ReportSession session;

  ReportPeriod? get _period => session.applied!.period;

  /// `null` = بين السجلات، وهو وحده المتاح لتقرير بلا فترة.
  ReportComparison? get _reference =>
      _period == null ? null : session.analysis.reference;

  @override
  Widget build(BuildContext context) {
    final source = ReportBreakdowns(controller.registry, session);
    final state = session.analysis;
    final reference = _reference;
    // يوم من فترة لا نظير له في الأخرى، فالمقارنة بالسجلات لا بالأيام.
    final by = source.dimension(state.compareBy, time: false);
    final measure = source.measure(state.compareMeasure, source.measures);
    if (measure == null || reference == null && by == null) {
      return PicPosEmptyState(
        icon: PhosphorIconsBold.arrowsLeftRight,
        title: tr('لا مقارنة لهذا التقرير'),
        hint: tr('أظهر في الجدول عموداً للتقسيم ومقياساً له إجمالي.'),
      );
    }
    final before = reference?.referenceFor(_period!);
    final keys = [
      source.queryKey(by, null),
      if (before != null) source.queryKey(by, before),
    ];
    Future<Breakdown> load(String key, [ReportPeriod? period]) => state.query(
        key,
        () => controller
            .analyse(source.request(by, period: period))
            .then((r) => source.read(r, by)));
    final both = 'both|${keys.join('|')}';
    return ReportFutureView<(Breakdown, Breakdown?)>(
      future: state.query(
          both,
          () async => (
                await load(keys.first),
                before == null ? null : await load(keys.last, before),
              )),
      onRetry: () {
        [...keys, both].forEach(state.forget);
        controller.analysisChanged();
      },
      builder: (context, data) => data.$2 == null
          ? _records(source, data.$1, by!, measure)
          : _periods(source, data.$1, data.$2!, by, measure, before!),
    );
  }

  Widget _periods(
    ReportBreakdowns source,
    Breakdown current,
    Breakdown before,
    ReportField? by,
    ReportMeasure measure,
    ReportPeriod reference,
  ) {
    String amount(num? v) => current.format.measure(measure, v);
    ReportMiniRow row(ComparisonRow r) => ReportMiniRow([
          r.label,
          amount(r.current),
          amount(r.reference),
          _signed(r.difference, amount),
          r.change(measure),
        ]);
    return _page(
      source,
      by,
      measure,
      table: ReportMiniTable(
        key: const Key('report_comparison_table'),
        columns: [
          ReportMiniColumn(by?.label() ?? '', flex: 3, numeric: false),
          ReportMiniColumn(_range(_period!), flex: 3),
          ReportMiniColumn(_range(reference), flex: 3),
          ReportMiniColumn(tr('الفرق'), flex: 2),
          ReportMiniColumn(tr('نسبة التغير'), flex: 2),
        ],
        rows: [
          for (final r in comparePeriods(current, before, measure)) row(r),
        ],
        total: row(ComparisonRow(
          label: tr('الإجمالي العام'),
          current: current.totals[measure.id],
          reference: before.totals[measure.id],
        )),
      ),
    );
  }

  Widget _records(
    ReportBreakdowns source,
    Breakdown current,
    ReportField by,
    ReportMeasure measure,
  ) {
    final ranked = current.ranked(measure.id);
    if (ranked.isEmpty) {
      return PicPosEmptyState(
        icon: PhosphorIconsBold.arrowsLeftRight,
        title: tr('لا توجد نتائج'),
      );
    }
    final base = ranked
            .where((i) => i.key == session.analysis.compareBase)
            .firstOrNull ??
        ranked.first;
    final total = current.totals[measure.id];
    final hasShares = measure.aggregation == ReportAggregation.sum ||
        measure.aggregation == ReportAggregation.balance;
    String amount(num? v) => current.format.measure(measure, v);
    String share(num? value) {
      if (value == null || total == null) return ReportValueFormat.empty;
      final points =
          shareBasisPoints(wholeOf(measure, value), wholeOf(measure, total));
      return points == null ? reportNotCalculable : formatBasisPoints(points);
    }

    ReportMiniRow row(BreakdownItem i) {
      final compared = ComparisonRow(
        label: i.label,
        current: i.totals[measure.id],
        reference: base.totals[measure.id],
      );
      final isBase = i.key == base.key;
      return ReportMiniRow([
        i.label,
        amount(compared.current),
        if (hasShares) share(compared.current),
        isBase
            ? ReportValueFormat.empty
            : _signed(compared.difference, amount),
        isBase ? tr('المرجع') : compared.change(measure),
      ]);
    }

    return _page(
      source,
      by,
      measure,
      base: ReportMenuButton<Object>(
        key: const Key('report_compare_base'),
        icon: PhosphorIconsBold.target,
        label: tr('المرجع: {name}', {'name': base.label}),
        options: {for (final i in ranked) i.key: i.label},
        selected: base.key,
        onPick: (key) => _set(() => session.analysis.compareBase = key),
      ),
      table: ReportMiniTable(
        key: const Key('report_comparison_table'),
        columns: [
          ReportMiniColumn(by.label(), flex: 3, numeric: false),
          ReportMiniColumn(measure.label(), flex: 2),
          if (hasShares) ReportMiniColumn(tr('الحصة من الإجمالي'), flex: 2),
          ReportMiniColumn(tr('الفرق عن المرجع'), flex: 2),
          ReportMiniColumn(tr('نسبة الفرق'), flex: 2),
        ],
        rows: [for (final i in ranked) row(i)],
        total: ReportMiniRow([
          tr('الإجمالي العام'),
          amount(total),
          if (hasShares) share(total),
          '',
          '',
        ]),
      ),
    );
  }

  Widget _page(
    ReportBreakdowns source,
    ReportField? by,
    ReportMeasure measure, {
    required Widget table,
    Widget? base,
  }) {
    final state = session.analysis;
    final reference = _reference;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReportAnalysisBar(menus: [
          if (_period != null)
            ReportMenuButton<ReportComparison?>(
              key: const Key('report_compare_reference'),
              icon: PhosphorIconsBold.arrowsLeftRight,
              label: reference == null
                  ? tr('بين السجلات')
                  : reportComparisonLabel(reference),
              options: {
                for (final c in ReportComparison.values)
                  c: reportComparisonLabel(c),
                if (by != null) null: tr('بين السجلات'),
              },
              selected: reference,
              onPick: (c) => _set(() => state.reference = c),
            ),
          if (by != null)
            ReportMenuButton<ReportField>(
              key: const Key('report_compare_by'),
              icon: PhosphorIconsBold.rows,
              label: tr('حسب: {field}', {'field': by.label()}),
              options: {
                for (final f in source.dimensions)
                  if (!ReportBreakdowns.isTime(f)) f: f.label(),
              },
              selected: by,
              onPick: (f) => _set(() {
                state
                  ..compareBy = f.id
                  ..compareBase = null;
              }),
            ),
          ReportMenuButton<ReportMeasure>(
            key: const Key('report_compare_measure'),
            icon: PhosphorIconsBold.hash,
            label: tr('المقياس: {name}', {'name': measure.label()}),
            options: {for (final m in source.measures) m: m.label()},
            selected: measure,
            onPick: (m) => _set(() => state.compareMeasure = m.id),
          ),
          ?base,
        ]),
        Expanded(child: table),
      ],
    );
  }

  void _set(VoidCallback change) {
    change();
    controller.analysisChanged();
  }

  static String _signed(num? value, String Function(num?) format) =>
      value != null && value > 0 ? '+${format(value)}' : format(value);

  /// معزولة الاتجاه: بلا هذا ينقلب أول الفترة وآخرها في السطر العربي.
  static String _range(ReportPeriod p) =>
      '\u2066${ReportValueFormat.day(p.from)} – ${ReportValueFormat.day(p.to)}\u2069';
}
