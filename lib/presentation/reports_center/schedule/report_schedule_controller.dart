import 'package:flutter/foundation.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/logging/app_logger.dart';
import '../../../domain/reporting/reporting.dart';
import '../shell/reports_center_controller.dart';

/// جداول المستخدم وآخر تشغيلاتها. كل فعل يعيد `null` عند نجاحه، أو رسالة فشله.
class ReportScheduleController extends ChangeNotifier {
  ReportScheduleController({required this.store, required this.center});

  final ReportScheduleStore store;
  final ReportsCenterController center;

  ReportScheduleBook _book = const ReportScheduleBook();
  bool _loaded = false;
  bool _disposed = false;

  ReportScheduleBook get book => _book;
  bool get isLoaded => _loaded;

  ReportSchedule? schedule(String id) =>
      _book.schedules.where((s) => s.id == id).firstOrNull;

  String reportTitle(String reportId) =>
      center.registry.report(reportId)?.title() ?? reportId;

  Future<String?> load() => _guard(_reload);

  Future<void> _reload() async {
    _book = await store.load();
    _loaded = true;
  }

  Future<String?> save(ReportScheduleDraft draft) => _guard(() async {
        await store.save(draft);
        await _reload();
      });

  /// إيقاف أو تشغيل بلا مساس بالباقي. التشغيل يحسب الموعد التالي من الآن.
  Future<String?> setActive(ReportSchedule s, {required bool active}) =>
      save(ReportScheduleDraft(
        id: s.id,
        version: s.version,
        name: s.name,
        reportId: s.reportId,
        config: s.config,
        period: s.period,
        recurrence: s.recurrence,
        format: s.format,
        isActive: active,
        folder: s.folder,
        emails: s.emails,
      ));

  Future<String?> delete(ReportSchedule s) => _guard(() async {
        await store.delete(s.id, version: s.version);
        await _reload();
      });

  Future<String?> withFile(
    ReportScheduleRun run,
    Future<void> Function(List<int> bytes) use,
  ) =>
      _guard(() async => use(await store.file(run.id)));

  Future<String?> _guard(Future<void> Function() action) async {
    try {
      await action();
      _changed();
      return null;
    } on ReportScheduleRejected catch (rejected) {
      // القائمة هنا قديمة: عُدّلت الجدولة أو حُذفت من جهاز آخر.
      if (rejected.issue == ReportScheduleIssue.conflict ||
          rejected.issue == ReportScheduleIssue.notFound) {
        await _refreshQuietly();
      }
      return rejected.message;
    } on ReportRejected catch (rejected) {
      return ReportsCenterController.failureText(rejected);
    } catch (error, stack) {
      AppLogger.instance.error('فشل طلب جدولة التقارير', error, stack);
      return tr('تعذر الوصول إلى التقارير المجدولة. تحقق من الاتصال ثم أعد المحاولة.');
    }
  }

  Future<void> _refreshQuietly() async {
    try {
      await _reload();
      _changed();
    } catch (error, stack) {
      AppLogger.instance.error('تعذر تحديث التقارير المجدولة', error, stack);
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
