// ApiHandler - مركز التقارير (ت4، ت5، ت8، ت10، ت11). الفحص كله داخل المعالجين.
part of '../api_handler.dart';

extension ApiHandlerReportRoutes on ApiHandler {
  void _registerReportRoutes(Router router) {
    final reports = ApiReportsHandler(_db, _wsClients);
    router.post(ReportWire.runPath, reports.run);
    router.post(ReportWire.optionsPath, reports.options);
    router.post(ReportDocumentWire.path, reports.document);
    router.post(ReportExportWire.path, reports.export);
    final views = ApiReportViewsHandler(_db, _wsClients);
    router.post(ReportLibraryWire.loadPath, views.load);
    router.post(ReportLibraryWire.favoritePath, views.favorite);
    router.post(ReportLibraryWire.openedPath, views.opened);
    router.post(ReportLibraryWire.savePath, views.save);
    router.post(ReportLibraryWire.deletePath, views.delete);
    final schedules = ApiReportSchedulesHandler(_db, _wsClients);
    router.post(ReportScheduleWire.loadPath, schedules.load);
    router.post(ReportScheduleWire.savePath, schedules.save);
    router.post(ReportScheduleWire.deletePath, schedules.delete);
    router.post(ReportScheduleWire.filePath, schedules.file);
    final shares = ApiReportShareHandler(_db, _wsClients);
    router.post(ReportShareWire.statusPath, shares.status);
    router.post(ReportShareWire.emailPath, shares.email);
    router.post(ReportShareWire.whatsappPath, shares.whatsapp);
  }
}
