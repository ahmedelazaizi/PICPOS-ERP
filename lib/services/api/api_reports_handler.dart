// مركز التقارير على الرئيسي (ت4).
//
//  POST /api/reports/run      تنفيذ تقرير
//  POST /api/reports/options  خيارات فلتر
//
// قراءة بفعل POST لأن الطلب أكبر من عنوان. الهوية من الجلسة الموقَّعة وحدها،
// والصلاحية ونطاق الفروع من القاعدة؛ ما يدّعيه الجسم منها يُهمل.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../data/reporting/remote/report_wire.dart';
import '../../domain/reporting/reporting.dart';
import '../reporting/report_center_service.dart';
import 'api_errors.dart';
import 'api_handler_base.dart';
import 'api_user_context.dart';
import 'approval_proof.dart';
import 'client_address.dart';

class ApiReportsHandler extends ApiHandlerBase {
  ApiReportsHandler(super.db, super.wsClients, {ReportCenterService? service})
      : _service = service ?? ReportCenterService(db);

  final ReportCenterService _service;

  Future<Response> run(Request request) =>
      _guarded(request, 'Failed to run report', (userId, body) async {
        final wanted = ReportWire.requestFrom(body);
        final approved = <String>{};
        for (final code
            in await _service.awaitingApproval(wanted.reportId, userId)) {
          final proof = await ApprovalGate.authorise(request, db, userId, code);
          if (proof == null) return _approvalRequired(code);
          if (!proof.isGranted) return proof.toResponse();
          approved.add(code);
        }
        return jsonResponse(ReportWire.result(await _service.run(
          wanted,
          userId: userId,
          approved: approved,
          origin: (
            device: (request.context['lanDeviceName'] ??
                request.context['lanDeviceId']) as String?,
            address: ClientAddress.of(request),
          ),
        )));
      });

  Future<Response> options(Request request) =>
      _guarded(request, 'Failed to load report options', (userId, body) async {
        final wanted = ReportWire.optionsFrom(body);
        final options = await _service.options(wanted.filterId,
            parentValues: wanted.parents, userId: userId);
        return jsonResponse({
          'options': [for (final o in options) ReportWire.option(o)],
        });
      });

  Future<Response> _guarded(
    Request request,
    String failure,
    Future<Response> Function(int userId, Map<String, Object?> body) action,
  ) async {
    final userId = ApiUserCtx.userIdOf(request);
    if (userId == null || !await ApiUserCtx.isUserLive(db, userId)) {
      return jsonResponse({
        'error': 'Missing or invalid X-Session-Token',
        'code': 'session_required',
      }, statusCode: 401);
    }
    try {
      final body = json.decode(await request.readAsString());
      if (body is! Map<String, Object?>) throw const FormatException('body');
      return await action(userId, body);
    } on ReportRejected catch (rejected) {
      return jsonResponse(ReportWire.rejection(rejected),
          statusCode: _statusOf(rejected));
    } on FormatException {
      return jsonResponse(
          {'error': 'Invalid report request', 'code': 'invalid_body'},
          statusCode: 400);
    } catch (e, st) {
      return ApiErrors.fail(e, failure, st: st);
    }
  }

  static int _statusOf(ReportRejected rejected) {
    if (ReportCenterService.isDenial(rejected)) return 403;
    return switch (rejected.issues.first.code) {
      ReportIssueCode.unknownReport ||
      ReportIssueCode.unavailableReport =>
        404,
      _ => 422,
    };
  }

  Response _approvalRequired(String code) => jsonResponse({
        'error': 'manager approval required: $code',
        'code': ReportWire.approvalCode,
        'permission': code,
      }, statusCode: 403);
}
