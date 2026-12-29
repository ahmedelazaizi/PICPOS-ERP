import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_dialog_parts.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../filters/report_menu_button.dart';
import '../shell/report_session.dart';
import '../shell/reports_center_controller.dart';
import 'report_analysis_parts.dart';
import 'report_breakdown.dart';

/// «التحليل البياني»: مقياس من مقاييس الجدول مقسَّماً بحقل، بالفلاتر والبحث
/// أنفسهما. أعمدة للزمن، وأشرطة لما سواه.
///
/// مجموع الرسم هو إجمالي الجدول: ما لا يتسع له الرسم يُجمع في «أخرى».
class ReportChartView extends StatelessWidget {
  const ReportChartView({
    super.key,
    required this.controller,
    required this.session,
    this.onDrill,
  });

  final ReportsCenterController controller;
  final ReportSession session;

  /// يفتح تفاصيل الشريط المضغوط، للحقول التي يبدأ منها مسار.
  final void Function(ReportField by, BreakdownItem item)? onDrill;

  static const int _bars = 12;

  @override
  Widget build(BuildContext context) {
    final source = ReportBreakdowns(controller.registry, session);
    final state = session.analysis;
    final by = source.dimension(state.chartBy);
    final measure = source.measure(state.chartMeasure, source.chartMeasures);
    if (by == null || measure == null) {
      return PicPosEmptyState(
        icon: PhosphorIconsBold.chartBar,
        title: tr('لا رسم لهذا التقرير'),
        hint: tr('أظهر في الجدول عموداً للتقسيم ومقياساً له إجمالي.'),
      );
    }
    final key = source.queryKey(by, null);
    final future = state.query(
        key,
        () => controller
            .analyse(source.request(by))
            .then((r) => source.read(r, by)));
    final menus = [
      ReportMenuButton<ReportField>(
        key: const Key('report_chart_by'),
        icon: PhosphorIconsBold.rows,
        label: tr('حسب: {field}', {'field': by.label()}),
        options: {for (final f in source.dimensions) f: f.label()},
        selected: by,
        onPick: (f) {
          state.chartBy = f.id;
          controller.analysisChanged();
        },
      ),
      ReportMenuButton<ReportMeasure>(
        key: const Key('report_chart_measure'),
        icon: PhosphorIconsBold.hash,
        label: tr('المقياس: {name}', {'name': measure.label()}),
        options: {for (final m in source.chartMeasures) m: m.label()},
        selected: measure,
        onPick: (m) {
          state.chartMeasure = m.id;
          controller.analysisChanged();
        },
      ),
    ];
    return ReportFutureView<Breakdown>(
      future: future,
      onRetry: () {
        state.forget(key);
        controller.analysisChanged();
      },
      builder: (context, data) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReportAnalysisBar(
            menus: menus,
            trailing: ReportAnalysisTotal(
              key: const Key('report_chart_total'),
              label: tr('المجموع'),
              value: data.format.measure(measure, data.totals[measure.id]),
              unit: measure.type == ReportValueType.money
                  ? data.currencyCode
                  : null,
            ),
          ),
          ?_note(context, data, measure),
          Expanded(
            child: data.items.isEmpty
                ? PicPosEmptyState(
                    icon: PhosphorIconsBold.chartBar,
                    title: tr('لا توجد نتائج'),
                  )
                : ReportBreakdowns.isTime(by)
                    ? _Columns(
                        items: source.timeline(data, by, measure),
                        measure: measure,
                        format: data.format.measure,
                      )
                    : _barList(data, by, measure),
          ),
        ],
      ),
    );
  }

  Widget _barList(Breakdown data, ReportField by, ReportMeasure measure) {
    final (:top, :others, :othersTotal) = topOf(data, measure.id, _bars);
    final drill = controller.drillPathOf(session).startsAt(by.id)
        ? onDrill
        : null;
    final peak = [
      for (final i in top) (i.totals[measure.id] ?? 0).abs(),
      othersTotal.abs(),
    ].fold<num>(0, math.max);
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      children: [
        for (final i in top)
          _Bar(
            key: ValueKey('report_bar_${i.key}'),
            label: i.label,
            value: i.totals[measure.id] ?? 0,
            text: data.format.measure(measure, i.totals[measure.id]),
            peak: peak,
            onTap: drill == null ? null : () => drill(by, i),
          ),
        if (others > 0)
          _Bar(
            key: const Key('report_bar_others'),
            label: tr('أخرى ({count})', {'count': others}),
            value: othersTotal,
            text: data.format.measure(measure, othersTotal),
            peak: peak,
            quiet: true,
          ),
      ],
    );
  }

  /// متى لا يساوي الرسم الجدول، ولماذا.
  Widget? _note(BuildContext context, Breakdown data, ReportMeasure measure) {
    final total = data.totals[measure.id];
    final table = session.result?.totals[measure.id];
    if (table != null && table != total) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          Expanded(
            child: PicPosDialogBanner(
              icon: PhosphorIconsBold.clockCounterClockwise,
              text: tr('تغيرت البيانات بعد عرض الجدول، فالإجماليان مختلفان.'),
              color: context.picposInk(PicPosTone.warn),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            key: const Key('report_chart_refresh'),
            onPressed: controller.retry,
            child: Text(tr('تحديث')),
          ),
        ]),
      );
    }
    final sum = data.items
        .fold<num>(0, (sum, i) => sum + (i.totals[measure.id] ?? 0));
    if (measure.aggregation != ReportAggregation.count || sum == total) {
      return null;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      child: Text(
        tr('المستند الواحد قد يُعدّ في أكثر من شريط، ويُعدّ في المجموع مرة واحدة.'),
        style: TextStyle(
          fontSize: FontScale.caption,
          fontWeight: FontWeight.w600,
          color: context.picposMuted,
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    super.key,
    required this.label,
    required this.value,
    required this.text,
    required this.peak,
    this.quiet = false,
    this.onTap,
  });

  final String label;
  final num value;
  final String text;
  final num peak;
  final bool quiet;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 32,
          child: Row(children: [
            Expanded(flex: 3, child: _name(context)),
            const SizedBox(width: 10),
            Expanded(flex: 9, child: _track(context)),
            const SizedBox(width: 10),
            SizedBox(
              width: 112,
              child: Text(
                picposSigned(text),
                maxLines: 1,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: FontScale.bodySmall,
                  fontWeight: FontWeight.w800,
                  color: context.picposText,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ]),
        ),
      );

  Widget _name(BuildContext context) => Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 600),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: FontScale.bodySmall,
            fontWeight: FontWeight.w700,
            color: onTap == null ? context.picposText : context.picposBrandInk,
          ),
        ),
      );

  Widget _track(BuildContext context) => Container(
        height: 16,
        alignment: AlignmentDirectional.centerStart,
        decoration: BoxDecoration(
          color: context.picposField,
          borderRadius: BorderRadius.circular(5),
        ),
        child: FractionallySizedBox(
          widthFactor: peak == 0 ? 0 : (value.abs() / peak).clamp(0.0, 1.0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: value < 0
                  ? context.picposInk(PicPosTone.bad)
                  : quiet
                      ? context.picposMuted
                      : context.picposBrandInk,
              borderRadius: BorderRadius.circular(5),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      );
}

/// أعمدة زمنية حول خط صفر، أقدمها في بداية السطر. القيمة فوق العمود حين
/// تتسع، وفي التلميح دائماً.
class _Columns extends StatelessWidget {
  const _Columns({
    required this.items,
    required this.measure,
    required this.format,
  });

  final List<BreakdownItem> items;
  final ReportMeasure measure;
  final String Function(ReportMeasure measure, num? value) format;

  static const double _label = 20;
  static const double _dateWidth = 78;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
        child: LayoutBuilder(builder: (context, constraints) {
          final values = [for (final i in items) i.totals[measure.id] ?? 0];
          final high = values.fold<num>(0, math.max);
          final low = values.fold<num>(0, math.min);
          final span = high == low ? 1 : high - low;
          final slot = constraints.maxWidth / items.length;
          final plot = constraints.maxHeight - 2 * _label;
          final zero = _label + plot * (high / span);
          // تاريخ لكل عمود حين يتسع، وإلا فلكل عدة أعمدة.
          final every = math.max(1, (_dateWidth / slot).ceil());
          final small = TextStyle(
            fontSize: FontScale.micro,
            fontWeight: FontWeight.w700,
            color: context.picposMuted,
          );
          return Stack(children: [
            PositionedDirectional(
              start: 0,
              end: 0,
              top: zero,
              child: Container(height: 1, color: context.picposHairline),
            ),
            for (final (n, item) in items.indexed) ...[
              _column(context, item, values[n], n * slot, slot, zero,
                  plot * (values[n].abs() / span)),
              if (every == 1 && values[n] != 0)
                PositionedDirectional(
                  start: n * slot,
                  width: slot,
                  top: values[n] > 0
                      ? zero - plot * (values[n] / span) - _label + 3
                      : zero + plot * (values[n].abs() / span),
                  child: Text(
                    picposSigned(format(measure, values[n])),
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: small.copyWith(color: context.picposText),
                  ),
                ),
              if (n % every == 0 && n + every <= items.length)
                PositionedDirectional(
                  start: n * slot,
                  width: slot * every,
                  bottom: 0,
                  child: Text(
                    item.label,
                    maxLines: 1,
                    textAlign: every == 1 ? TextAlign.center : TextAlign.start,
                    style: small,
                  ),
                ),
            ],
          ]);
        }),
      );

  Widget _column(
    BuildContext context,
    BreakdownItem item,
    num value,
    double start,
    double slot,
    double zero,
    double height,
  ) =>
      PositionedDirectional(
        key: ValueKey('report_column_bar_${item.label}'),
        start: start + slot * .15,
        width: slot * .7,
        top: value > 0 ? zero - height : zero,
        height: math.max(1, height),
        child: Tooltip(
          message: '${item.label}\n${picposSigned(format(measure, value))}',
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: value < 0
                  ? context.picposInk(PicPosTone.bad)
                  : context.picposBrandInk,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      );
}
