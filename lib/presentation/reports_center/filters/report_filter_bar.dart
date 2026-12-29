import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../grid/report_value_format.dart';
import '../shell/report_session.dart';
import '../shell/reports_center_controller.dart';
import 'report_advanced_filters.dart';
import 'report_field_box.dart';
import 'report_filter_draft.dart';
import 'report_filter_field.dart';
import 'report_menu_button.dart';

/// عنوان التقرير وفلاتره الأساسية وزر «عرض التقرير».
///
/// الفترة والفرع والمستودع والإلزامي هنا، والبقية في «تصفية متقدمة».
class ReportFilterBar extends StatelessWidget {
  const ReportFilterBar({
    super.key,
    required this.controller,
    required this.session,
  });

  final ReportsCenterController controller;
  final ReportSession session;

  ReportDefinition get _definition => session.definition;
  ReportFilterDraft get _draft => session.draft;

  bool _isBasic(ReportFilter filter) =>
      filter.id == kBranchFilterId ||
      filter.id == 'warehouse' ||
      _definition.requiredFilters.contains(filter.id);

  bool _isInvalid(String subject) =>
      session.issues.any((i) => i.subject == subject);

  @override
  Widget build(BuildContext context) {
    final filters = controller.filtersOf(_definition);
    final basic = filters.where(_isBasic).toList();
    final advanced = filters.where((f) => !_isBasic(f)).toList();
    return PicPosBox(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _heading(context, advanced),
          const SizedBox(height: 2),
          _Tiles(children: [
            ..._timing(context),
            for (final f in basic)
              ReportFilterField(
                key: ValueKey('report_filter_${f.id}'),
                controller: controller,
                filter: f,
                draft: _draft,
                onChanged: controller.setDraft,
                required: _definition.requiredFilters.contains(f.id),
                invalid: _isInvalid(f.id),
              ),
            _runButton(),
          ]),
          if (_note(context) case final Widget note) ...[
            const SizedBox(height: 6),
            note,
          ],
        ],
      ),
    );
  }

  Widget _heading(BuildContext context, List<ReportFilter> advanced) {
    final active =
        advanced.where((f) => _draft.valuesOf(f.id).isNotEmpty).length;
    return Row(
      children: [
        Expanded(
          child: Tooltip(
            message: _definition.subtitle(),
            child: Text(
              _definition.title(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: FontScale.title,
                fontWeight: FontWeight.w800,
                color: context.picposText,
              ),
            ),
          ),
        ),
        if (_definition.timing == ReportTiming.period) ...[
          _PeriodMenu(onPick: (p) {
            final period = p.resolve(controller.today);
            controller
                .setDraft(_draft.withPeriod(from: period.from, to: period.to));
          }),
          _ComparisonMenu(
            selected: _draft.comparison,
            onPick: (c) => controller.setDraft(_draft.withComparison(c)),
          ),
        ],
        if (advanced.isNotEmpty)
          TextButton.icon(
            key: const Key('report_advanced_filters'),
            onPressed: () => _openAdvanced(context, advanced),
            icon: const Icon(PhosphorIconsBold.funnel, size: IconScale.small),
            label: Text(active == 0
                ? tr('تصفية متقدمة')
                : '${tr('تصفية متقدمة')} ($active)'),
          ),
        TextButton.icon(
          key: const Key('report_reset_filters'),
          onPressed: controller.resetFilters,
          icon: const Icon(PhosphorIconsBold.arrowCounterClockwise,
              size: IconScale.small),
          label: Text(tr('إعادة ضبط')),
        ),
      ],
    );
  }

  Future<void> _openAdvanced(
    BuildContext context,
    List<ReportFilter> filters,
  ) async {
    final result = await showReportAdvancedFilters(
      context,
      controller: controller,
      filters: filters,
      draft: _draft,
    );
    if (result == null) return;
    controller.setDraft(result.draft);
    if (result.run) await controller.run();
  }

  List<Widget> _timing(BuildContext context) => switch (_definition.timing) {
        ReportTiming.period => [
            _dateField(context, 'from', tr('من تاريخ'), _draft.from!,
                (day) => _draft.withPeriod(from: day)),
            _dateField(context, 'to', tr('إلى تاريخ'), _draft.to!,
                (day) => _draft.withPeriod(to: day)),
          ],
        ReportTiming.asOf => [
            _dateField(context, 'as_of', tr('حتى تاريخ'), _draft.asOf!,
                _draft.withAsOf),
          ],
        ReportTiming.current => const [],
      };

  Widget _dateField(
    BuildContext context,
    String id,
    String label,
    DateTime value,
    ReportFilterDraft Function(DateTime day) apply,
  ) =>
      ReportFieldBox(
        key: ValueKey('report_filter_$id'),
        label: label,
        value: ReportValueFormat.day(value),
        icon: PhosphorIconsBold.calendarBlank,
        invalid: _isInvalid('period'),
        onTap: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: value,
            firstDate: DateTime(2000),
            lastDate: DateTime(2100, 12, 31),
          );
          if (picked != null) controller.setDraft(apply(picked));
        },
      );

  Widget _runButton() => Padding(
        // بمحاذاة صناديق الحقول تحت عناوينها.
        padding: const EdgeInsets.only(top: 18),
        child: SizedBox(
          height: 36,
          child: FilledButton.icon(
            key: const Key('report_run'),
            onPressed:
                session.status == ReportRunStatus.loading ? null : controller.run,
            icon: const Icon(PhosphorIconsBold.play, size: IconScale.compact),
            label: Text(tr('عرض التقرير'), maxLines: 1),
          ),
        ),
      );

  /// سبب الرفض، أو تنبيه أن النتائج المعروضة بفلاتر سابقة.
  Widget? _note(BuildContext context) {
    final issues = session.issues;
    if (issues.isEmpty && !session.hasPendingFilters) return null;
    final rejected = issues.isNotEmpty;
    return Semantics(
      liveRegion: true,
      child: Text(
        rejected
            ? {
                for (final i in issues) i.message,
                if (session.result != null) tr('النتائج أدناه بالفلاتر السابقة'),
              }.join(' • ')
            : tr('تغيرت الفلاتر. النتائج أدناه بالفلاتر السابقة حتى تضغط «عرض التقرير».'),
        style: TextStyle(
          fontSize: FontScale.caption,
          fontWeight: FontWeight.w700,
          color:
              context.picposInk(rejected ? PicPosTone.bad : PicPosTone.warn),
        ),
      ),
    );
  }
}

