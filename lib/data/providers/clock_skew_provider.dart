import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/clock/clock_skew.dart';

final clockSkewMonitorProvider =
    Provider<ClockSkewMonitor>((ref) => ClockSkewMonitor.instance);

/// أسوأ تحذير ساعة/منطقة زمنية حيّ (أو `null`) — يغذّي الشريط الدائم.
final clockSkewWarningProvider =
    NotifierProvider<ClockSkewWarningNotifier, ClockSkewReport?>(
        ClockSkewWarningNotifier.new);

class ClockSkewWarningNotifier extends Notifier<ClockSkewReport?> {
  @override
  ClockSkewReport? build() {
    final monitor = ref.watch(clockSkewMonitorProvider);
    void sync() => state = monitor.warning;
    monitor.addListener(sync);
    ref.onDispose(() => monitor.removeListener(sync));
    return monitor.warning;
  }
}