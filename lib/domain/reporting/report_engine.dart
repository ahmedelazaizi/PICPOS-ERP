import 'report_access.dart';
import 'report_request.dart';
import 'report_result.dart';

/// منفّذ التقارير: على القاعدة في الرئيسي، وعبر الشبكة من الجهاز الفرعي.
///
/// المنفّذ يستدعي `ReportRegistry.ensureValid` أولاً، ثم يقصّ الفروع إلى
/// [ReportAccess.allowedBranchIds] ويحذف ما لا تظهره `visibleMeasures`.
abstract interface class ReportEngine {
  Future<ReportResult> run(ReportRequest request, {required ReportAccess access});
}
