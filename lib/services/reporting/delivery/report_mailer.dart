import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../../core/logging/app_logger.dart';
import '../../../domain/reporting/report_share.dart';
import '../../mail/mime_message.dart';
import '../../mail/smtp_account_store.dart';
import '../../mail/smtp_client.dart';
import '../../secret_store.dart';

typedef ReportMailRun = ({
  List<ReportDelivery> deliveries,

  /// عطل يخص الحساب أو الخادم: لا فائدة من الإعادة.
  ReportShareIssue? issue,
});

/// يرسل ملف تقرير برسالة مستقلة لكل مستلم: لكل منهم نتيجته، ولا يرى أحد
/// عنوان غيره.
class ReportMailer {
  ReportMailer({SmtpAccountStore? accounts, this.client = const SmtpClient()})
      : accounts = accounts ?? SmtpAccountStore(SecureStorageSecretStore());

  final SmtpAccountStore accounts;
  final SmtpClient client;

  /// يحل محل المرسل الافتراضي في اختبارات المسارات: خادم وهمي ومخزن في الذاكرة.
  @visibleForTesting
  static ReportMailer? debugStandard;

  /// مرسل هذا الجهاز بحسابه المحفوظ.
  static ReportMailer standard() => debugStandard ?? ReportMailer();

  /// ما يقبله أغلب الخوادم بعد ترميز المرفق.
  static const int maxAttachment = 15 * 1024 * 1024;

  static bool isAddress(String email) {
    try {
      MailAddress(email);
      return true;
    } on FormatException {
      return false;
    }
  }

  /// [before] قبل كل رسالة، و`false` منه يوقف الإرسال. [after] بعدها.
  Future<ReportMailRun> send(
    SmtpAccount account, {
    required List<String> recipients,
    required String subject,
    required String text,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
    Future<bool> Function(String address)? before,
    Future<void> Function(ReportDelivery delivery)? after,
  }) async {
    final deliveries = <ReportDelivery>[];
    ReportShareIssue? issue;
    // عطل يعم البقية: لا يُفتح له اتصال لكل مستلم.
    ({ReportDeliveryStatus status, int? code})? rest;
    for (final address in recipients) {
      if (before != null && !await before(address)) break;
      ReportDelivery delivery;
      if (rest != null) {
        delivery = ReportDelivery(address, rest.status, rest.code);
      } else {
        try {
          final results = await client.send(
            account,
            MailMessage(
              from: account.from,
              to: [MailAddress(address)],
              subject: subject,
              text: text,
              attachments: [
                MailAttachment(
                    fileName: fileName, mimeType: mimeType, bytes: bytes),
              ],
            ),
          );
          final result = results[address]!;
          delivery = ReportDelivery(
            address,
            switch (result.status) {
              SmtpRecipientStatus.accepted => ReportDeliveryStatus.sent,
              SmtpRecipientStatus.deferred => ReportDeliveryStatus.deferred,
              SmtpRecipientStatus.rejected => ReportDeliveryStatus.rejected,
              SmtpRecipientStatus.unknown => ReportDeliveryStatus.unknown,
            },
            result.code,
          );
        } on SmtpFailure catch (failure) {
          AppLogger.instance.error('تعذر إرسال تقرير بالبريد', failure);
          final status = failure.isRetryable
              ? ReportDeliveryStatus.deferred
              : ReportDeliveryStatus.rejected;
          issue = switch (failure.kind) {
            SmtpFailureKind.connection || SmtpFailureKind.temporary => null,
            SmtpFailureKind.untrustedServer ||
            SmtpFailureKind.encryptionUnavailable =>
              ReportShareIssue.insecureServer,
            _ => ReportShareIssue.accountRejected,
          };
          rest = (status: status, code: failure.code);
          delivery = ReportDelivery(address, status, failure.code);
        }
      }
      deliveries.add(delivery);
      await after?.call(delivery);
    }
    return (deliveries: deliveries, issue: issue);
  }
}
