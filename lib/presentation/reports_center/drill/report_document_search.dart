import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../grid/report_value_format.dart';
import '../shell/reports_center_controller.dart';
import 'report_document_dialog.dart';

/// يفتح مستنداً برقمه. المحجوب عن المستخدم كغير الموجود، والرقم المكرر يُختار
/// من قائمة.
Future<void> findReportDocument(
  BuildContext context,
  ReportDocumentSource source,
  String number,
) async {
  final List<ReportDocumentMatch> found;
  try {
    found = await source.find(number);
  } catch (error, stack) {
    if (error is! ReportRejected) {
      AppLogger.instance.error('فشل البحث عن مستند برقمه', error, stack);
    }
    if (!context.mounted) return;
    AppToast.show(
      context,
      error is ReportRejected
          ? ReportsCenterController.failureText(error)
          : tr('تعذر البحث عن المستند. تحقق من الاتصال ثم أعد المحاولة.'),
      type: ToastType.error,
    );
    return;
  }
  if (!context.mounted) return;
  if (found.isEmpty) {
    AppToast.show(
      context,
      tr('لا مستند بالرقم {number} ضمن ما يحق لك عرضه',
          {'number': '\u2066$number\u2069'}),
      type: ToastType.info,
    );
    return;
  }
  final chosen =
      found.length == 1 ? found.single : await _choose(context, found);
  if (chosen == null || !context.mounted) return;
  await showReportDocument(
    context,
    source: source,
    reportId: chosen.reportId,
    documentId: chosen.id,
    number: chosen.number,
  );
}

Future<ReportDocumentMatch?> _choose(
  BuildContext context,
  List<ReportDocumentMatch> found,
) =>
    showDialog<ReportDocumentMatch>(
      context: context,
      builder: (context) => PicPosDialog(
        icon: PhosphorIconsBold.files,
        title: tr('أكثر من مستند بهذا الرقم'),
        width: 460,
        onCancel: () => Navigator.pop(context),
        body: [
          for (final m in found)
            ListTile(
              key: ValueKey('report_match_${m.kind.name}_${m.id}'),
              title: Text(
                '${_kind(m)} \u2066${m.number}\u2069',
                style: TextStyle(
                  fontSize: FontScale.body,
                  fontWeight: FontWeight.w800,
                  color: context.picposBrandInk,
                ),
              ),
              subtitle: Text(
                [
                  ltrMoment(m.date),
                  ?m.party,
                  ?m.branch,
                ].join(' • '),
                style: TextStyle(
                  fontSize: FontScale.caption,
                  color: context.picposMuted,
                ),
              ),
              onTap: () => Navigator.pop(context, m),
            ),
        ],
      ),
    );

String _kind(ReportDocumentMatch m) => switch (m.kind) {
      ReportDocumentKind.sale when m.isReturn => tr('مرتجع مبيعات'),
      ReportDocumentKind.sale => tr('فاتورة مبيعات'),
      ReportDocumentKind.purchase => tr('فاتورة مشتريات'),
    };
