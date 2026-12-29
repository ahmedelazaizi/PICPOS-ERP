import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../analysis/report_analysis_parts.dart';
import '../grid/report_grid.dart';
import '../grid/report_value_format.dart';
import '../shell/report_session.dart';
import '../shell/report_status_bar.dart';
import '../shell/reports_center_controller.dart';
import 'report_drill.dart';

/// «مسار التفاصيل»: من إجمالي الشركة إلى الفرع فالعميل فالفاتورة، بفلاتر
/// التقرير نفسها. العودة إلى أي مستوى تعيده بصفحته وفرزه.
class ReportDrillView extends StatelessWidget {
  const ReportDrillView({
    super.key,
    required this.controller,
    required this.session,
    required this.onOpenDocument,
  });

  final ReportsCenterController controller;
  final ReportSession session;
  final ValueChanged<ReportDocumentRef> onOpenDocument;

  @override
  Widget build(BuildContext context) {
    final path = controller.drillPathOf(session);
    final levels = session.analysis.drill;
    if (levels.isEmpty) levels.add(path.first);
    final level = levels.last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Crumbs(
          levels: levels,
          format:
              ReportValueFormat(decimalPlaces: session.result!.decimalPlaces),
          lead: path.lead.measure!,
          whole: _load(path, levels.first),
          onBack: (i) {
            levels.removeRange(i + 1, levels.length);
            controller.analysisChanged();
          },
        ),
        if (session.search.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Text(
              tr('المسار بفلاتر التقرير كلها، ولا يدخل فيه نص البحث في الجدول.'),
              style: TextStyle(
                fontSize: FontScale.caption,
                fontWeight: FontWeight.w600,
                color: context.picposInk(PicPosTone.warn),
              ),
            ),
          ),
        Expanded(
          child: ReportFutureView<ReportResult>(
            future: _load(path, level),
            onRetry: () {
              session.analysis.forget(level.queryKey);
              controller.analysisChanged();
            },
            builder: (context, result) => _table(path, level, result),
          ),
        ),
      ],
    );
  }

  Future<ReportResult> _load(ReportDrillPath path, ReportDrillLevel level) =>
      session.analysis.query(
          level.queryKey, () => controller.analyse(path.requestOf(level)));

  Widget _table(
    ReportDrillPath path,
    ReportDrillLevel level,
    ReportResult result,
  ) {
    if (result.rowCount == 0) {
      return PicPosEmptyState(
        icon: PhosphorIconsBold.magnifyingGlass,
        title: tr('لا توجد نتائج'),
      );
    }
    final isDocument = level.dimension == ReportDrillPath.documentField;
    return Column(children: [
      Expanded(
        child: ReportGrid(
          key: ValueKey('report_drill_grid_${level.steps.length}'),
          registry: controller.registry,
          result: result,
          columns: path.columnsOf(level),
          pinned: const {},
          sort: level.sort,
          onSort: (id, {required additive}) => _sort(level, id),
          onPage: (delta) => _goTo(level, result, level.page + delta),
          drillField:
              isDocument || !path.hasNext(level) ? null : level.dimension,
          onOpenDocument: isDocument
              ? onOpenDocument
              : (cell) => controller.drillInto(
                    session,
                    ReportDrillStep(
                      dimension: level.dimension,
                      recordId: cell.row['${level.dimension}.id'] as int? ??
                          kNoRecordId,
                      label: '${cell.row[level.dimension]}',
                      amount: cell.row[path.lead.id] as num?,
                    ),
                  ),
        ),
      ),
      ReportStatusBar(
        result: result,
        busy: false,
        onPage: (page) => _goTo(level, result, page),
      ),
    ]);
  }

  void _sort(ReportDrillLevel level, String id) {
    final last = level.sort.first;
    level
      ..sort = [
        ReportSort(id, descending: last.id != id || !last.descending),
      ]
      ..page = 1;
    controller.analysisChanged();
  }

  void _goTo(ReportDrillLevel level, ReportResult result, int page) {
    final target = page.clamp(1, result.pageCount);
    if (target == level.page) return;
    level.page = target;
    controller.analysisChanged();
  }
}

/// «الإجمالي 9,271.550 › إربد 3,172.550 › مؤسسة الخليج 877.400».
class _Crumbs extends StatelessWidget {
  const _Crumbs({
    required this.levels,
    required this.format,
    required this.lead,
    required this.whole,
    required this.onBack,
  });

  final List<ReportDrillLevel> levels;
  final ReportValueFormat format;
  final ReportMeasure lead;
  final Future<ReportResult> whole;
  final ValueChanged<int> onBack;

  @override
  Widget build(BuildContext context) => Container(
        height: 44,
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.picposHairline)),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            FutureBuilder<ReportResult>(
              future: whole,
              builder: (context, snapshot) => _crumb(context, 0,
                  tr('الإجمالي'), snapshot.data?.totals[lead.id]),
            ),
            for (var i = 1; i < levels.length; i++) ...[
              // الأيقونة تتبع اتجاه اللغة من نفسها.
              Icon(Icons.chevron_right,
                  size: IconScale.action, color: context.picposMuted),
              _crumb(context, i, levels[i].steps.last.label,
                  levels[i].steps.last.amount),
            ],
            const SizedBox(width: 12),
            Text(
              tr('المقياس: {name}', {'name': lead.label()}),
              style: TextStyle(
                fontSize: FontScale.caption,
                fontWeight: FontWeight.w600,
                color: context.picposMuted,
              ),
            ),
          ]),
        ),
      );

  Widget _crumb(BuildContext context, int index, String name, num? amount) {
    final current = index == levels.length - 1;
    return TextButton(
      key: ValueKey('report_crumb_$index'),
      onPressed: current ? null : () => onBack(index),
      child: Text(
        amount == null
            ? name
            : '$name  ${picposSigned(format.measure(lead, amount))}',
        maxLines: 1,
        style: TextStyle(
          fontSize: FontScale.bodySmall,
          fontWeight: FontWeight.w800,
          color: current ? context.picposText : context.picposBrandInk,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