/// حقول متساوية العرض تلتف إلى سطر ثانٍ حين لا تتسع.
class _Tiles extends StatelessWidget {
  const _Tiles({required this.children});

  final List<Widget> children;

  static const double _gap = 10;
  static const double _minTile = 124;
  static const double _maxTile = 240;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final available = constraints.maxWidth;
          final perRow = ((available + _gap) / (_minTile + _gap))
              .floor()
              .clamp(1, children.length);
          final width = ((available - _gap * (perRow - 1)) / perRow)
              .clamp(0.0, _maxTile);
          return Wrap(
            spacing: _gap,
            runSpacing: 6,
            children: [
              for (final child in children) SizedBox(width: width, child: child),
            ],
          );
        },
      );
}

String reportPeriodLabel(ReportRelativePeriod period) => switch (period) {
      ReportRelativePeriod.today => tr('اليوم'),
      ReportRelativePeriod.yesterday => tr('أمس'),
      ReportRelativePeriod.thisWeek => tr('هذا الأسبوع'),
      ReportRelativePeriod.lastWeek => tr('الأسبوع الماضي'),
      ReportRelativePeriod.thisMonth => tr('هذا الشهر'),
      ReportRelativePeriod.lastMonth => tr('الشهر الماضي'),
      ReportRelativePeriod.thisYear => tr('هذه السنة'),
    };

String reportComparisonLabel(ReportComparison comparison) =>
    switch (comparison) {
      ReportComparison.previousPeriod => tr('الفترة السابقة'),
      ReportComparison.sameLastYear => tr('الفترة نفسها من العام السابق'),
    };

class _PeriodMenu extends StatelessWidget {
  const _PeriodMenu({required this.onPick});

  final ValueChanged<ReportRelativePeriod> onPick;

  @override
  Widget build(BuildContext context) => ReportMenuButton<ReportRelativePeriod>(
        key: const Key('report_period_menu'),
        icon: PhosphorIconsBold.calendarBlank,
        label: tr('الفترة'),
        options: {
          for (final p in ReportRelativePeriod.values) p: reportPeriodLabel(p),
        },
        onPick: onPick,
      );
}

class _ComparisonMenu extends StatelessWidget {
  const _ComparisonMenu({required this.selected, required this.onPick});

  final ReportComparison? selected;
  final ValueChanged<ReportComparison?> onPick;

  static String _label(ReportComparison? comparison) =>
      comparison == null ? tr('بلا مقارنة') : reportComparisonLabel(comparison);

  @override
  Widget build(BuildContext context) => ReportMenuButton<ReportComparison?>(
        key: const Key('report_comparison_menu'),
        icon: PhosphorIconsBold.arrowsLeftRight,
        label:
            selected == null ? tr('مقارنة الفترات') : _label(selected),
        options: {
          for (final c in [null, ...ReportComparison.values]) c: _label(c),
        },
        selected: selected,
        onPick: onPick,
      );
}
