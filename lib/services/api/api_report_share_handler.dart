// مشاركة التقارير على الرئيسي (ت12-ب).
//
//  POST /api/reports/share/status    هل البريد مفعَّل (ولا شيء من الحساب)
//  POST /api/reports/share/email     إرسال تقرير لمستلمين
//  POST /api/reports/share/whatsapp  فحص الصلاحية وسطر التدقيق
//
// صاحب الطلب من الجلسة الموقَّعة وحدها، و`reports_share` و`reports_export` من
// القاعدة في كل طلب.
import 'package:shelf/shelf.dart';

import '../../data/reporting/remote/report_share_wire.dart';
import '../../data/reporting/remote/report_wire.dart';
import '../../domain/reporting/report_share.dart';
import '../reporting/delivery/report_share_service.dart';
import '../reporting/report_center_service.dart';
import 'api_handler_base.dart';
import 'client_address.dart';
import 'report_request_guard.dart';

class ApiReportShareHandler extends ApiHandlerBase {
  ApiReportShareHandler(super.db, super.wsClients,
      {ReportShareService? service})
      : _service = service ?? ReportShareService(ReportCenterService(db));

  final ReportShareService _service;

  Future<Response> status(Request request) => _guarded(request,
      (userId, body) async => {'email': await _service.emailReady(userId)});

  Future<Response> email(Request request) => _guarded(
      request,
      (userId, body) async => ReportShareWire.outcome(await _service.email(
            userId,
            ReportShareWire.shareFrom(body),
            origin: _originOf(request),
          )));

  Future<Response> whatsapp(Request request) =>
      _guarded(request, (userId, body) async {
        if (body
            case {
              'request': final Map<String, Object?> wanted,
              'phone': final String phone,
            }) {
          await _service.whatsapp(userId, ReportWire.requestFrom(wanted), phone,
              origin: _originOf(request));
          return const {'ok': true};
        }
        throw const FormatException('whatsapp');
      });

  static ReportOrigin _originOf(Request request) => (
        device: (request.context['lanDeviceName'] ??
            request.context['lanDeviceId']) as String?,
        address: ClientAddress.of(request),
      );

  Future<Response> _guarded(
    Request request,
    Future<Map<String, Object?>> Function(
            int userId, Map<String, Object?> body)
        action,
  ) =>
      guardReportRequest(db, request, 'Failed to share report',
          (userId, body) async {
        try {
          return jsonResponse(await action(userId, body));
        } on ReportShareRejected catch (rejected) {
          return jsonResponse(ReportShareWire.rejection(rejected),
              statusCode: 422);
        }
      });
}
