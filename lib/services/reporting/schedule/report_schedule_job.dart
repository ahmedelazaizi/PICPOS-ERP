import 'dart:async';

import '../../../core/logging/app_logger.dart';
import '../../../data/database/database.dart';
import '../../../data/database/sync_interceptor.dart';
import '../../network_service.dart';
import 'report_schedule_runner.dart';

/// يفحص الجداول المستحقة كل دقيقة على الرئيسي والمستقل وحدهما: الجهاز الفرعي
/// والمرآة لا ينفّذان شيئاً.
class ReportScheduleJob {
  ReportScheduleJob._();

  static Timer? _timer;
  static bool _busy = false;

  static bool get isScheduled => _timer != null;

  static void start(
    AppDatabase db, {
    Duration interval = const Duration(minutes: 1),
    ReportScheduleRunner? runner,
  }) {
    stop();
    if (SyncInterceptor.isClientMode ||
        NetworkService.instance.isBranchScopedDevice) {
      return;
    }
    final work = runner ?? ReportScheduleRunner(db);
    // أول فحص بعد دقيقة: الإقلاع لا ينتظر تقريراً فائتاً.
    _timer = Timer.periodic(interval, (_) => unawaited(_tick(work)));
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
  }

  static Future<void> _tick(ReportScheduleRunner runner) async {
    if (_busy) return;
    _busy = true;
    try {
      await runner.tick();
    } catch (error, stack) {
      AppLogger.instance.error('تعذر فحص التقارير المجدولة', error, stack);
    } finally {
      _busy = false;
    }
  }
}
