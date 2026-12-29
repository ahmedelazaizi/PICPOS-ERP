import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import '../../data/reporting/remote/report_wire.dart';
import '../../domain/reporting/reporting.dart';
import '../reporting/report_center_service.dart';
import 'api_errors.dart';
import 'api_user_context.dart';

/// ما يسبق كل طلب إلى مركز التقارير: جلسة موقَّعة لحساب قائم، وجسم JSON،
/// وأسباب الرفض بحالاتها.
Future<Response> guardReportRequest(
  AppDatabase db,
  Request request,
  String failure,
  Future<Response> Function(int userId, Map<String, Object?> body) action,
) async {
  final userId = ApiUserCtx.userIdOf(request);
  if (userId == null || !await ApiUserCtx.isUserLive(db, userId)) {
    return _json({
      'error': 'Missing or invalid X-Session-Token',
      'code': 'session_required',
    }, 401);
  }
  try {
    final body = json.decode(await request.readAsString());
    if (body is! Map<String, Object?>) throw const FormatException('body');
    return await action(userId, body);
  } on ReportRejected catch (rejected) {
    return _json(ReportWire.rejection(rejected), _statusOf(rejected));
  } on FormatException {
    return _json({'error': 'Invalid report request', 'code': 'invalid_body'}, 400);
  } catch (e, st) {
    return ApiErrors.fail(e, failure, st: st);
  }
}

int _statusOf(ReportRejected rejected) {
  if (ReportCenterService.isDenial(rejected)) return 403;
  return switch (rejected.issues.first.code) {
    ReportIssueCode.unknownReport ||
    ReportIssueCode.unavailableReport ||
    ReportIssueCode.documentNotFound =>
      404,
    _ => 422,
  };
}

Response _json(Map<String, Object?> body, int status) => Response(status,
    body: json.encode(body),
    headers: const {'content-type': 'application/json'});
