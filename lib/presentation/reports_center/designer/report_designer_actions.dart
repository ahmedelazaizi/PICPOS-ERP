import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/picpos_header_actions.dart';
import '../shell/reports_center_controller.dart';
import 'report_designer_dialog.dart';

/// هل يصمم المستخدم تقريراً؟ الرئيسي يفحصها من جديد عند الحفظ.
bool canDesignReports(ReportsCenterController controller) =>
    controller.access.can(PermissionCodes.reportsDesign) &&
    _sourcesOf(controller).isNotEmpty;

List<CustomReportChoices> _sourcesOf(ReportsCenterController controller) =>
    CustomReportChoices.of(
        controller.registry, controller.access, controller.environment);

/// «تقرير مخصص» في ترويسة المركز، لـ`ReportsCenterSlots.links`.
List<PicPosHeaderAction> reportDesignerLinks(
  BuildContext context, {
  required ReportsCenterController controller,
}) =>
    [
      if (canDesignReports(controller))
        PicPosHeaderAction(
          buttonKey: const Key('report_design'),
          icon: PhosphorIconsBold.pencilRuler,
          label: tr('تقرير مخصص'),
          priority: 3,
          onPressed: () => designReport(context, controller),
        ),
    ];

/// «تعديل التصميم» فوق نتيجة تقرير مخصص، لـ`ReportsCenterSlots.resultActions`.
List<PicPosHeaderAction> reportDesignerActions(
  BuildContext context, {
  required ReportsCenterController controller,
}) =>
    [
      if ((controller.current?.definition.isCustom ?? false) &&
          canDesignReports(controller))
        PicPosHeaderAction(
          buttonKey: const Key('report_design_edit'),
          icon: PhosphorIconsBold.pencilRuler,
          label: tr('تعديل التصميم'),
          priority: 2,
          onPressed: () => designReport(context, controller, edit: true),
        ),
    ];

/// يفتح المصمم ثم يعرض ما اختاره المستخدم. التعديل يبقي الفلاتر والعرض المحفوظ
/// الذي سيُحفظ فوقه.
Future<void> designReport(
  BuildContext context,
  ReportsCenterController controller, {
  bool edit = false,
}) async {
  final before = edit ? controller.current : null;
  final design = await showReportDesigner(context,
      sources: _sourcesOf(controller), editing: before);
  if (design == null) return;
  controller.openCustom(design.sourceId, design.config);
  final session = controller.current;
  if (session == null) return;
  if (before != null) {
    if (before.definition.id == design.sourceId) {
      controller
        ..setDraft(before.draft)
        ..setSavedView(before.saved);
    }
  }
  unawaited(controller.run());
}
