import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_dialog_parts.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../grid/report_grid.dart';
import '../grid/report_value_format.dart';
import 'report_kpi_row.dart';
import 'report_result_toolbar.dart';
import 'report_session.dart';
import 'report_status_bar.dart';
import 'reports_center_controller.dart';
import 'reports_center_slots.dart';

/// المؤشرات والجدول، أو الحالة التي تمنعهما. لا رقم يُعرض بلا نتيجة ناجحة.
class ReportResults extends StatefulWidget {
  const ReportResults({
    super.key,
    required this.controller,
    required this.session,
    required this.slots,
    required this.expanded,
    required this.onExpand,
  });

  final ReportsCenterController controller;
  final ReportSession session;
  final ReportsCenterSlots slots;
  final bool expanded;
  final VoidCallback onExpand;

  @override
  State<ReportResults> createState() => _ReportResultsState();
}

class _ReportResultsState extends State<ReportResults> {
  String? _viewId;

  ReportsCenterController get _controller => widget.controller;
  ReportSession get _session => widget.session;

  @override
  Widget build(BuildContext context) {
    final result = _session.result;
    if (result == null) return PicPosBox(radius: 17, child: _state());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (result.localCopyAsOf case final DateTime asOf) ...[
          PicPosDialogBanner(
            icon: PhosphorIconsBold.wifiSlash,
            text: tr('نسخة هذا الجهاز حتى {time}. الجهاز الرئيسي غير متصل.',
                {'time': ltrMoment(asOf)}),
            color: context.picposInk(PicPosTone.warn),
          ),
          const SizedBox(height: 8),
        ],
        if (!widget.expanded) ...[
          ReportKpiRow(
            registry: _controller.registry,
            definition: _session.definition,
            result: result,
          ),
          const SizedBox(height: 8),
        ],
        Expanded(child: _box(result)),
      ],
    );
  }

  Widget _box(ReportResult result) {
    final view =
        widget.slots.views.where((v) => v.id == _viewId).firstOrNull;
    return PicPosBox(
      radius: 17,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReportResultToolbar(
            controller: _controller,
            session: _session,
            slots: widget.slots,
            viewId: view?.id,
            onView: (id) => setState(() => _viewId = id),
            expanded: widget.expanded,
            onExpand: widget.onExpand,
          ),
          // ارتفاع ثابت كي لا يقفز الجدول عند بدء التحديث وانتهائه.
          SizedBox(
            height: 2,
            child: _session.isBusy ? const LinearProgressIndicator() : null,
          ),
          Expanded(
            child: view != null
                ? view.builder(context)
                : result.rowCount == 0
                    ? _empty()
                    : _grid(result),
          ),
          ReportStatusBar(
            result: result,
            busy: _session.isBusy,
            onPage: _controller.goToPage,
            onPageSize: _controller.setPageSize,
          ),
        ],
      ),
    );
  }

  Widget _grid(ReportResult result) => ReportGrid(
        key: ValueKey('report_grid_${_session.definition.id}'),
        registry: _controller.registry,
        result: result,
        columns: _session.visibleColumns,
        pinned: _session.layout.pinned,
        sort: _session.effectiveSort,
        groupBy: _session.groupBy,
        onSort: _controller.toggleSort,
        onPage: (delta) => _controller.goToPage(_session.page + delta),
        onOpenDocument: widget.slots.onOpenDocument,
      );

  Widget _empty() => PicPosEmptyState(
        icon: PhosphorIconsBold.magnifyingGlass,
        title: tr('لا توجد نتائج'),
        hint: _session.search.isEmpty
            ? tr('وسّع الفترة أو خفف الفلاتر ثم اعرض التقرير.')
            : tr('لا يطابق البحث أي صف من النتائج.'),
      );

  Widget _state() => switch (_session.status) {
        ReportRunStatus.loading || ReportRunStatus.refreshing => Semantics(
            label: tr('جارٍ تنفيذ التقرير'),
            child: const Column(children: [
              LinearProgressIndicator(minHeight: 2),
              Expanded(child: SingleChildScrollView(
                physics: NeverScrollableScrollPhysics(),
                child: PicPosSkeleton(rows: 8),
              )),
            ]),
          ),
        ReportRunStatus.denied => PicPosEmptyState(
            icon: PhosphorIconsBold.lockSimple,
            title: _session.failure!,
          ),
        ReportRunStatus.failed => PicPosEmptyState(
            icon: PhosphorIconsBold.warningCircle,
            title: tr('لم يُعرض التقرير'),
            hint: _session.failure,
            action: FilledButton.icon(
              key: const Key('report_retry'),
              onPressed: _controller.retry,
              icon: const Icon(PhosphorIconsBold.arrowClockwise),
              label: Text(tr('إعادة المحاولة')),
            ),
          ),
        ReportRunStatus.idle || ReportRunStatus.ready => PicPosEmptyState(
            icon: PhosphorIconsBold.chartBar,
            title: tr('اضبط الفلاتر ثم اضغط «عرض التقرير»'),
            hint: _session.definition.subtitle(),
          ),
      };
}