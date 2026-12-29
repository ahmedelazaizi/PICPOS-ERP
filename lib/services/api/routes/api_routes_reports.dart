// ApiHandler - مركز التقارير (ت4). الفحص كله داخل `ApiReportsHandler`.
part of '../api_handler.dart';

extension ApiHandlerReportRoutes on ApiHandler {
  void _registerReportRoutes(Router router) {
    final reports = ApiReportsHandler(_db, _wsClients);
    router.post(ReportWire.runPath, reports.run);
    router.post(ReportWire.optionsPath, reports.options);
  }
}
