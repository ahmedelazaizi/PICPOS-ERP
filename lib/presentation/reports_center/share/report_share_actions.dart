import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../domain/reporting/report_share.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/picpos_header_actions.dart';
import '../export/report_file_output.dart';
import '../shell/reports_center_controller.dart';
import 'report_share_dialog.dart';

/// «مشاركة» فوق النتائج، لتُمرَّر في `ReportsCenterSlots.resultActions`.
///
/// لمن يملك `reports_share` و`reports_export`، والرئيسي يفحصهما من جديد.
/// [countryCode] رمز الدولة المضبوط لواتساب.
List<PicPosHeaderAction> reportShareActions(
  BuildContext context, {
  required ReportsCenterController controller,
  required ReportShareStore shares,
  required ReportExportSource source,
  String countryCode = '',
  ReportFileOutput output = const DesktopReportFileOutput(),
  Future<bool> Function(Uri url)? openUrl,
}) =>
    [
      if (controller.access.can(PermissionCodes.reportsShare) &&
          controller.access.can(PermissionCodes.reportsExport))
        PicPosHeaderAction(
          buttonKey: const Key('report_share'),
          icon: PhosphorIconsBold.shareNetwork,
          label: tr('مشاركة'),
          priority: 2,
          onPressed: () => showReportShareDialog(
            context,
            controller: controller,
            shares: shares,
            source: source,
            countryCode: countryCode,
            output: output,
            openUrl: openUrl,
          ),
        ),
    ];
