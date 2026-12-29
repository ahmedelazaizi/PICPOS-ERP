import '../../../domain/reporting/report_share.dart';
import '../../../domain/reporting/reporting.dart';
import '../../../services/server_proxy.dart';
import 'remote_report_center.dart';
import 'report_wire.dart';

/// صيغة المشاركة بين الرئيسي وأجهزته. لا حساب ولا كلمة مرور فيها: الجهاز الفرعي
/// يعرف وحده هل البريد مفعَّل.
abstract final class ReportShareWire {
  static const String statusPath = '/api/reports/share/status';
  static const String emailPath = '/api/reports/share/email';
  static const String whatsappPath = '/api/reports/share/whatsapp';
  static const String rejectedCode = 'report_share_rejected';

  static Map<String, Object?> share(ReportShare s) => {
        'request': ReportWire.request(s.request),
        'recipients': s.recipients,
        'format': s.format.name,
        'note': s.note,
      };

  /// يرمي [FormatException] لأي حقل بنوع خاطئ.
  static ReportShare shareFrom(Map<String, Object?> json) {
    if (json
        case {
          'request': final Map<String, Object?> request,
          'recipients': final List<Object?> recipients,
          'format': final String format,
          'note': final String note,
        } when recipients.length <= ReportShare.maxRecipients) {
      return ReportShare(
        request: ReportWire.requestFrom(request),
        recipients: [
          for (final r in recipients)
            r is String ? r : throw const FormatException('recipients'),
        ],
        format: ReportFileFormat.values.asNameMap()[format] ??
            (throw const FormatException('format')),
        note: note,
      );
    }
    throw const FormatException('share');
  }

  static Map<String, Object?> outcome(ReportShareOutcome o) => {
        'deliveries': [
          for (final d in o.deliveries)
            {'address': d.address, 'status': d.status.name, 'code': ?d.code},
        ],
        'issue': ?o.issue?.name,
      };

  static ReportShareOutcome outcomeFrom(Map<String, Object?> json) =>
      ReportShareOutcome(
        [
          for (final d in json['deliveries'] as List<Object?>)
            if (d
                case {
                  'address': final String address,
                  'status': final String status,
                })
              ReportDelivery(
                  address,
                  ReportDeliveryStatus.values.byName(status),
                  d['code'] as int?),
        ],
        issue: ReportShareIssue.values.asNameMap()[json['issue']],
      );

  static Map<String, Object?> rejection(ReportShareRejected r) =>
      {'error': r.message, 'code': rejectedCode, 'issue': r.issue.name};
}

/// المشاركة من الجهاز الفرعي والمرآة: تُنفَّذ على الرئيسي ولا تُصفّ محلياً.
class RemoteReportShares implements ReportShareStore {
  RemoteReportShares({ReportTransport? transport})
      : _send = transport ?? _viaProxy;

  final ReportTransport _send;

  /// الإرسال لعدة مستلمين أطول من مهلة التقرير، وانقطاع الانتظار قبل رد الرئيسي
  /// يغري بإعادة ترسل مرتين.
  static const Duration _timeout = Duration(minutes: 6);

  static Future<(int, Map<String, dynamic>)> _viaProxy(
    String path,
    Map<String, Object?> body,
  ) =>
      ServerProxy.instance
          .whDeskCall('POST', path, body: body, timeout: _timeout);

  Future<Map<String, dynamic>> _call(
    String path, [
    Map<String, Object?> body = const {},
  ]) async {
    final (int, Map<String, dynamic>) reply;
    try {
      reply = await _send(path, body);
    } catch (_) {
      throw const ReportShareRejected(ReportShareIssue.hostRequired);
    }
    final (status, json) = reply;
    if (status == 200) return json;
    if (json['code'] == ReportShareWire.rejectedCode) {
      final issue = ReportShareIssue.values.asNameMap()[json['issue']];
      if (issue != null) throw ReportShareRejected(issue);
    }
    throw RemoteReportCenter.failure(status, json);
  }

  @override
  Future<bool> emailReady() async =>
      (await _call(ReportShareWire.statusPath))['email'] == true;

  @override
  Future<ReportShareOutcome> email(ReportShare share) async =>
      ReportShareWire.outcomeFrom(await _call(
          ReportShareWire.emailPath, ReportShareWire.share(share)));

  @override
  Future<void> recordWhatsapp(ReportRequest request, String phone) =>
      _call(ReportShareWire.whatsappPath,
          {'request': ReportWire.request(request), 'phone': phone});
}
