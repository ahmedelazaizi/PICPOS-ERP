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
class ReportResults extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final result = session.result;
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
        if (!expanded) ...[
          ReportKpiRow(
            registry: controller.registry,
            definition: session.definition,
            result: result,
          ),
          const SizedBox(height: 8),
        ],
        Expanded(child: _box(context, result)),
      ],
    );
  }

  Widget _box(BuildContext context, ReportResult result) {
    final views = [
      for (final v in slots.views)
        if (v.appliesTo?.call(session) ?? true) v,
    ];
    final view = views.where((v) => v.id == session.viewId).firstOrNull;
    return PicPosBox(
      radius: 17,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReportResultToolbar(
            controller: controller,
            session: session,
            views: views,
            resultActions: slots.resultActions,
            viewId: view?.id,
            onView: controller.showView,
            expanded: expanded,
            onExpand: onExpand,
          ),
          // ارتفاع ثابت كي لا يقفز الجدول عند بدء التحديث وانتهائه.
          SizedBox(
            height: 2,
            child: session.isBusy ? const LinearProgressIndicator() : null,
          ),
          Expanded(
            child: view != null
                ? view.builder(context)
                : result.rowCount == 0
                    ? _empty()
                    : _grid(result),
          ),
          // صفحات الجدول لا معنى لها فوق رسم أو مقارنة.
          if (view == null)
            ReportStatusBar(
              result: result,
              busy: session.isBusy,
              selected: session.selection.length,
              onClearSelection: controller.clearSelection,
              onPage: controller.goToPage,
              onPageSize: controller.setPageSize,
            ),
        ],
      ),
    );
  }

  Widget _grid(ReportResult result) => ReportGrid(
        key: ValueKey('report_grid_${session.definition.id}'),
        registry: controller.registry,
        result: result,
        columns: session.visibleColumns,
        pinned: session.layout.pinned,
        sort: session.effectiveSort,
        groupBy: session.groupBy,
        onSort: controller.toggleSort,
        onPage: (delta) => controller.goToPage(session.page + delta),
        selection: slots.selectsRows
            ? ReportRowSelection(
                rows: controller.selectedOnPage,
                onToggle: controller.toggleRow,
                onTogglePage: controller.togglePageRows,
              )
            : null,
        onOpenDocument:
            ReportDocumentKind.ofDataset(session.definition.datasetId) == null
                ? null
                : slots.onOpenDocument,
      );

  Widget _empty() => PicPosEmptyState(
        icon: PhosphorIconsBold.magnifyingGlass,
        title: tr('لا توجد نتائج'),
        hint: session.search.isEmpty
            ? tr('وسّع الفترة أو خفف الفلاتر ثم اعرض التقرير.')
            : tr('لا يطابق البحث أي صف من النتائج.'),
      );

  Widget _state() => switch (session.status) {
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
            title: session.failure!,
          ),
        ReportRunStatus.failed => PicPosEmptyState(
            icon: PhosphorIconsBold.warningCircle,
            title: tr('لم يُعرض التقرير'),
            hint: session.failure,
            action: FilledButton.icon(
              key: const Key('report_retry'),
              onPressed: controller.retry,
              icon: const Icon(PhosphorIconsBold.arrowClockwise),
              label: Text(tr('إعادة المحاولة')),
            ),
          ),
        ReportRunStatus.idle || ReportRunStatus.ready => PicPosEmptyState(
            icon: PhosphorIconsBold.chartBar,
            title: tr('اضبط الفلاتر ثم اضغط «عرض التقرير»'),
            hint: session.definition.subtitle(),
          ),
      };
}
