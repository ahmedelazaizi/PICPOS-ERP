import 'dart:convert';
import 'dart:typed_data';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/database/daos/report_schedule_dao.dart';
import '../../../data/database/database.dart';
import '../../../domain/reporting/report_share.dart';
import '../../../domain/reporting/reporting.dart';
import '../schedule/report_schedule_plan.dart';
import 'report_mail_alert.dart';
import 'report_mailer.dart';
import 'report_share_text.dart';

/// ما انتهى إليه بريد تشغيل مجدول.
typedef ScheduleMailResult = ({
  List<ReportDelivery> deliveries,
  ReportRunError? error,
  bool retry,
});

/// يرسل ملف التشغيل إلى من لم يصله بعد: من وصله أو رُفض أو كان مصيره مجهولاً
/// لا يُرسل إليه ثانية. ولكل رسالة سطر تدقيق.
Future<ScheduleMailResult> sendScheduledMail({
  required AppDatabase db,
  required ReportMailer mailer,
  required ReportRunData run,
  required int attempt,
  required ReportScheduleData schedule,
  required ReportDefinition definition,
  required ReportRegistry registry,
  required ReportAccess access,
  required ReportRequest request,
  required ReportExportData data,
  required String fileName,
  required String mimeType,
  required Uint8List bytes,
  required DateTime Function() now,
}) async {
  final recipients = emailsOf(schedule);
  final known = mailDeliveriesOf(run.deliveriesJson);
  final results = {
    for (final address in recipients)
      if (known[address] != null) address: known[address]!,
  };
  final pending = [
    for (final address in recipients)
      if (results[address] == null ||
          results[address]!.status == ReportDeliveryStatus.deferred)
        address,
  ];

  Future<bool> record(ReportDelivery delivery) {
    results[delivery.address] = delivery;
    return db.saveReportRunDeliveries(
        run.id, attempt, jsonEncode(mailEntries(results.values, now())));
  }

  ReportShareIssue? issue;
  if (pending.isNotEmpty) {
    final owner =
        (await db.getUserByIdRaw(schedule.ownerUserId))?.displayName ??
            '#${schedule.ownerUserId}';
    final account = await mailer.accounts.accountForSending();
    final allowed = access.can(PermissionCodes.reportsShare);
    if (account == null || !allowed) {
      for (final address in pending) {
        await record(
            ReportDelivery(address, ReportDeliveryStatus.rejected));
      }
      if (!allowed) {
        return (
          deliveries: [...results.values],
          error: ReportRunError.permission,
          retry: false,
        );
      }
      issue = ReportShareIssue.accountRejected;
    } else {
      issue = (await mailer.send(
        account,
        recipients: pending,
        subject: reportShareSubject(definition, data),
        text: reportShareSummary(
            registry: registry,
            definition: definition,
            request: request,
            data: data),
        fileName: fileName,
        mimeType: mimeType,
        bytes: bytes,
        // «مجهول» قبل الإرسال: انقطاع البرنامج لا يعيد رسالة ربما خرجت.
        before: (address) => record(
            ReportDelivery(address, ReportDeliveryStatus.unknown)),
        after: (delivery) async {
          await record(delivery);
          await db.logActivity(
            userId: schedule.ownerUserId,
            userName: owner,
            action: 'report_share',
            entityType: 'report',
            entityId: schedule.id,
            description: '${tr('مشاركة تقرير بالبريد')}: ${schedule.name} ← '
                '${delivery.address} (${delivery.status.label})',
          );
        },
      ))
          .issue;
    }
  }

  if (issue == ReportShareIssue.accountRejected) {
    await alertReportMailAccount(db);
  }
  final all = [...results.values];
  final delivered = recipients
      .every((a) => results[a]?.status == ReportDeliveryStatus.sent);
  return (
    deliveries: all,
    error: delivered
        ? null
        : issue != null
            ? ReportRunError.mailAccount
            : ReportRunError.mail,
    retry: issue == null &&
        all.any((d) => d.status == ReportDeliveryStatus.deferred),
  );
}
