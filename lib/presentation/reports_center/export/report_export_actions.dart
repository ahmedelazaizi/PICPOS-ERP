import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/picpos_header_actions.dart';
import '../shell/reports_center_controller.dart';
import 'report_export_dialog.dart';
import 'report_export_job.dart';
import 'report_file_output.dart';

/// «تصدير» و«طباعة» فوق النتائج، لتُمرَّر في `ReportsCenterSlots.resultActions`
/// ومعها `selectsRows: true`.
///
/// التصدير لمن يملك `reports_export`، والطباعة لكل من يفتح التقرير. والرئيسي
/// يفحصها من جديد.
List<PicPosHeaderAction> reportExportActions(
  BuildContext context, {
  required ReportsCenterController controller,
  required ReportExportSource source,
  ReportFileOutput output = const DesktopReportFileOutput(),
}) {
  void open({required bool printing}) {
    final session = controller.current!;
    showReportExportDialog(
      context,
      printing: printing,
      newJob: () => ReportExportJob(
        session: session,
        source: source,
        output: output,
        registry: controller.registry,
      ),
    );
  }

  return [
    if (controller.access.can(PermissionCodes.reportsExport))
      PicPosHeaderAction(
        buttonKey: const Key('report_export'),
        icon: PhosphorIconsBold.export,
        label: tr('تصدير'),
        priority: 2,
        onPressed: () => open(printing: false),
      ),
    PicPosHeaderAction(
      buttonKey: const Key('report_print'),
      icon: PhosphorIconsBold.printer,
      label: tr('طباعة'),
      priority: 2,
      onPressed: () => open(printing: true),
    ),
  ];
}
