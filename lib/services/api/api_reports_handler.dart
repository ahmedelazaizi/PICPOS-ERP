// مركز التقارير على الرئيسي (ت4، ومعاينة المستند من ت8).
//
//  POST /api/reports/run      تنفيذ تقرير
//  POST /api/reports/options  خيارات فلتر
//  POST /api/reports/document معاينة مستند من تقرير، أو البحث عنه برقمه (ت15)
//  POST /api/reports/export   كل صفوف تقرير لملف أو طباعة (ت10)
//
// قراءة بفعل POST لأن الطلب أكبر من عنوان. الهوية من الجلسة الموقَّعة وحدها،
// والصلاحية ونطاق الفروع من القاعدة؛ ما يدّعيه الجسم منها يُهمل.
import 'package:shelf/shelf.dart';

import '../../data/reporting/remote/report_document_wire.dart';
import '../../data/reporting/remote/report_export_wire.dart';
import '../../data/reporting/remote/report_wire.dart';
import '../../domain/reporting/reporting.dart';
import '../reporting/export/report_export_service.dart';
import '../reporting/report_center_service.dart';
import '../reporting/report_document_service.dart';
import 'api_handler_base.dart';
import 'approval_proof.dart';
import 'client_address.dart';
import 'report_request_guard.dart';

class ApiReportsHandler extends ApiHandlerBase {
  ApiReportsHandler(super.db, super.wsClients, {ReportCenterService? service})
      : _service = service ?? ReportCenterService(db),
        _documents = ReportDocumentService(db),
        _exports = ReportExportService(service ?? ReportCenterService(db));

  final ReportCenterService _service;
  final ReportDocumentService _documents;
  final ReportExportService _exports;

  Future<Response> run(Request request) =>
      guardReportRequest(db, request, 'Failed to run report',
          (userId, body) async {
        final wanted = ReportWire.requestFrom(body);
        return _approved(
          request,
          userId,
          wanted.reportId,
          ReportUse.view,
          (approved) async => ReportWire.result(await _service.run(
            wanted,
            userId: userId,
            approved: approved,
            origin: _originOf(request),
          )),
        );
      });

  Future<Response> export(Request request) =>
      guardReportRequest(db, request, 'Failed to export report',
          (userId, body) async {
        final wanted = ReportExportWire.requestFrom(body);
        return _approved(
          request,
          userId,
          wanted.request.reportId,
          wanted.use,
          (approved) async => ReportExportWire.data(await _exports.load(
            wanted.request,
            use: wanted.use,
            selectedRows: wanted.selectedRows,
            userId: userId,
            approved: approved,
            origin: _originOf(request),
          )),
        );
      });

  /// رمز بمنح مشروط يلزمه إثبات موافقة مسؤول لهذا الطلب.
  Future<Response> _approved(
    Request request,
    int userId,
    String reportId,
    ReportUse use,
    Future<Map<String, Object?>> Function(Set<String> approved) action,
  ) async {
    final approved = <String>{};
    for (final code
        in await _service.awaitingApproval(reportId, userId, use: use)) {
      final proof = await ApprovalGate.authorise(request, db, userId, code);
      if (proof == null) return _approvalRequired(code);
      if (!proof.isGranted) return proof.toResponse();
      approved.add(code);
    }
    return jsonResponse(await action(approved));
  }

  Future<Response> options(Request request) =>
      guardReportRequest(db, request, 'Failed to load report options',
          (userId, body) async {
        final wanted = ReportWire.optionsFrom(body);
        final options = await _service.options(wanted.filterId,
            parentValues: wanted.parents, userId: userId);
        return jsonResponse({
          'options': [for (final o in options) ReportWire.option(o)],
        });
      });

  Future<Response> document(Request request) =>
      guardReportRequest(db, request, 'Failed to open report document',
          (userId, body) async {
        if (body['number'] case final String number) {
          return jsonResponse(ReportDocumentWire.matches(
              await _documents.find(number, userId: userId)));
        }
        final report = body['report'], id = body['id'];
        if (report is! String || id is! int) {
          throw const FormatException('document');
        }
        return jsonResponse(ReportDocumentWire.document(await _documents
            .open(report, id, userId: userId, origin: _originOf(request))));
      });

  static ReportOrigin _originOf(Request request) => (
        device: (request.context['lanDeviceName'] ??
            request.context['lanDeviceId']) as String?,
        address: ClientAddress.of(request),
      );

  Response _approvalRequired(String code) => jsonResponse({
        'error': 'manager approval required: $code',
        'code': ReportWire.approvalCode,
        'permission': code,
      }, statusCode: 403);
}
