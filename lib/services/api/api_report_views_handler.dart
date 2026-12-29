// مفضلة مركز التقارير وعروضه المحفوظة على الرئيسي (ت5).
//
//  POST /api/reports/library           مفضلة المستخدم وأخيراته وعروضه
//  POST /api/reports/library/favorite  إضافة إلى المفضلة أو إزالة
//  POST /api/reports/library/opened    تسجيل آخر استخدام
//  POST /api/reports/views/save        حفظ عرض أو تعديله
//  POST /api/reports/views/delete      حذف عرض
//
// صاحب الطلب من الجلسة الموقَّعة وحدها؛ أي مستخدم أو مالك في الجسم يُهمل.
import 'package:shelf/shelf.dart';

import '../../data/reporting/remote/report_library_wire.dart';
import '../../domain/reporting/reporting.dart';
import '../reporting/report_library_service.dart';
import 'api_handler_base.dart';
import 'report_request_guard.dart';

class ApiReportViewsHandler extends ApiHandlerBase {
  ApiReportViewsHandler(super.db, super.wsClients,
      {ReportLibraryService? service})
      : _service = service ?? ReportLibraryService(db);

  final ReportLibraryService _service;

  Future<Response> load(Request request) => _guarded(
      request,
      (userId, body) async =>
          ReportLibraryWire.library(await _service.load(userId)));

  Future<Response> favorite(Request request) =>
      _guarded(request, (userId, body) async {
        await _service.setFavorite(userId, ReportLibraryWire.keyFrom(body),
            favorite: ReportLibraryWire.need<bool>(body, 'favorite'));
        return const {'ok': true};
      });

  Future<Response> opened(Request request) =>
      _guarded(request, (userId, body) async {
        await _service.markOpened(userId, ReportLibraryWire.keyFrom(body));
        return const {'ok': true};
      });

  Future<Response> save(Request request) =>
      _guarded(request, (userId, body) async {
        final saved = await _service.saveView(
            userId, ReportLibraryWire.draftFrom(body));
        return {'view': ReportLibraryWire.view(saved)};
      });

  Future<Response> delete(Request request) =>
      _guarded(request, (userId, body) async {
        await _service.deleteView(
            userId, ReportLibraryWire.need<String>(body, 'id'),
            version: ReportLibraryWire.need<int>(body, 'version'));
        return const {'ok': true};
      });

  Future<Response> _guarded(
    Request request,
    Future<Map<String, Object?>> Function(
            int userId, Map<String, Object?> body)
        action,
  ) =>
      guardReportRequest(db, request, 'Failed to update report library',
          (userId, body) async {
        try {
          return jsonResponse(await action(userId, body));
        } on ReportLibraryRejected catch (rejected) {
          return jsonResponse(ReportLibraryWire.rejection(rejected),
              statusCode: switch (rejected.issue) {
                ReportLibraryIssue.viewNotFound => 404,
                ReportLibraryIssue.viewConflict => 409,
                ReportLibraryIssue.shareDenied => 403,
                ReportLibraryIssue.duplicateName ||
                ReportLibraryIssue.invalidView =>
                  422,
              });
        }
      });
}
