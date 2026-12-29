import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/reporting/reporting.dart';
import '../../domain/reporting/report_share.dart';
import '../../services/network_service.dart';
import '../../services/reporting/delivery/report_share_service.dart';
import '../../services/reporting/export/report_export_service.dart';
import '../../services/reporting/report_center_service.dart';
import '../../services/reporting/report_document_service.dart';
import '../../services/reporting/report_library_service.dart';
import '../../services/reporting/schedule/report_schedule_service.dart';
import '../../services/reporting/user_report_grants.dart';
import '../reporting/remote/remote_report_center.dart';
import '../reporting/remote/report_document_wire.dart';
import '../reporting/remote/report_export_wire.dart';
import '../reporting/remote/report_library_wire.dart';
import '../reporting/remote/report_schedule_wire.dart';
import '../reporting/remote/report_share_wire.dart';
import 'providers.dart';

/// مركز التقارير لهذا الجهاز: الرئيسي والمستقل ينفّذان من قاعدتهما، والفرعي
/// والمرآة عبر الرئيسي.
final _reportCenterProvider =
    Provider.autoDispose<(ReportEngine, ReportFilterOptionSource)>((ref) {
  if (NetworkService.instance.isBranchScopedDevice) {
    final remote = RemoteReportCenter();
    return (remote, remote);
  }
  final userId = ref.watch(authProvider.select((s) => s.user?.id));
  final host = HostReportCenter(
      ReportCenterService(ref.watch(databaseProvider)), userId ?? -1);
  return (host, host);
});

final reportEngineProvider = Provider.autoDispose<ReportEngine>(
    (ref) => ref.watch(_reportCenterProvider).$1);

final reportFilterOptionSourceProvider =
    Provider.autoDispose<ReportFilterOptionSource>(
        (ref) => ref.watch(_reportCenterProvider).$2);

/// مفضلة المستخدم وعروضه: في قاعدة الرئيسي، والأجهزة الأخرى عبره.
final reportLibraryStoreProvider =
    Provider.autoDispose<ReportLibraryStore>((ref) {
  if (NetworkService.instance.isBranchScopedDevice) return RemoteReportLibrary();
  final userId = ref.watch(authProvider.select((s) => s.user?.id));
  return HostReportLibrary(
      ReportLibraryService(ref.watch(databaseProvider)), userId ?? -1);
});

final reportDocumentSourceProvider =
    Provider.autoDispose<ReportDocumentSource>((ref) {
  if (NetworkService.instance.isBranchScopedDevice) {
    return RemoteReportDocuments();
  }
  final userId = ref.watch(authProvider.select((s) => s.user?.id));
  return HostReportDocuments(
      ReportDocumentService(ref.watch(databaseProvider)), userId ?? -1);
});

final reportExportSourceProvider =
    Provider.autoDispose<ReportExportSource>((ref) {
  if (NetworkService.instance.isBranchScopedDevice) return RemoteReportExports();
  final userId = ref.watch(authProvider.select((s) => s.user?.id));
  return HostReportExports(
      ReportExportService(ReportCenterService(ref.watch(databaseProvider))),
      userId ?? -1);
});

final reportScheduleStoreProvider =
    Provider.autoDispose<ReportScheduleStore>((ref) {
  if (NetworkService.instance.isBranchScopedDevice) {
    return RemoteReportSchedules();
  }
  final userId = ref.watch(authProvider.select((s) => s.user?.id));
  return HostReportSchedules(
      ReportScheduleService(ref.watch(databaseProvider)), userId ?? -1);
});

/// المشاركة بالبريد من الرئيسي؛ والأجهزة الأخرى تطلبها منه.
final reportShareStoreProvider =
    Provider.autoDispose<ReportShareStore>((ref) {
  if (NetworkService.instance.isBranchScopedDevice) return RemoteReportShares();
  final userId = ref.watch(authProvider.select((s) => s.user?.id));
  return HostReportShares(
      ReportShareService(ReportCenterService(ref.watch(databaseProvider))),
      userId ?? -1);
});

final reportEnvironmentProvider = FutureProvider.autoDispose<ReportEnvironment>(
    (ref) => ReportCenterService.hostEnvironment(ref.watch(databaseProvider)));

/// لإظهار القائمة والأعمدة فقط؛ المنفّذ يحسب الصلاحية من جديد.
final reportMenuAccessProvider =
    FutureProvider.autoDispose<ReportAccess>((ref) async {
  final userId = ref.watch(authProvider.select((s) => s.user?.id));
  if (userId == null) return UserReportGrants.denied;
  // يُعاد الحساب مع كل إبطال لرموز المستخدم.
  ref.watch(currentUserPermissionsProvider);
  return (await UserReportGrants.load(ref.watch(databaseProvider), userId))
      .menu;
});
