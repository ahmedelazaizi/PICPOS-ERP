import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../data/reporting/kpi/dashboard_engine.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/picpos_header_actions.dart';
import '../filters/report_filter_draft.dart';
import '../shell/reports_center_controller.dart';
import 'report_dashboard_view.dart';

/// «لوحة الإدارة» في ترويسة المركز، لتُمرَّر في `ReportsCenterSlots.links`.
///
/// غائبة لمن لا يفتح تقريراً واحداً من تقاريرها.
List<PicPosHeaderAction> reportDashboardLinks(
  BuildContext context, {
  required ReportsCenterController controller,
}) {
  const ids = {
    DashboardEngine.income,
    DashboardEngine.salesSummary,
    DashboardEngine.grossProfit,
    DashboardEngine.byBranch,
    DashboardEngine.lowStock,
    DashboardEngine.customerAging,
    'customer_balances',
    'supplier_balances',
    'stock_valuation',
    'liquidity_report',
  };
  if (!controller.reports.any((r) => ids.contains(r.id))) return const [];
  return [
    PicPosHeaderAction(
      buttonKey: const Key('report_dashboard'),
      icon: PhosphorIconsBold.gauge,
      label: tr('لوحة الإدارة'),
      priority: 2,
      onPressed: () => showReportDashboard(context, controller: controller),
    ),
  ];
}

Future<void> showReportDashboard(
  BuildContext context, {
  required ReportsCenterController controller,
}) =>
    showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        child: ReportDashboardView(
          controller: controller,
          onClose: () => Navigator.of(context).pop(),
          onOpen: (request) {
            Navigator.of(context).pop();
            openDashboardReport(controller, request);
          },
        ),
      ),
    );

/// يفتح تقرير البطاقة بفترتها وفرعها وينفّذه.
void openDashboardReport(
  ReportsCenterController controller,
  ReportRequest request,
) {
  controller.open(request.reportId);
  final session = controller.current;
  if (session == null) return;
  final initial =
      ReportFilterDraft.initial(session.definition, controller.today);
  controller
    ..showView(null)
    ..setDraft(ReportFilterDraft(
      from: request.period?.from ?? initial.from,
      to: request.period?.to ?? initial.to,
      asOf: request.asOf ?? initial.asOf,
      comparison: initial.comparison,
      values: {
        for (final MapEntry(:key, :value) in request.filters.entries)
          key: value is Iterable<Object?>
              ? [...value.whereType<Object>()]
              : [value],
      },
    ));
  unawaited(controller.run());
}
