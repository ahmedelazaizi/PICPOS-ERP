import 'dart:typed_data';

import '../../../core/i18n/tr.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/database/database.dart';
import '../../../domain/reporting/report_share.dart';
import '../../../domain/reporting/reporting.dart';
import '../export/report_export_service.dart';
import '../export/report_file_builder.dart';
import '../export/report_sheet.dart';
import '../export/report_sheet_builder.dart';
import '../report_center_service.dart';
import '../user_report_grants.dart';
import 'report_mail_alert.dart';
import 'report_mailer.dart';
import 'report_share_text.dart';

typedef ReportShareWriter = Future<Uint8List> Function(
    ReportSheet sheet, ReportFileFormat format);

/// مشاركة التقارير على الرئيسي والمستقل. تلزمها `reports_share` مع
/// `reports_export` لأنها تُخرج ملفاً، ولكل مستلم سطر تدقيق.
class ReportShareService {
  ReportShareService(
    ReportCenterService reports, {
    ReportMailer? mailer,
    ReportShareWriter? write,
    this.retryDelay = const Duration(seconds: 5),
  })  : _reports = reports,
        _exports = ReportExportService(reports),
        _given = mailer,
        _write = write ?? buildReportFile;

  final ReportCenterService _reports;
  final ReportExportService _exports;
  final ReportMailer? _given;

  /// يُقرأ وقت الطلب: معالج المسار يُبنى مرة عند الإقلاع.
  ReportMailer get _mailer => _given ?? ReportMailer.standard();
  final ReportShareWriter _write;

  /// قبل إعادة المحاولة الوحيدة لمن تعذر مؤقتاً.
  final Duration retryDelay;

  Future<bool> emailReady(int userId) async {
    final grants = await UserReportGrants.load(_reports.db, userId);
    if (!grants.menu.can(PermissionCodes.reportsShare)) {
      throw _denied;
    }
    return await _mailer.accounts.accountForSending() != null;
  }

  static final ReportRejected _denied = ReportRejected(const [
    ReportIssue(
        ReportIssueCode.permissionDenied, PermissionCodes.reportsShare),
  ]);

  Future<ReportDefinition> _authorize(
    int userId,
    ReportRequest request,
    ReportOrigin? origin,
  ) async {
    final definition = _reports.registry.report(request.reportId);
    if (definition == null) {
      throw ReportRejected([
        ReportIssue(ReportIssueCode.unknownReport, request.reportId),
      ]);
    }
    final access = (await UserReportGrants.load(_reports.db, userId))
        .forReport(definition);
    if (!access.canOpen(definition) ||
        !access.can(PermissionCodes.reportsShare) ||
        !access.can(PermissionCodes.reportsExport)) {
      await _audit(userId, origin, 'report_denied',
          '${tr('رفض مشاركة تقرير')}: ${definition.title()}');
      throw _denied;
    }
    return definition;
  }

  Future<ReportShareOutcome> email(
    int userId,
    ReportShare share, {
    ReportOrigin? origin,
  }) async {
    final definition = await _authorize(userId, share.request, origin);
    final recipients = {for (final r in share.recipients) r.trim()}.toList();
    if (recipients.isEmpty ||
        recipients.length > ReportShare.maxRecipients ||
        share.note.length > ReportShare.maxNoteLength ||
        !recipients.every(ReportMailer.isAddress)) {
      throw const ReportShareRejected(ReportShareIssue.invalidRecipient);
    }
    final account = await _mailer.accounts.accountForSending();
    if (account == null) {
      throw const ReportShareRejected(ReportShareIssue.mailNotConfigured);
    }
    final data = await _exports.load(share.request,
        use: ReportUse.export, userId: userId, origin: origin);
    final bytes = await _write(
      buildReportSheet(
        data: data,
        request: share.request,
        order: [...?share.request.columns, ...?share.request.measures],
        registry: _reports.registry,
      ),
      share.format,
    );
    if (bytes.length > ReportMailer.maxAttachment) {
      throw const ReportShareRejected(ReportShareIssue.attachmentTooLarge);
    }

    Future<ReportMailRun> send(List<String> to) => _mailer.send(
          account,
          recipients: to,
          subject: reportShareSubject(definition, data),
          text: reportShareSummary(
            registry: _reports.registry,
            definition: definition,
            request: share.request,
            data: data,
            note: share.note,
          ),
          fileName:
              reportFileName(definition, share.request, share.format),
          mimeType: share.format.mimeType,
          bytes: bytes,
        );

    var run = await send(recipients);
    final results = {for (final d in run.deliveries) d.address: d};
    final again = [
      for (final d in run.deliveries)
        if (d.status == ReportDeliveryStatus.deferred) d.address,
    ];
    var issue = run.issue;
    if (again.isNotEmpty && issue == null) {
      await Future<void>.delayed(retryDelay);
      run = await send(again);
      issue = run.issue;
      for (final d in run.deliveries) {
        results[d.address] = d;
      }
    }
    for (final d in results.values) {
      await _audit(
          userId,
          origin,
          'report_share',
          '${tr('مشاركة تقرير بالبريد')}: ${definition.title()} ← '
          '${d.address} (${d.status.label})');
    }
    if (issue == ReportShareIssue.accountRejected) await alertMailAccount();
    return ReportShareOutcome([...results.values], issue: issue);
  }

  Future<void> whatsapp(
    int userId,
    ReportRequest request,
    String phone, {
    ReportOrigin? origin,
  }) async {
    final definition = await _authorize(userId, request, origin);
    if (!RegExp(r'^[0-9]{6,15}$').hasMatch(phone)) {
      throw const ReportShareRejected(ReportShareIssue.invalidRecipient);
    }
    await _audit(userId, origin, 'report_share',
        '${tr('مشاركة تقرير بواتساب')}: ${definition.title()} ← $phone');
  }

  /// ينبّه مديري النظام: الحساب المرفوض يوقف كل إرسال.
  Future<void> alertMailAccount() => alertReportMailAccount(_reports.db);

  Future<void> _audit(
    int userId,
    ReportOrigin? origin,
    String action,
    String description,
  ) async {
    final user = await _reports.db.getUserByIdRaw(userId);
    try {
      await _reports.db.logActivity(
        userId: userId,
        userName: user?.displayName ?? '#$userId',
        action: action,
        entityType: 'report',
        description: description,
        ipAddress: origin?.address,
        deviceInfo: origin?.device,
      );
    } catch (error, stack) {
      // الرسالة خرجت فعلاً: تعذر السطر لا يقلبها فشلاً فيُعاد إرسالها.
      if (action != 'report_share') rethrow;
      AppLogger.instance.error('تعذر تسجيل مشاركة تقرير', error, stack);
    }
  }
}

/// مشاركة مستخدم هذا الجهاز على الرئيسي والمستقل.
class HostReportShares implements ReportShareStore {
  HostReportShares(this.service, this.userId);

  final ReportShareService service;
  final int userId;

  @override
  Future<bool> emailReady() => service.emailReady(userId);

  @override
  Future<ReportShareOutcome> email(ReportShare share) =>
      service.email(userId, share);

  @override
  Future<void> recordWhatsapp(ReportRequest request, String phone) =>
      service.whatsapp(userId, request, phone);
}
