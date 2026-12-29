// جدولة التقارير على الرئيسي (ت11).
//
//  POST /api/reports/schedules         جداول المستخدم وآخر تشغيلاتها
//  POST /api/reports/schedules/save    جدولة جديدة أو تعديلها
//  POST /api/reports/schedules/delete  حذف جدولة
//  POST /api/reports/schedules/file    ملف تشغيل سابق
//
// صاحب الطلب من الجلسة الموقَّعة وحدها، و`reports_schedule` من القاعدة في كل
// طلب.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../data/reporting/remote/report_schedule_wire.dart';
import '../../domain/reporting/reporting.dart';
import '../reporting/schedule/report_schedule_service.dart';
import 'api_handler_base.dart';
import 'report_request_guard.dart';

class ApiReportSchedulesHandler extends ApiHandlerBase {
  ApiReportSchedulesHandler(super.db, super.wsClients,
      {ReportScheduleService? service})
      : _service = service ?? ReportScheduleService(db);

  final ReportScheduleService _service;

  Future<Response> load(Request request) => _guarded(
      request,
      (userId, body) async => ReportScheduleWire.book(
          await _service.load(userId, onHost: false)));

  Future<Response> save(Request request) =>
      _guarded(request, (userId, body) async {
        await _service.save(userId, ReportScheduleWire.draftFrom(body),
            onHost: false);
        return const {'ok': true};
      });

  Future<Response> delete(Request request) =>
      _guarded(request, (userId, body) async {
        await _service.delete(userId, ReportScheduleWire.need<String>(body, 'id'),
            version: ReportScheduleWire.need<int>(body, 'version'));
        return const {'ok': true};
      });

  Future<Response> file(Request request) => _guarded(
      request,
      (userId, body) async => {
            'bytes': base64.encode(await _service.file(
                userId, ReportScheduleWire.need<String>(body, 'run'))),
          });

  Future<Response> _guarded(
    Request request,
    Future<Map<String, Object?>> Function(
            int userId, Map<String, Object?> body)
        action,
  ) =>
      guardReportRequest(db, request, 'Failed to update report schedules',
          (userId, body) async {
        try {
          return jsonResponse(await action(userId, body));
        } on ReportScheduleRejected catch (rejected) {
          return jsonResponse(ReportScheduleWire.rejection(rejected),
              statusCode: switch (rejected.issue) {
                ReportScheduleIssue.notFound ||
                ReportScheduleIssue.fileGone =>
                  404,
                ReportScheduleIssue.conflict => 409,
                ReportScheduleIssue.folderFromHostOnly => 403,
                ReportScheduleIssue.invalid ||
                ReportScheduleIssue.folderMissing ||
                ReportScheduleIssue.mailNotConfigured =>
                  422,
              });
        }
      });
}
