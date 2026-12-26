import 'dart:async';

import '../../core/logging/diagnostic_logger.dart';

/// BLK-1 (م-6): النسخُ التلقائيُّ والبرنامجُ مفتوح.
///
/// كانت النسخةُ عند الإقلاع أو «إغلاق البرنامج» وحدهما، فجهازٌ لا يُغلَق أيّاماً بلا نسخة.
/// كلَّ [every] يُسأل [backupIfDue] — وهو نفسُ قاعدة الإقلاع: نسخةٌ إن مضى على آخرها
/// يوم — ثمّ [secondCopy] لما لم يصل الوجهةَ الثانية بعد (قرصٌ كان مفصولاً).
class RunningBackup {
  RunningBackup({
    required this.backupIfDue,
    required this.secondCopy,
    this.every = const Duration(minutes: 15),
  });

  final Future<void> Function() backupIfDue;
  final Future<void> Function() secondCopy;
  final Duration every;

  Timer? _timer;
  bool _busy = false;

  void start() => _timer ??= Timer.periodic(every, (_) => tick());

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> tick() async {
    if (_busy) return;
    _busy = true;
    try {
      await backupIfDue();
      await secondCopy();
    } catch (e, st) {
      await DiagnosticLogger.logError('BACKUP', 'running backup', e, st);
    } finally {
      _busy = false;
    }
  }
}
