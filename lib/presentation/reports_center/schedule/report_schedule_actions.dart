import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../picpos_shell/picpos_header_actions.dart';
import '../export/report_file_output.dart';
import 'report_schedule_controller.dart';
import 'report_schedule_dialog.dart';
import 'report_schedules_manager.dart';

bool _allowed(ReportScheduleController schedules) {
  final access = schedules.center.access;
  return access.can(PermissionCodes.reportsSchedule) &&
      access.can(PermissionCodes.reportsExport);
}

/// «المجدولة» في ترويسة المركز، لـ`ReportsCenterSlots.links`.
List<PicPosHeaderAction> reportScheduleLinks(
  BuildContext context,
  ReportScheduleController schedules, {
  ReportFileOutput output = const DesktopReportFileOutput(),
}) =>
    [
      if (_allowed(schedules))
        PicPosHeaderAction(
          buttonKey: const Key('report_schedules'),
          icon: PhosphorIconsBold.calendarCheck,
          label: tr('المجدولة'),
          priority: 4,
          onPressed: () => showReportSchedulesManager(context,
              schedules: schedules, output: output),
        ),
    ];

/// «جدولة» فوق النتائج، لـ`ReportsCenterSlots.resultActions`.
List<PicPosHeaderAction> reportScheduleActions(
  BuildContext context,
  ReportScheduleController schedules, {
  ReportFileOutput output = const DesktopReportFileOutput(),
}) =>
    [
      if (_allowed(schedules))
        PicPosHeaderAction(
          buttonKey: const Key('report_schedule'),
          icon: PhosphorIconsBold.calendarPlus,
          label: tr('جدولة'),
          priority: 4,
          onPressed: () async {
            // منها يُعرف هل يُختار المجلد من هذا الجهاز.
            if (!schedules.isLoaded) await schedules.load();
            if (context.mounted) {
              await showReportScheduleDialog(context,
                  schedules: schedules, output: output);
            }
          },
        ),
    ];
